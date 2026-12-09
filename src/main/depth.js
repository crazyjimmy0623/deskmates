// Depth maps for live wallpapers (the Mac's WallpaperImport.makeDepth). The main-process half: the
// model (Depth Anything V2 Small, ONNX fp16, ~50 MB) is fetched on first use into userData/models,
// pinned to one Hugging Face revision and checked against its SHA-256; a half-finished download
// carries on where it stopped. The still comes from the caller (the wallpaper page decodes the video);
// the model and the image work run in a utilityProcess (depth-worker.js).
//
// createDepth({ dataDir, note }) -> { make(video, { still, status }) }, one at a time.
const { net, utilityProcess } = require('electron');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');

const REV = '4472b7362082ad9968fee890ca0f1e5aca36b93d';
const FILE = 'model_fp16.onnx';
const SHA256 = '2df6223f206b5164e21f664ace61dabeb9bb6a49b8b5a3e00510b4807d0f5b04';
const SIZE = 49642442;
// The same file from the hub, and from its mirror when the hub is slow or blocked (the checksum
// decides either way).
const SOURCES = [
  `https://huggingface.co/onnx-community/depth-anything-v2-small/resolve/${REV}/onnx/${FILE}`,
  `https://hf-mirror.com/onnx-community/depth-anything-v2-small/resolve/${REV}/onnx/${FILE}`,
];
const WORKER = path.join(__dirname, 'depth-worker.js');

function fileSHA256(file) {
  return new Promise((ok, fail) => {
    const h = crypto.createHash('sha256');
    fs.createReadStream(file).on('error', fail).on('data', (d) => h.update(d)).on('end', () => ok(h.digest('hex')));
  });
}

// GET url into file, appending from where an earlier try stopped (Range). 60 s without a byte or
// 15 minutes in all: given up.
function fetchInto(url, file, progress) {
  return new Promise((ok, fail) => {
    let have = 0;
    try { have = fs.statSync(file).size; } catch { /* fresh */ }
    if (have >= SIZE) return ok();
    const req = net.request({ url, redirect: 'follow', useSessionCookies: false });
    if (have) req.setHeader('Range', `bytes=${have}-`);
    let idle = null;
    const all = setTimeout(() => { req.abort(); fail(new Error('timed out')); }, 15 * 60000);
    const poke = () => { clearTimeout(idle); idle = setTimeout(() => { req.abort(); fail(new Error('stalled')); }, 60000); };
    const done = (e) => { clearTimeout(all); clearTimeout(idle); if (e) fail(e); else ok(); };
    poke();
    req.on('response', (res) => {
      const code = res.statusCode;
      if (code !== 200 && code !== 206) { res.resume?.(); return done(new Error(`HTTP ${code}`)); }
      // 200 to a Range request: the server sent all of it, so start the file over.
      const out = fs.createWriteStream(file, { flags: code === 206 ? 'a' : 'w' });
      let got = code === 206 ? have : 0;
      res.on('data', (d) => { poke(); got += d.length; out.write(d); progress?.(got / SIZE); });
      res.on('end', () => out.end(() => done()));
      res.on('error', (e) => out.end(() => done(e)));
      res.on('aborted', () => out.end(() => done(new Error('aborted'))));
    });
    req.on('error', done);
    req.end();
  });
}

function createDepth({ dataDir, note = () => {}, L = (zh) => zh }) {
  const MODELS = path.join(dataDir, 'models');
  const MODEL = path.join(MODELS, `depth-anything-v2-small-${FILE}`);
  let modelReady = null; // one download at a time, however many imports ask
  let queue = Promise.resolve();

  async function ensureModel(status) {
    if (fs.existsSync(MODEL)) return MODEL; // checked when it was put there
    modelReady ||= (async () => {
      fs.mkdirSync(MODELS, { recursive: true });
      const part = `${MODEL}.part`;
      let last = '';
      const progress = (f) => {
        const pct = Math.min(99, Math.floor(f * 100));
        const s = L(`第一次用：下載深度模型（約 50MB）${pct}%…`, `First time: downloading the depth model (~50 MB) ${pct}%…`);
        if (s !== last) { last = s; status?.(s); }
      };
      progress(0);
      let err = null;
      for (const url of SOURCES) {
        try {
          await fetchInto(url, part, progress);
          err = null;
          break;
        } catch (e) { err = e; note(`depth model ${new URL(url).host}: ${e.message}`); }
      }
      if (err) throw new Error(L('深度模型下載不了（看看網路）', "Couldn't download the depth model (check the network)"));
      if ((await fileSHA256(part)) !== SHA256) {
        fs.rmSync(part, { force: true });
        throw new Error(L('深度模型的檢查碼對不上，沒有裝', 'The depth model failed its checksum; not installed'));
      }
      fs.renameSync(part, MODEL);
      return MODEL;
    })().finally(() => { modelReady = null; });
    return modelReady;
  }

  function runWorker(job) {
    return new Promise((ok, fail) => {
      const child = utilityProcess.fork(WORKER, [], { serviceName: 'Deskmates depth', stdio: 'pipe' });
      let answered = false;
      let errText = '';
      child.stderr?.on('data', (d) => { errText = (errText + d).slice(-400); });
      const timer = setTimeout(() => { if (!answered) { answered = true; child.kill(); fail(new Error('depth: timed out')); } }, 5 * 60000);
      child.on('message', (m) => {
        if (answered) return;
        answered = true;
        clearTimeout(timer);
        if (m?.ok) ok(m); else fail(new Error(m?.error || 'depth failed'));
      });
      child.on('exit', (code) => {
        clearTimeout(timer);
        if (!answered) { answered = true; fail(new Error(`depth worker exited (${code}) ${errText.trim()}`)); }
      });
      child.on('spawn', () => child.postMessage(job));
    });
  }

  // video -> <name>.depth.png beside it. still(): the 518 x 392 RGBA median still of the video.
  function make(video, { still, status } = {}) {
    const job = queue.then(async () => {
      const model = await ensureModel(status);
      status?.(L('做深度圖…', 'Making depth map…'));
      const rgba = await still(video);
      if (!rgba) throw new Error(L('抓不到畫面', "couldn't grab frames"));
      const out = `${video.slice(0, video.length - path.extname(video).length)}.depth.png`;
      const t = Date.now();
      await runWorker({ model, rgba: Buffer.from(rgba.buffer ? new Uint8Array(rgba.buffer, rgba.byteOffset, rgba.byteLength) : rgba), out });
      note(`depth: ${path.basename(out)} in ${Date.now() - t} ms`);
      return out;
    });
    queue = job.catch(() => {});
    return job;
  }

  return { make, ensureModel, modelPath: MODEL };
}

module.exports = { createDepth, SHA256, REV };
