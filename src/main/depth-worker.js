// The depth map for a live wallpaper, the Windows half of the Mac's WallpaperImport.makeDepth: a still
// (the median of 9 frames, 518 x 392 RGBA, taken by the wallpaper page) -> Depth Anything V2 Small
// (ONNX, onnxruntime-node on the CPU) -> 1st..99.5th percentile to 0..1, near = white -> 1920 x 1080
// -> near things pushed out a little (max filter, radius 9) -> Gaussian blur (5) -> 8-bit grey PNG,
// written to a temp file and renamed into place.
//
// Runs in a utilityProcess (src/main/depth.js forks it, one job, then it exits) so a crash or a slow
// model never touches the main process. Also usable straight from Node: require(...).run(job).
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');

const MW = 518; // what the model is given (multiples of 14)
const MH = 392;
const OW = 1920; // what is saved (as the Mac and tools/wallpaper/make_depth.py)
const OH = 1080;
const MEAN = [0.485, 0.456, 0.406];
const STD = [0.229, 0.224, 0.225];

// ---- The model ----
async function infer(modelPath, rgba) {
  const ort = require('onnxruntime-node');
  const session = await ort.InferenceSession.create(modelPath, { executionProviders: ['cpu'], graphOptimizationLevel: 'all' });
  const n = MW * MH;
  const x = new Float32Array(3 * n);
  for (let i = 0; i < n; i++) {
    for (let c = 0; c < 3; c++) x[c * n + i] = (rgba[i * 4 + c] / 255 - MEAN[c]) / STD[c];
  }
  const out = await session.run({ [session.inputNames[0]]: new ort.Tensor('float32', x, [1, 3, MH, MW]) });
  const t = out[session.outputNames[0]];
  const [h, w] = t.dims.slice(-2);
  const d = Float32Array.from(t.data);
  session.release?.();
  // Relative inverse depth: bigger = nearer, so near ends up white without flipping.
  return { d, w, h };
}

// ---- Post-processing (the same steps as the Mac's Core Image chain) ----
function normalize(d) {
  const sorted = Float32Array.from(d).sort();
  const lo = sorted[Math.floor((sorted.length - 1) * 0.01)];
  const hi = sorted[Math.floor((sorted.length - 1) * 0.995)];
  const span = Math.max(hi - lo, 1e-6); // a flat picture: no divide by zero
  for (let i = 0; i < d.length; i++) d[i] = Math.min(Math.max((d[i] - lo) / span, 0), 1);
  return d;
}

// Bilinear, pixel centres lined up (Core Image's affine scale).
function resize(src, sw, sh, dw, dh) {
  const out = new Float32Array(dw * dh);
  const kx = sw / dw;
  const ky = sh / dh;
  for (let y = 0; y < dh; y++) {
    const fy = Math.min(Math.max((y + 0.5) * ky - 0.5, 0), sh - 1);
    const y0 = Math.floor(fy);
    const y1 = Math.min(y0 + 1, sh - 1);
    const ty = fy - y0;
    for (let x = 0; x < dw; x++) {
      const fx = Math.min(Math.max((x + 0.5) * kx - 0.5, 0), sw - 1);
      const x0 = Math.floor(fx);
      const x1 = Math.min(x0 + 1, sw - 1);
      const tx = fx - x0;
      const a = src[y0 * sw + x0] + (src[y0 * sw + x1] - src[y0 * sw + x0]) * tx;
      const b = src[y1 * sw + x0] + (src[y1 * sw + x1] - src[y1 * sw + x0]) * tx;
      out[y * dw + x] = a + (b - a) * ty;
    }
  }
  return out;
}

// Running max over [x - r, x + r] along each row (van Herk / Gil-Werman, edges clamped).
function rowMax(src, w, h, r) {
  const out = new Float32Array(w * h);
  if (r <= 0) { out.set(src); return out; }
  const k = 2 * r + 1;
  const len = w + 2 * r;
  const g = new Float32Array(len);
  const hh = new Float32Array(len);
  const pad = new Float32Array(len);
  for (let y = 0; y < h; y++) {
    const row = y * w;
    for (let i = 0; i < len; i++) pad[i] = src[row + Math.min(Math.max(i - r, 0), w - 1)];
    for (let i = 0; i < len; i++) g[i] = i % k === 0 ? pad[i] : Math.max(g[i - 1], pad[i]);
    for (let i = len - 1; i >= 0; i--) hh[i] = i === len - 1 || (i + 1) % k === 0 ? pad[i] : Math.max(hh[i + 1], pad[i]);
    for (let x = 0; x < w; x++) out[row + x] = Math.max(hh[x], g[x + 2 * r]);
  }
  return out;
}

