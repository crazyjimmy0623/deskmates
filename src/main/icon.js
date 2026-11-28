// The app icon, the same as the macOS one (mac/tools/icon/make-icon.swift): the little knight's
// head (white helm, off-centre black T) on a dark rounded square. Drawn here at any size so Windows
// gets a crisp picture at every scale; build/icon.ico and build/icon.png come from the same
// drawing via scripts/make-icon.js (npm run icon, which npm run dist runs first).
// Keep the numbers in step with make-icon.swift.
const zlib = require('zlib');

const ART = [ // the knight's head from Number Dungeon, one cell per original pixel
  'WWWWWWWW',
  'WWWWWWWW',
  'WWKKKKKW',
  'WWWWKWWW',
  'WWWWKWWW',
  'WWWWKWWW',
  'WWWWKWWW',
];
const COLORS = { W: [255, 254, 255], K: [0, 0, 0] };
const TOP = [0.20, 0.21, 0.27].map((c) => c * 255); // the tile's gradient, top to bottom
const BOTTOM = [0.07, 0.07, 0.10].map((c) => c * 255);

// Draws `color` with coverage `a` (0..1) over the pixel at i.
function blend(buf, i, color, a) {
  if (a <= 0) return;
  const da = buf[i + 3] / 255;
  const oa = a + da * (1 - a);
  for (let k = 0; k < 3; k++) buf[i + k] = Math.round((color[k] * a + buf[i + k] * da * (1 - a)) / oa);
  buf[i + 3] = Math.round(oa * 255);
}

// How much of pixel (x, y) is inside `test`, from 4x4 samples.
function coverage(x, y, test) {
  let n = 0;
  for (let sy = 0; sy < 4; sy++) for (let sx = 0; sx < 4; sx++) if (test(x + (sx + 0.5) / 4, y + (sy + 0.5) / 4)) n++;
  return n / 16;
}

// The icon at size x size, as RGBA.
function pixels(size) {
  const buf = Buffer.alloc(size * size * 4);
  const s = size / 1024;
  // The system icon grid: an 824 rounded square in 1024, centred.
  const b0 = 100 * s;
  const b1 = 924 * s;
  const r = 185 * s;
  const inBox = (x, y) => {
    const cx = Math.min(Math.max(x, b0 + r), b1 - r);
    const cy = Math.min(Math.max(y, b0 + r), b1 - r);
    return x >= b0 && x <= b1 && y >= b0 && y <= b1 && (x - cx) ** 2 + (y - cy) ** 2 <= r * r;
  };
  // The head, whole pixels per cell, a little above the middle (y grows downwards here).
  const cell = Math.max(1, Math.floor((520 * s) / ART[0].length));
  const w = cell * ART[0].length;
  const h = cell * ART.length;
  const ox = Math.round((size - w) / 2);
  const oy = Math.round((size - h) / 2 - 10 * s);
  // A bit of shadow under it.
  const sx0 = ox + w * 0.12;
  const sw = w * 0.76;
  const sh = cell * 1.2;
  const sy0 = oy + h - cell * 0.1;
  const inShadow = (x, y) => ((x - sx0 - sw / 2) / (sw / 2)) ** 2 + ((y - sy0 - sh / 2) / (sh / 2)) ** 2 <= 1;

  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const i = (y * size + x) * 4;
      const t = Math.min(1, Math.max(0, (y + 0.5 - b0) / (b1 - b0)));
      blend(buf, i, TOP.map((c, k) => c + (BOTTOM[k] - c) * t), coverage(x, y, inBox));
      blend(buf, i, [0, 0, 0], 0.35 * coverage(x, y, inShadow));
      const col = COLORS[ART[Math.floor((y - oy) / cell)]?.[Math.floor((x - ox) / cell)]];
      if (col && x >= ox && y >= oy) blend(buf, i, col, 1);
    }
  }
  return buf;
}

// ---- PNG -----------------------------------------------------------------------

const CRC_TABLE = Array.from({ length: 256 }, (_, n) => {
  let c = n;
  for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  return c >>> 0;
});
function crc32(buf) {
  let c = 0xffffffff;
  for (const b of buf) c = CRC_TABLE[(c ^ b) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}
function chunk(type, data) {
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length);
  const body = Buffer.concat([Buffer.from(type, 'ascii'), data]);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(body));
  return Buffer.concat([len, body, crc]);
}
function png(size) {
  const rgba = pixels(size);
  const rows = [];
  for (let y = 0; y < size; y++) {
    const row = Buffer.alloc(1 + size * 4); // leading 0 = no filter
    rgba.copy(row, 1, y * size * 4, (y + 1) * size * 4);
    rows.push(row);
  }
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(size, 0);
  ihdr.writeUInt32BE(size, 4);
  ihdr.set([8, 6, 0, 0, 0], 8); // 8-bit RGBA
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk('IHDR', ihdr),
    chunk('IDAT', zlib.deflateSync(Buffer.concat(rows))),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

// For windows and the dock: one picture per screen scale, each drawn at its own size.
function buildIcon(base = 32) {
  const { nativeImage } = require('electron');
  const img = nativeImage.createEmpty();
  for (const scale of [1, 1.25, 1.5, 2, 3, 4]) {
    const size = Math.round(base * scale);
    img.addRepresentation({ scaleFactor: scale, width: size, height: size, buffer: png(size) });
  }
  return img;
}

module.exports = { buildIcon, pixels, png };