// Max over a disc of radius r (CIMorphologyMaximum / cv2.dilate with an ellipse): each row of the
// disc is a horizontal run, so one running max per run width, then the max over the rows.
function dilate(src, w, h, r) {
  const widths = new Map();
  for (let dy = -r; dy <= r; dy++) {
    const hw = Math.floor(Math.sqrt(r * r - dy * dy));
    if (!widths.has(hw)) widths.set(hw, rowMax(src, w, h, hw));
  }
  const out = new Float32Array(w * h);
  for (let y = 0; y < h; y++) {
    for (let dy = -r; dy <= r; dy++) {
      const yy = Math.min(Math.max(y + dy, 0), h - 1);
      const m = widths.get(Math.floor(Math.sqrt(r * r - dy * dy)));
      const o = y * w;
      const s = yy * w;
      for (let x = 0; x < w; x++) if (m[s + x] > out[o + x]) out[o + x] = m[s + x];
    }
  }
  return out;
}

// Separable Gaussian, sigma s, edges clamped (clampedToExtent).
function blur(src, w, h, s) {
  const r = Math.ceil(s * 3);
  const k = new Float32Array(2 * r + 1);
  let sum = 0;
  for (let i = -r; i <= r; i++) { k[i + r] = Math.exp(-(i * i) / (2 * s * s)); sum += k[i + r]; }
  for (let i = 0; i < k.length; i++) k[i] /= sum;
  const tmp = new Float32Array(w * h);
  const out = new Float32Array(w * h);
  for (let y = 0; y < h; y++) {
    const row = y * w;
    for (let x = 0; x < w; x++) {
      let a = 0;
      for (let i = -r; i <= r; i++) a += src[row + Math.min(Math.max(x + i, 0), w - 1)] * k[i + r];
      tmp[row + x] = a;
    }
  }
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      let a = 0;
      for (let i = -r; i <= r; i++) a += tmp[Math.min(Math.max(y + i, 0), h - 1) * w + x] * k[i + r];
      out[y * w + x] = a;
    }
  }
  return out;
}

// ---- An 8-bit greyscale PNG ----
const CRC = (() => {
  const t = new Uint32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    t[n] = c >>> 0;
  }
  return t;
})();
function crc32(buf) {
  let c = 0xffffffff;
  for (let i = 0; i < buf.length; i++) c = CRC[(c ^ buf[i]) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}
function chunk(type, data) {
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length);
  const td = Buffer.concat([Buffer.from(type, 'ascii'), data]);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(td));
  return Buffer.concat([len, td, crc]);
}
function greyPNG(px, w, h) {
  // Filter 1 (Sub) on every row: a smooth depth map packs down well.
  const raw = Buffer.alloc((w + 1) * h);
  for (let y = 0; y < h; y++) {
    const o = y * (w + 1);
    raw[o] = 1;
    for (let x = 0; x < w; x++) raw[o + 1 + x] = (px[y * w + x] - (x ? px[y * w + x - 1] : 0)) & 0xff;
  }
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(w, 0);
  ihdr.writeUInt32BE(h, 4);
  ihdr[8] = 8; // bit depth
  ihdr[9] = 0; // greyscale
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk('IHDR', ihdr),
    chunk('IDAT', zlib.deflateSync(raw, { level: 9 })),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

// job: { model, rgba (518 x 392 x 4), out }
async function run(job) {
  const rgba = job.rgba instanceof Uint8Array ? job.rgba : new Uint8Array(job.rgba);
  if (rgba.length !== MW * MH * 4) throw new Error(`still is ${rgba.length} bytes, not ${MW * MH * 4}`);
  const { d, w, h } = await infer(job.model, rgba);
  normalize(d);
  let big = resize(d, w, h, OW, OH);
  big = dilate(big, OW, OH, 9);
  big = blur(big, OW, OH, 5);
  const px = new Uint8Array(OW * OH);
  for (let i = 0; i < px.length; i++) px[i] = Math.min(255, Math.max(0, Math.round(big[i] * 255)));
  const png = greyPNG(px, OW, OH);
  const tmp = path.join(path.dirname(job.out), `.${process.pid}-${Date.now()}.depth.png`);
  fs.writeFileSync(tmp, png);
  try { fs.renameSync(tmp, job.out); } catch (e) { fs.rmSync(tmp, { force: true }); throw e; }
  return { out: job.out, bytes: png.length };
}

module.exports = { run, MW, MH, OW, OH, normalize, resize, dilate, blur, greyPNG };

// In a utilityProcess: one job in, one answer out, then gone.
if (process.parentPort) {
  process.parentPort.once('message', async (e) => {
    try {
      const r = await run(e.data);
      process.parentPort.postMessage({ ok: true, ...r });
    } catch (err) {
      process.parentPort.postMessage({ ok: false, error: String(err?.message || err) });
    }
    setTimeout(() => process.exit(0), 50);
  });
}
