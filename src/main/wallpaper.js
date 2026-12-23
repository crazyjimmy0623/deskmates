// Desktop wallpapers on Windows, a copy of the Mac's (mac/Sources/Deskmates/Wallpaper: Wallpaper.swift,
// VideoWallpaper.swift, WallpaperPicker.swift). One borderless window per display sits behind the
// desktop icons (the WorkerW trick, done by wallpaper-host.ps1) and shows the pixel campfire, a
// looping muted video, or a web wallpaper (a folder with index.html); changing crossfades one into the
// other. The island's 桌布 page picks, rotates and adds them. Off until the user turns it on.
// A video with <name>.depth.png beside it is a live wallpaper (LiveWallpaper.swift): parallax with the
// mouse, ripples where the desktop is clicked (renderer/wallpaper/live.js). Videos added here get
// their depth map made in the background (depth.js); the page's Wallpaper Engine pill copies in a
// Workshop item Wallpaper Engine already downloaded (steam.js).
//
// setup(ctx) -> { stop(), leave() }. Channels: see the bottom of setup().
const { BrowserWindow, clipboard, dialog, nativeImage, powerMonitor, screen, session, shell } = require('electron');
const { spawn } = require('child_process');
const crypto = require('crypto');
const fs = require('fs');
const http = require('http');
const os = require('os');
const path = require('path');
const readline = require('readline');
const { pathToFileURL } = require('url');
const { createDepth } = require('./depth');
const { createSteam, itemID, workshopDirs } = require('./steam');

const PAGE = path.join(__dirname, '..', 'renderer', 'wallpaper', 'index.html');
// Packaged builds unpack the helper next to app.asar (build.asarUnpack).
const HOST_SCRIPT = path.join(__dirname, 'wallpaper-host.ps1').replace('app.asar', 'app.asar.unpacked');
const VIDEO_EXT = new Set(['.mp4', '.webm', '.mov', '.m4v']);
const INTERVALS = [15, 30, 60, 300, 600, 1800, 3600];
const PARTITION = 'deskmates-wallpaper';
const sha = (s) => crypto.createHash('sha1').update(s).digest('hex').slice(0, 16);

// ---- The Win32 helper: one PowerShell kept alive, one JSON line per command ----------------------
class Host {
  constructor(note, onEvent) {
    this.note = note;
    this.onEvent = onEvent; // lines it sends by itself: {"ev":"click",...}
    this.child = null;
    this.seq = 0;
    this.waiting = new Map();
  }

  start() {
    if (this.child) return;
    const child = spawn('powershell.exe', ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', HOST_SCRIPT], {
      windowsHide: true, stdio: ['pipe', 'pipe', 'pipe'],
    });
    this.child = child;
    readline.createInterface({ input: child.stdout }).on('line', (line) => {
      let msg;
      try { msg = JSON.parse(line); } catch { return; }
      if (msg.ev) { try { this.onEvent?.(msg); } catch { /* the listener's problem */ } return; }
      const w = this.waiting.get(msg.id);
      if (!w) return;
      this.waiting.delete(msg.id);
      clearTimeout(w.timer);
      if (msg.error) w.fail(new Error(msg.error));
      else w.ok(msg.r);
    });
    child.stderr.on('data', (d) => this.note(`wallpaper host: ${String(d).trim().slice(0, 300)}`));
    child.on('error', (e) => this.note(`wallpaper host: ${e.message}`));
    child.on('exit', () => {
      if (this.child === child) this.child = null;
      for (const w of this.waiting.values()) { clearTimeout(w.timer); w.fail(new Error('wallpaper host exited')); }
      this.waiting.clear();
    });
  }

  call(cmd, ms = 15000) {
    this.start();
    const id = ++this.seq;
    return new Promise((ok, fail) => {
      // The first call waits for PowerShell to start and compile the helper (a second or two).
      const timer = setTimeout(() => { this.waiting.delete(id); fail(new Error(`wallpaper host timeout: ${cmd.split(' ')[0]}`)); }, ms);
      this.waiting.set(id, { ok, fail, timer });
      try { this.child.stdin.write(`${id} ${cmd}\n`); } catch (e) { clearTimeout(timer); this.waiting.delete(id); fail(e); }
    });
  }

  stop() {
    const c = this.child;
    this.child = null;
    if (!c) return;
    try { c.stdin.end(); } catch { /* gone */ }
    setTimeout(() => { try { c.kill(); } catch { /* gone */ } }, 1500);
  }
}

// ---- Web wallpapers' folder server (the Mac's FolderScheme) --------------------------------------
// http://127.0.0.1:<port>/<token>/<file>: only files inside that wallpaper's own folder; the page may
// only load from here (CSP), so someone else's workshop page can't reach out or read other files.
const MIME = {
  '.html': 'text/html; charset=utf-8', '.htm': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.mjs': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8', '.json': 'application/json', '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.gif': 'image/gif',
  '.webp': 'image/webp', '.svg': 'image/svg+xml', '.ico': 'image/x-icon', '.mp4': 'video/mp4', '.webm': 'video/webm', '.mp3': 'audio/mpeg', '.ogg': 'audio/ogg',
  '.wav': 'audio/wav', '.woff': 'font/woff', '.woff2': 'font/woff2', '.ttf': 'font/ttf', '.otf': 'font/otf', '.wasm': 'application/wasm', '.txt': 'text/plain; charset=utf-8',
};
// The same thrift as the Mac's WebWallpaper: at most 30 frames a second, drawn at 1x. While a window covers it
// (wall.js says so) it draws no frames, and its videos and sounds stop until it is seen again, as the Mac's
// setAllMediaPlaybackSuspended does: hiding the frame alone leaves those running.
const THROTTLE = `<script>
Object.defineProperty(window,'devicePixelRatio',{get:()=>1});
(() => {
  const raf = window.requestAnimationFrame.bind(window);
  let last = 0, needsSize = !innerWidth || !innerHeight;
  let covered = false;
  const frames = [], playing = new Set(), later = new Map(), sounds = new Set(), hushed = new Set();
  window.requestAnimationFrame = cb => raf(function loop(t) {
    if (covered) return frames.push(loop);
    if (!innerWidth || !innerHeight) { needsSize = true; return raf(loop); }
    if (t !== last && t - last < 1000/30 - 2) return raf(loop);
    // An iframe created at 0 x 0 may receive its first RAF before the first resize event.
    if (needsSize) { needsSize = false; window.dispatchEvent(new Event('resize')); }
    last = t;
    cb(t);
  });
  // The parent can finish loading before this frame's WebGL shaders and textures are ready.
  addEventListener('load', () => {
    let frames = 0;
    function painted() {
      if (++frames < 4) window.requestAnimationFrame(painted);
      else parent.postMessage('deskmates-wall-painted', '*');
    }
    window.requestAnimationFrame(painted);
  }, {once:true});
  // Every video and sound that starts, on the page or not (new Audio()).
  const { play, pause } = HTMLMediaElement.prototype;
  const hold = m => { later.set(m, () => play.call(m).catch(() => {})); pause.call(m); };
  HTMLMediaElement.prototype.play = function () {
    playing.add(this);
    if (!covered) return play.call(this);
    return new Promise(ok => later.set(this, () => ok(play.call(this))));
  };
  HTMLMediaElement.prototype.pause = function () { later.delete(this); return pause.call(this); };
  addEventListener('play', e => { playing.add(e.target); if (covered) hold(e.target); }, true);
  addEventListener('ended', e => playing.delete(e.target), true);
  const Sound = window.AudioContext;
  if (Sound) window.AudioContext = window.webkitAudioContext = class AudioContext extends Sound {
    constructor(...a) { super(...a); sounds.add(this); if (covered) { hushed.add(this); this.suspend(); } }
    close() { sounds.delete(this); hushed.delete(this); return super.close(); }
  };
  addEventListener('message', e => {
    if (e.source !== parent || (e.data !== 'deskmates-wall-covered' && e.data !== 'deskmates-wall-seen')) return;
    e.stopImmediatePropagation();
    for (let i = 0; i < window.length; i++) window[i].postMessage(e.data, '*'); // frames of its own
    const now = e.data === 'deskmates-wall-covered';
    if (now === covered) return;
    covered = now;
    if (covered) {
      for (const m of playing) if (!m.paused) hold(m); else playing.delete(m);
      for (const s of sounds) if (s.state === 'running') { hushed.add(s); s.suspend(); }
      return;
    }
    for (const go of [...later.values()]) go();
    later.clear();
    for (const s of hushed) s.resume();
    hushed.clear();
    frames.splice(0).forEach(raf);
  });
})();
</script>`;

// Wallpaper Engine hands a web wallpaper its settings once it has loaded; without them some pages draw
// wrong colours or nothing at all. These are the defaults its author chose (project.json
// general.properties), handed over the same way. The Mac's WebWallpaper does the same.
function propsScript(folder) {
  let props = {};
  try {
    const j = JSON.parse(fs.readFileSync(path.join(folder, 'project.json'), 'utf8').replace(/^\uFEFF/, ''));
    for (const [k, v] of Object.entries(j?.general?.properties || {})) if (v && typeof v === 'object' && 'value' in v) props[k] = v;
  } catch { props = {}; }
  if (!Object.keys(props).length) return '';
  return `<script>
addEventListener('load', () => setTimeout(() => {
  const l = window.wallpaperPropertyListener, P = ${JSON.stringify(props).replace(/</g, '\\u003c')};
  try { if (l && l.applyUserProperties) l.applyUserProperties(P); } catch (e) {}
  try { if (l && l.applyGeneralProperties) l.applyGeneralProperties({ fps: 30 }); } catch (e) {}
}, 0), { once: true });
</script>`;
}

class FolderServer {
  constructor() {
    this.roots = new Map(); // token -> folder
    this.server = null;
    this.port = 0;
    this.salt = crypto.randomBytes(8).toString('hex');
  }

  async url(file) {
    await this.listen();
    const root = path.dirname(file);
    const token = sha(this.salt + root);
    this.roots.set(token, root);
    return `http://127.0.0.1:${this.port}/${token}/${encodeURIComponent(path.basename(file))}`;
  }

  listen() {
    if (this.server) return this.ready;
    this.server = http.createServer((req, res) => this.serve(req, res));
    this.ready = new Promise((ok, fail) => {
      this.server.once('error', fail);
      this.server.listen(0, '127.0.0.1', () => { this.port = this.server.address().port; ok(); });
    });
    return this.ready;
  }

  serve(req, res) {
    const fail = (code) => { res.writeHead(code); res.end(); };
    if (req.method !== 'GET' && req.method !== 'HEAD') return fail(405);
    let parts;
    try { parts = new URL(req.url, 'http://x').pathname.split('/').slice(1).map(decodeURIComponent); } catch { return fail(400); }
    const root = this.roots.get(parts[0]);
    if (!root) return fail(404);
    const file = path.resolve(root, ...parts.slice(1));
    const rel = path.relative(root, file);
    if (!rel || rel.startsWith('..') || path.isAbsolute(rel)) return fail(403);
    fs.stat(file, (err, st) => {
      if (err || !st.isFile()) return fail(404);
      const ext = path.extname(file).toLowerCase();
      const headers = {
        'Content-Type': MIME[ext] || 'application/octet-stream',
        'Content-Security-Policy': "default-src 'self' data: blob: 'unsafe-inline' 'unsafe-eval'",
        'Accept-Ranges': 'bytes',
        'Cache-Control': 'no-cache',
      };
      if (ext === '.html' || ext === '.htm') {
        // The thrift goes in first, before the page's own scripts.
        return fs.readFile(file, 'utf8', (e, text) => {
          if (e) return fail(500);
          const at = text.search(/<head[^>]*>/i);
          const first = THROTTLE + propsScript(root);
          const html = at < 0 ? first + text : text.replace(/<head[^>]*>/i, (m) => m + first);
          const body = Buffer.from(html);
          res.writeHead(200, { ...headers, 'Content-Length': body.length });
          res.end(req.method === 'HEAD' ? undefined : body);
        });
      }
      // Range: bytes=a-b (videos and sounds are asked for in pieces).
      const m = /^bytes=(\d*)-(\d*)/.exec(req.headers.range || '');
      let lo = 0;
      let hi = st.size - 1;
      if (m && st.size > 0) {
        if (m[1] === '' && m[2] !== '') lo = Math.max(0, st.size - Number(m[2]));
        else { lo = Number(m[1] || 0); if (m[2] !== '') hi = Math.min(Number(m[2]), st.size - 1); }
        if (lo > hi || lo >= st.size) { res.writeHead(416, { 'Content-Range': `bytes */${st.size}` }); return res.end(); }
        res.writeHead(206, { ...headers, 'Content-Range': `bytes ${lo}-${hi}/${st.size}`, 'Content-Length': hi - lo + 1 });
      } else res.writeHead(200, { ...headers, 'Content-Length': st.size });
      if (req.method === 'HEAD') return res.end();
      fs.createReadStream(file, { start: lo, end: hi }).on('error', () => res.destroy()).pipe(res);
    });
  }

  stop() {
    try { this.server?.close(); } catch { /* closed */ }
    this.server = null;
  }
}

// ---- Wallpaper Engine: what Steam already downloaded (no login) ----------------------------------
// Video and web items from steamapps/workshop/content/431960 in every Steam library (steam.js finds
// them). Read async, so a rescan never holds up the island (it was ~50 ms right as the drop was pulled).
const fsp = fs.promises;
const exists = (p) => fsp.access(p).then(() => true, () => false);
async function engineItems() {
  const items = [];
  const seen = new Set();
  for (const dir of await workshopDirs()) {
    let ids = [];
    try { ids = await fsp.readdir(dir); } catch { continue; }
    for (const id of ids) {
      if (seen.has(id)) continue;
      const folder = path.join(dir, id);
      let j;
      try { j = JSON.parse((await fsp.readFile(path.join(folder, 'project.json'), 'utf8')).replace(/^﻿/, '')); } catch { continue; }
      const type = String(j.type || '').toLowerCase();
      if ((type !== 'video' && type !== 'web') || typeof j.file !== 'string') continue;
      const file = path.join(folder, j.file);
      if (!file.startsWith(folder) || !(await exists(file))) continue;
      if (type === 'video' && !VIDEO_EXT.has(path.extname(file).toLowerCase())) continue;
      seen.add(id);
      const preview = typeof j.preview === 'string' && (await exists(path.join(folder, j.preview))) ? path.join(folder, j.preview) : null;
      items.push({ id: file, name: String(j.title || id).trim().slice(0, 80) || id, kind: type, preview, engine: true });
    }
  }
  return items.sort((a, b) => a.name.localeCompare(b.name, undefined, { numeric: true, sensitivity: 'base' }));
}

// ---- The module ------------------------------------------------------------------------------------
function setup(ctx) {
  const { app, handle, broadcast } = ctx;
  const note = ctx.note || (() => {});
  const win32 = process.platform === 'win32';
  const DATA = app.getPath('userData');
  const STATE_FILE = path.join(DATA, 'wallpaper.json');
  const LIB = path.join(DATA, 'wallpapers'); // videos added from the card, web wallpaper folders
  const THUMBS = path.join(DATA, 'wallpaper-thumbs');
  const STILLS = path.join(DATA, 'system-wallpaper'); // stills set as the Windows wallpaper
  // static.png + layout.json from a Mac: ~/.deskmates now; ~/.knightnotch is where the app kept it before the rename
  const MAC_ART = ['.deskmates', '.knightnotch'].map((d) => path.join(os.homedir(), d, 'wallpaper'))
    .find((p) => fs.existsSync(path.join(p, 'static.png'))) || path.join(os.homedir(), '.deskmates', 'wallpaper');

  const lang = () => {
    const l = ctx.store?.settings?.language || 'system';
    return l === 'system' ? (app.getLocale().startsWith('zh') ? 'zh' : 'en') : l;
  };
  const L = (zh, en) => (lang() === 'en' ? en : zh);

  // ---- Saved state ----
  // live: videos with a depth map answer the mouse (no switch on the island; the Mac's hidden `live`
  // default).
  const DEFAULTS = { enabled: false, hidePixel: false, current: 'pixel', carousel: false, carouselSeconds: 600, engine: false, original: null, live: true };
  let state = { ...DEFAULTS };
  try { state = { ...DEFAULTS, ...JSON.parse(fs.readFileSync(STATE_FILE, 'utf8')) }; } catch { /* first run */ }
  delete state.steamUser; // from the versions that logged in to Steam
  state.carouselSeconds = Math.min(Math.max(Number(state.carouselSeconds) || 600, 10), 86400);
  const save = () => {
    try {
      fs.mkdirSync(DATA, { recursive: true });
      fs.writeFileSync(`${STATE_FILE}.tmp`, JSON.stringify(state, null, 2));
      fs.renameSync(`${STATE_FILE}.tmp`, STATE_FILE);
    } catch (e) { note(`wallpaper: save failed ${e.message}`); }
  };

  // ---- The library (WallpaperLibrary.refresh) ----
  let items = [];
  let hasEngine = false;
  let status = null; // what is being done, as the island shows it ('Copying…', 'Making depth map…')
  let error = null; // { code, name, text }: one red line on the island
  let weBusy = false; // a Wallpaper Engine import is running (the island shows Cancel)
  let engineCache = [];
  let engineAt = 0;
  function refresh() {
    const found = [];
    const walk = (dir, depth) => {
      let names = [];
      try { names = fs.readdirSync(dir, { withFileTypes: true }); } catch { return; }
      for (const d of names) {
        if (d.name.startsWith('.')) continue;
        const p = path.join(dir, d.name);
        if (d.isDirectory()) {
          // A web wallpaper's folder: its own videos are its material, not wallpapers.
          if (fs.existsSync(path.join(p, 'index.html'))) {
            const preview = ['preview.jpg', 'preview.png', 'preview.gif'].map((f) => path.join(p, f)).find((f) => fs.existsSync(f)) || null;
            found.push({ id: path.join(p, 'index.html'), name: d.name, kind: 'web', preview });
          } else if (depth < 3) walk(p, depth + 1);
        } else if (VIDEO_EXT.has(path.extname(d.name).toLowerCase())) {
          found.push({ id: p, name: path.basename(d.name, path.extname(d.name)).replace(/_4K/g, ''), kind: 'video' });
        }
      }
    };
    walk(LIB, 0);
    found.sort((a, b) => a.name.localeCompare(b.name, undefined, { numeric: true, sensitivity: 'base' }));
    // Workshop folders are read at most every half minute (the card asks each time it is built).
    // The last scan is used now; a new one runs in the background and updates the card when it differs.
    if (win32 && Date.now() - engineAt > 30000) {
      engineAt = Date.now();
      engineItems().then((list) => {
        if (JSON.stringify(list) === JSON.stringify(engineCache)) return;
        engineCache = list;
        refresh();
        tell();
      }).catch((e) => note(`wallpaper engine scan: ${e.message}`));
    }
    const engine = engineCache;
    hasEngine = engine.length > 0;
    // Windows: the first tile is the user's own wallpaper. Ours start off, so it is the one chosen
    // until another is picked; picking it again turns ours off and puts theirs back.
    items = [
      ...(win32 ? [{ id: 'system', name: null, kind: 'system' }] : []),
      ...(state.hidePixel ? [] : [{ id: 'pixel', name: null, kind: 'pixel' }]),
      ...found, ...(state.engine ? engine : []),
    ];
  }
  const itemOf = (id) => items.find((i) => i.id === id);

  const firstWallpaper = () => items.find((i) => i.kind !== 'system');

  // <name>.depth.png / <name>.live.json beside a video.
  const baseOf = (file) => file.slice(0, file.length - path.extname(file).length);
  const depthOf = (file) => { const f = `${baseOf(file)}.depth.png`; return fs.existsSync(f) ? f : null; };

  // What the page needs to show an item.
  const macArt = () => {
    try {
      const layout = JSON.parse(fs.readFileSync(path.join(MAC_ART, 'layout.json'), 'utf8'));
      const png = path.join(MAC_ART, 'static.png');
      if (!fs.existsSync(png)) return null;
      return { png: pathToFileURL(png).href, layout };
    } catch { return null; }
  };
  async function specOf(item) {
    if (!item) item = firstWallpaper();
    if (!item) throw new Error('No wallpaper selected');
    if (item.kind === 'pixel') return { key: 'pixel', kind: 'pixel', art: macArt() };
    const spec = { key: item.id, kind: item.kind, preview: item.preview ? pathToFileURL(item.preview).href : null };
    spec.url = item.kind === 'web' ? await folders.url(item.id) : pathToFileURL(item.id).href;
    const depth = item.kind === 'video' && state.live !== false ? depthOf(item.id) : null;
    if (depth) {
      // Named by the map's time too: a new map shows itself (the page only changes on a new key).
      const m = mtimeOf(depth);
      spec.depth = `${pathToFileURL(depth).href}?v=${Math.round(m)}`;
      spec.key = `${item.id}|live|${Math.round(m)}`;
      try { spec.live = JSON.parse(fs.readFileSync(`${baseOf(item.id)}.live.json`, 'utf8').replace(/^\uFEFF/, '')); } catch { spec.live = {}; }
    }
    return spec;
  }

  const publicState = () => ({
    enabled: state.enabled, current: state.enabled || !win32 ? state.current : 'system', carousel: state.carousel, carouselSeconds: state.carouselSeconds,
    engine: state.engine, hasEngine, hidePixel: state.hidePixel, supported: win32, status, error, weBusy,
    items: items.map(({ id, name, kind, engine }) => ({ id, name, kind, engine: !!engine })),
  });
  const tell = () => broadcast('wallpaper', publicState());

  // ---- Desktop windows (makeDesktopWindow, one per display) ----
  const host = new Host(note, (ev) => { if (ev.ev === 'click') onClick(ev); });
  const folders = new FolderServer();
  const wins = new Map(); // display id -> { win, display, hwnd, attached }
  let stopping = false;
  let rebuildTimer = null;

  let sessionReady = false;
  const wallSession = () => {
    const s = session.fromPartition(PARTITION);
    if (!sessionReady) {
      sessionReady = true;
      // No camera, microphone, notifications... for anything shown on the desktop.
      s.setPermissionRequestHandler((_wc, _perm, cb) => cb(false));
      s.setPermissionCheckHandler(() => false);
    }
    return s;
  };
  const hwndOf = (win) => {
    const b = win.getNativeWindowHandle();
    return (b.length >= 8 ? b.readBigUInt64LE(0) : BigInt(b.readUInt32LE(0))).toString();
  };
  const js = (win, code) => (win && !win.isDestroyed() ? win.webContents.executeJavaScript(code) : Promise.resolve(null));

  function makeWindow(display, opts = {}) {
    const b = display.bounds;
    const win = new BrowserWindow({
      show: false, x: b.x, y: b.y, width: b.width, height: b.height, frame: false, thickFrame: false, resizable: false, movable: false,
      minimizable: false, maximizable: false, fullscreenable: false, skipTaskbar: true, focusable: false, hasShadow: false,
      backgroundColor: '#000000', title: 'Deskmates wallpaper', paintWhenInitiallyHidden: true,
      webPreferences: {
        session: wallSession(), contextIsolation: true, sandbox: true, nodeIntegration: false, spellcheck: false,
        // Keeps drawing while Chromium thinks the window is hidden (it sits under the icons).
        backgroundThrottling: false, autoplayPolicy: 'no-user-gesture-required',
      },
    });
    win.setIgnoreMouseEvents(true);
    win.webContents.setAudioMuted(true); // a wallpaper is never heard, whatever its page plays
    win.webContents.on('will-navigate', (e) => e.preventDefault());
    // A web wallpaper stays on the folder server: it can't take its frame (or us) anywhere else.
    win.webContents.on('will-frame-navigate', (e) => {
      const ok = !e.isMainFrame && (e.url === 'about:blank' || (folders.port && e.url.startsWith(`http://127.0.0.1:${folders.port}/`)));
      if (!ok) e.preventDefault();
    });
    win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
    win.webContents.on('render-process-gone', (_e, d) => {
      note(`wallpaper page gone: ${d.reason}`);
      if (!opts.worker) scheduleRebuild(1000);
    });
    return win;
  }

  async function openOn(display, spec) {
    const win = makeWindow(display);
    const rec = { win, display, hwnd: null, attached: false };
    wins.set(display.id, rec);
    win.on('closed', () => {
      if (wins.get(display.id) === rec) wins.delete(display.id);
      if (process.env.DESKMATES_WALL_DEBUG) note(`wallpaper window closed (asked: ${!!rec.closing})`);
      // Closed without us asking: Explorer restarted and took its WorkerW (and us) with it.
      if (!rec.closing && !stopping && state.enabled) scheduleRebuild(2500);
    });
    // Turned off (or quitting) while this one was on its way: it never goes up.
    const unwanted = () => win.isDestroyed() || stopping || !state.enabled || wins.get(display.id) !== rec;
    await win.loadFile(PAGE).catch((e) => note(`wallpaper page: ${e.message}`));
    if (unwanted()) { rec.closing = true; if (!win.isDestroyed()) win.destroy(); return; }
    rec.hwnd = hwndOf(win);
    const phys = screen.dipToScreenRect(null, display.bounds);
    const r = await host.call(`attach ${rec.hwnd} ${phys.x} ${phys.y} ${phys.width} ${phys.height}`).catch((e) => { note(`wallpaper attach: ${e.message}`); return null; });
    if (unwanted()) { rec.closing = true; if (!win.isDestroyed()) win.destroy(); return; }
    if (!r || r === 'no host') {
      // Nowhere behind the icons to go (Explorer not running yet): try again shortly.
      rec.closing = true;
      win.destroy();
      if (state.enabled && !stopping) scheduleRebuild(4000);
      return;
    }
    rec.attached = true;
    // Whatever is current now (it may have changed while this window was being made).
    let now, result, selected;
    do {
      selected = state.current;
      now = await specOf(itemOf(selected)).catch(() => spec);
      if (unwanted()) return;
      result = await js(win, `wall.show(${JSON.stringify(now)}, { instant: true })`).catch(() => 'failed');
      if (unwanted()) return;
    } while (selected !== state.current);
    if (result === 'failed') {
      rec.closing = true;
      win.destroy();
      note('wallpaper first frame unavailable; keeping the system desktop');
      return;
    }
    rec.loaded = true;
    liveSpec = now.depth ? now : null;
    if (!win.isDestroyed()) win.showInactive();
    liveFeed();
  }

  function closeAll() {
    for (const rec of wins.values()) {
      rec.closing = true;
      if (!rec.win.isDestroyed()) rec.win.destroy();
    }
    wins.clear();
    liveFeed();
  }

  // ---- The live wallpaper's input: where the cursor is, clicks on the bare desktop ----
  // The windows sit behind the icons and get no mouse events, so the cursor is read here (30 times a
  // second, only when it moved, only while a live one shows somewhere uncovered) and clicks come from
  // wallpaper-host.ps1 (left button down where the window under the cursor is the desktop's own).
  let liveSpec = null; // the spec on screen when it is a live one
  let feedTimer = null;
  let lastPoint = '';
  let clicksOn = false;
  const liveRecs = () => [...wins.values()].filter((r) => r.attached && r.loaded && !r.hidden && !r.win.isDestroyed());
  function liveFeed() {
    const want = win32 && state.enabled && !stopping && !!liveSpec && liveRecs().length > 0;
    if (want && !feedTimer) {
      lastPoint = '';
      feedTimer = setInterval(feedPointer, 33);
    } else if (!want && feedTimer) {
      clearInterval(feedTimer);
      feedTimer = null;
    }
    const clicks = want && (liveSpec?.live?.ripple ?? 1) > 0;
    if (!host.child) clicksOn = false; // a new helper starts with clicks off
    if (clicks !== clicksOn) {
      clicksOn = clicks;
      if (clicks || host.child) host.call(`clicks ${clicks ? 1 : 0}`).catch(() => {});
    }
  }
  function feedPointer() {
    const p = screen.getCursorScreenPoint();
    const key = `${p.x},${p.y}`;
    if (key === lastPoint) return;
    lastPoint = key;
    for (const r of liveRecs()) {
      const b = r.display.bounds;
      const x = (p.x - b.x) / b.width;
      const y = (p.y - b.y) / b.height;
      const inside = x >= 0 && x < 1 && y >= 0 && y < 1;
      js(r.win, `wall.pointer(${x.toFixed(4)},${y.toFixed(4)},${inside})`).catch(() => {});
    }
  }
  function onClick(ev) {
    if (!feedTimer) return;
    const p = screen.screenToDipPoint({ x: Number(ev.x) || 0, y: Number(ev.y) || 0 });
    for (const r of liveRecs()) {
      const b = r.display.bounds;
      if (p.x < b.x || p.y < b.y || p.x >= b.x + b.width || p.y >= b.y + b.height) continue;
      js(r.win, `wall.ripple(${((p.x - b.x) / b.width).toFixed(4)},${((p.y - b.y) / b.height).toFixed(4)})`).catch(() => {});
    }
  }

  let building = null;
  async function build() {
    if (!win32 || !state.enabled || stopping) return;
    if (building) return building;
    building = (async () => {
      const spec = await specOf(itemOf(state.current));
      const displays = screen.getAllDisplays();
      for (const [id, rec] of wins) {
        if (!displays.some((d) => d.id === id && JSON.stringify(d.bounds) === JSON.stringify(rec.display.bounds))) {
          rec.closing = true;
          if (!rec.win.isDestroyed()) rec.win.destroy();
          wins.delete(id);
        }
      }
      for (const d of displays) if (!wins.has(d.id)) await openOn(d, spec);
      startWatch();
    })().finally(() => { building = null; });
    return building;
  }
  function scheduleRebuild(ms) {
    clearTimeout(rebuildTimer);
    rebuildTimer = setTimeout(() => build().catch((e) => note(`wallpaper build: ${e.message}`)), ms);
  }

  // ---- Watching: Explorer restarts, windows covering the screen (OcclusionGate) ----
  let watchTimer = null;
  let ticks = 0;
  function startWatch() {
    if (watchTimer) return;
    watchTimer = setInterval(watch, 1000);
  }
  function stopWatch() {
    clearInterval(watchTimer);
    watchTimer = null;
  }
  async function watch() {
    if (!state.enabled || !wins.size || pausedWatch) return;
    const recs = [...wins.values()].filter((r) => r.attached && !r.win.isDestroyed());
    if (!recs.length) return;
    ticks += 1;
    // Still behind the icons? (every 3 s)
    if (ticks % 3 === 0) {
      const alive = await host.call(`alive ${recs.map((r) => r.hwnd).join(' ')}`).catch(() => null);
      if (Array.isArray(alive) && alive.some((a) => !a)) {
        recs.forEach((r, i) => { if (!alive[i]) { r.closing = true; if (!r.win.isDestroyed()) r.win.destroy(); wins.delete(r.display.id); } });
        scheduleRebuild(1500);
        return;
      }
    }
    // Covered: seen at once when uncovered, only after 2 s when covered (like the Mac's gate).
    const rects = recs.map((r) => { const p = screen.dipToScreenRect(null, r.display.bounds); return `${p.x},${p.y},${p.width},${p.height}`; }).join(';');
    const cov = await host.call(`covered ${process.pid} ${rects}`).catch(() => null);
    if (!Array.isArray(cov)) return;
    recs.forEach((r, i) => {
      r.coveredFor = cov[i] ? (r.coveredFor || 0) + 1 : 0;
      const hide = r.coveredFor >= 2;
      if (hide !== !!r.hidden) {
        r.hidden = hide;
        js(r.win, `wall.covered(${hide})`).catch(() => {});
      }
    });
    liveFeed();
  }

  // ---- Choosing ----
  async function apply() {
    const selected = state.current;
    const spec = await specOf(itemOf(selected));
    if (stopping || !state.enabled || selected !== state.current) return;
    // Detached for a moment (system wallpaper change) still counts: the page keeps running.
    for (const rec of wins.values()) if (rec.loaded) js(rec.win, `wall.show(${JSON.stringify(spec)})`).catch(() => {});
    liveSpec = spec.depth ? spec : null;
    liveFeed();
    syncSoon();
  }

  async function select(id, { enable = true } = {}) {
    if (id === 'system') return setEnabled(false);
    if (!items.length) refresh();
    if (!itemOf(id)) refresh();
    if (!itemOf(id)) return publicState();
    state.current = id;
    const turnOn = enable && !state.enabled && win32;
    if (turnOn) state.enabled = true;
    save();
    tell();
    if (turnOn) { await build(); syncSoon(); } else if (state.enabled) await apply();
    restartCarousel();
    return publicState();
  }

  // Previous (-1) / next (+1), round the ends (WallpaperLibrary.step).
  function step(d, { ours = false } = {}) {
    if (!items.length) refresh();
    const list = ours ? items.filter((x) => x.kind !== 'system') : items;
    if (!list.length) return publicState();
    const n = list.length;
    let i = list.findIndex((x) => x.id === publicState().current);
    if (i < 0) i = d > 0 ? -1 : 0;
    return select(list[(((i + d) % n) + n) % n].id);
  }

  async function setEnabled(on) {
    on = !!on && win32;
    if (on === state.enabled) return publicState();
    if (on) {
      refresh();
      if (!firstWallpaper()) return publicState();
      if (!itemOf(state.current) || state.current === 'system') state.current = firstWallpaper().id;
    }
    state.enabled = on;
    save();
    tell();
    if (on) {
      await build();
      syncSoon();
    } else {
      stopWatch();
      closeAll();
      clearTimeout(syncTimer);
      await restoreSystem();
    }
    restartCarousel();
    return publicState();
  }

  // ---- Carousel (setCarousel / restartCarousel): not while the screen is locked or asleep ----
  let carouselTimer = null;
  let asleep = false;
  // Changing the OS image recreates WorkerW on Windows 11. Never detach a visible desktop.
  let locked = false;
  const onLock = () => { asleep = true; locked = true; syncSoon(); };
  const onSuspend = () => { asleep = true; };
  const onUnlock = () => { asleep = false; locked = false; clearTimeout(syncTimer); };
  powerMonitor.on('lock-screen', onLock);
  powerMonitor.on('suspend', onSuspend);
  powerMonitor.on('unlock-screen', onUnlock);
  powerMonitor.on('resume', onUnlock);
  function restartCarousel() {
    clearInterval(carouselTimer);
    carouselTimer = null;
    if (!state.carousel || !state.enabled) return;
    carouselTimer = setInterval(() => { if (!asleep && state.enabled) step(1, { ours: true }); }, state.carouselSeconds * 1000);
  }
  function setCarousel({ on, seconds } = {}) {
    state.carousel = !!on;
    if (seconds != null) state.carouselSeconds = Math.min(Math.max(Number(seconds) || 600, 10), 86400);
    save();
    restartCarousel();
    tell();
    return publicState();
  }

  // ---- The system wallpaper follows (syncSystemWallpaper) ----
  // A still of the current one becomes the Windows wallpaper, so the desktop looks the same before
  // Deskmates starts and wherever the window isn't. The user's own picture is remembered and put back
  // when wallpapers are turned off.
  let syncTimer = null;
  let syncing = false;
  function syncSoon() {
    clearTimeout(syncTimer);
    if (!locked || stopping || !state.enabled) return;
    syncTimer = setTimeout(() => {
      if (syncing) return syncSoon(); // one at a time; this one comes after
      syncSystem().catch((e) => note(`wallpaper sync: ${e.message}`));
    }, 2500);
  }
  const mtimeOf = (id) => { try { return fs.statSync(id).mtimeMs; } catch { return 0; } };
  async function syncSystem() {
    if (!win32 || !state.enabled || syncing || !locked || stopping) return;
    syncing = true;
    try {
      const item = itemOf(state.current);
      // A web preview is a picker thumbnail, never a full-resolution desktop.
      if (!item || item.kind === 'web') return;
      const prim = screen.getPrimaryDisplay();
      const phys = screen.dipToScreenRect(null, prim.bounds);
      // Named by what it shows (path + modified time + size): the same name never changes content.
      const file = path.join(STILLS, `${sha(`${item.id}|${item.kind === 'pixel' ? 0 : mtimeOf(item.id)}|${phys.width}x${phys.height}`)}.jpg`);
      if (!fs.existsSync(file)) {
        const data = await renderStill(item, phys.width, phys.height, prim.bounds);
        if (!data) return;
        fs.mkdirSync(STILLS, { recursive: true });
        const tmp = `${file}.${process.pid}.tmp`;
        fs.writeFileSync(tmp, data);
        fs.renameSync(tmp, file);
        pruneStills(file);
      }
      // Changed again meanwhile, or turned off: the next round (already asked for) does it.
      if (!locked || stopping || !state.enabled || state.current !== item.id) return;
      const now = await host.call('getwall').catch(() => null);
      if (now && path.resolve(now.path || '') === path.resolve(file)) return;
      // The first time: remember the user's own (not one of ours from an earlier run).
      if (now && !state.original && !(now.path || '').startsWith(STILLS)) {
        state.original = { path: now.path || '', style: now.style || '10', tile: now.tile || '0' };
        // The file it was set from may be gone (Windows shows its own copy): keep that copy, to put back.
        if (!state.original.path || !fs.existsSync(state.original.path)) {
          try {
            fs.mkdirSync(DATA, { recursive: true });
            const copy = path.join(DATA, 'original-wallpaper.jpg');
            fs.copyFileSync(path.join(process.env.APPDATA || '', 'Microsoft', 'Windows', 'Themes', 'TranscodedWallpaper'), copy);
            state.original.path = copy;
          } catch (e) { note(`wallpaper: no copy of the original (${e.message})`); }
        }
        save();
      }
      if (!locked || stopping || !state.enabled || state.current !== item.id) return;
      await setWallKeeping(`setwall 10 0 ${file}`);
    } finally {
      syncing = false;
    }
  }
  // Windows 11 24H2 rebuilds the WorkerW when the system wallpaper changes, and a window inside it goes
  // too. So ours step out (hidden) first and go back once the new one is there: the video keeps
  // playing, and for that second the desktop shows the still of the same picture.
  let pausedWatch = false;
  async function setWallKeeping(cmd) {
    const recs = [...wins.values()].filter((r) => r.attached && !r.win.isDestroyed());
    pausedWatch = true;
    try {
      for (const r of recs) { r.attached = false; await host.call(`detach ${r.hwnd}`).catch(() => {}); }
      await host.call(cmd);
      await new Promise((ok) => setTimeout(ok, 1200));
      for (const r of recs) {
        if (r.win.isDestroyed()) continue;
        const p = screen.dipToScreenRect(null, r.display.bounds);
        const res = await host.call(`attach ${r.hwnd} ${p.x} ${p.y} ${p.width} ${p.height}`).catch(() => null);
        if (process.env.DESKMATES_WALL_DEBUG) note(`wallpaper reattach ${r.hwnd}: ${res}`);
        if (res && res !== 'no host') {
          r.attached = true;
          // Chromium saw itself hidden by the detach: say "shown" again or it stops drawing.
          r.win.hide();
          r.win.showInactive();
        } else { r.closing = true; r.win.destroy(); wins.delete(r.display.id); scheduleRebuild(2000); }
      }
    } finally {
      pausedWatch = false;
    }
  }

  async function restoreSystem() {
    const o = state.original;
    if (!o || !win32) return;
    try {
      const now = await host.call('getwall');
      // Only if what is there is still ours (the user may have picked another picture since).
      if ((now?.path || '').startsWith(STILLS)) await host.call(`setwall ${o.style || '10'} ${o.tile || '0'} ${o.path || ''}`);
      state.original = null;
      save();
    } catch (e) { note(`wallpaper restore: ${e.message}`); }
  }
  function pruneStills(keep) {
    try {
      const files = fs.readdirSync(STILLS).filter((f) => f.endsWith('.jpg')).map((f) => path.join(STILLS, f)).filter((f) => f !== keep);
      if (files.length <= 19) return;
      files.sort((a, b) => fs.statSync(b).mtimeMs - fs.statSync(a).mtimeMs).slice(19).forEach((f) => fs.rmSync(f, { force: true }));
    } catch { /* next time */ }
  }

  // ---- Stills and thumbnails: drawn by a hidden copy of the wallpaper page ----
  let worker = null;
  let workerIdle = null;
  let queue = Promise.resolve();
  async function workerWin() {
    clearTimeout(workerIdle);
    if (worker && !worker.isDestroyed()) return worker;
    worker = makeWindow(screen.getPrimaryDisplay(), { worker: true });
    worker.setSize(320, 180);
    await worker.loadFile(PAGE);
    return worker;
  }
  // One at a time; the hidden page closes after half a minute with nothing to do.
  function renderStill(item, w, h, screenSize) {
    const job = queue.then(async () => {
      const win = await workerWin();
      const spec = await specOf(item);
      const url = await js(win, `wall.still(${JSON.stringify(spec)}, ${w}, ${h}, ${JSON.stringify({ width: screenSize.width, height: screenSize.height })})`);
      return url ? Buffer.from(String(url).split(',')[1], 'base64') : null;
    }).catch((e) => { note(`wallpaper still ${path.basename(item.id)}: ${e.message}`); return null; }).finally(() => {
      clearTimeout(workerIdle);
      workerIdle = setTimeout(() => { if (worker && !worker.isDestroyed()) worker.destroy(); worker = null; }, 30000);
    });
    queue = job;
    return job;
  }

  // The island's tile picture: a file URL. Web and workshop items have their own preview; videos are
  // taken at 3 s and the campfire painted, both kept in THUMBS.
  const thumbJobs = new Map();
  async function thumb(id) {
    const item = itemOf(id);
    if (!item) return null;
    if (item.kind === 'system') {
      // The picture file it was set from, else Windows' own copy of what's shown (the file may be gone;
      // the copy is ours while ours are on, so then only the saved original counts).
      const set = state.original?.path || (await host.call('getwall').catch(() => null))?.path || '';
      const cached = path.join(process.env.APPDATA || '', 'Microsoft', 'Windows', 'Themes', 'TranscodedWallpaper');
      const p = [set, state.enabled ? '' : cached].find((f) => f && !f.startsWith(STILLS) && fs.existsSync(f));
      if (!p) return null;
      const file = path.join(THUMBS, `${sha(`system|${p}|${mtimeOf(p)}`)}.jpg`);
      if (!fs.existsSync(file)) {
        const img = nativeImage.createFromBuffer(fs.readFileSync(p));
        if (img.isEmpty()) return null;
        const { width, height } = img.getSize();
        const k = Math.max(320 / width, 180 / height);
        fs.mkdirSync(THUMBS, { recursive: true });
        fs.writeFileSync(file, img.resize({ width: Math.round(width * k), height: Math.round(height * k), quality: 'good' }).toJPEG(85));
      }
      return pathToFileURL(file).href;
    }
    if (item.preview) return pathToFileURL(item.preview).href;
    if (item.kind === 'web') return null;
    const prim = screen.getPrimaryDisplay().bounds;
    const file = path.join(THUMBS, `${sha(`${id}|${item.kind === 'pixel' ? `${prim.width}x${prim.height}` : mtimeOf(id)}`)}.jpg`);
    if (fs.existsSync(file)) return pathToFileURL(file).href;
    if (!thumbJobs.has(file)) {
      thumbJobs.set(file, renderStill(item, 320, 180, prim).then((data) => {
        if (!data) return null;
        fs.mkdirSync(THUMBS, { recursive: true });
        fs.writeFileSync(file, data);
        return pathToFileURL(file).href;
      }).finally(() => thumbJobs.delete(file)));
    }
    return thumbJobs.get(file);
  }

  // ---- Adding videos (WallpaperImport.choose / add): copied into LIB, shown, then a depth map ----
  // A name not taken in LIB. Depth maps pair by name, so a .mp4 and a .mov of the same name don't mix.
  function freeName(base, ext) {
    const taken = (b) => [...VIDEO_EXT, '.depth.png', '.live.json'].some((e) => fs.existsSync(path.join(LIB, `${b}${e}`)));
    let name = base;
    let n = 2;
    while (taken(name)) name = `${base} ${n++}`;
    return path.join(LIB, `${name}${ext}`);
  }

  // Status for the island: the depth maps and the Wallpaper Engine import each say what they do;
  // shown is whichever spoke last, and nothing once neither is busy.
  let depthPending = 0;
  let depthStatus = null;
  let weStatus = null;
  const setStatus = () => {
    status = weStatus || depthStatus || null;
    tell();
  };
  const fail = (code, name, text) => { error = { code, name: name || '', text }; tell(); };

  // The still a depth map is made from: the median of 9 frames at 518 x 392, decoded by the hidden
  // copy of the wallpaper page (the same one that draws thumbnails).
  function stillFor(file) {
    const job = queue.then(async () => {
      const win = await workerWin();
      const r = await js(win, `wall.frames(${JSON.stringify(pathToFileURL(file).href)}, 9, 518, 392)`);
      return r ? new Uint8Array(r.buffer ? r.buffer.slice(r.byteOffset, r.byteOffset + r.byteLength) : r) : null;
    }).finally(() => {
      clearTimeout(workerIdle);
      workerIdle = setTimeout(() => { if (worker && !worker.isDestroyed()) worker.destroy(); worker = null; }, 30000);
    });
    queue = job.catch(() => null);
    return job;
  }

  const depth = createDepth({ dataDir: DATA, note, L });
  function makeDepth(file) {
    if (!win32) return;
    depthPending += 1;
    depthStatus = L('做深度圖…', 'Making depth map…');
    setStatus();
    depth.make(file, { still: stillFor, status: (s) => { depthStatus = s; setStatus(); } }).then(() => {
      refresh();
      // Showing this one: show it again, and the parallax is there.
      if (state.enabled && state.current === file) apply().catch(() => {});
    }).catch((e) => {
      note(`wallpaper depth ${path.basename(file)}: ${e.message}`);
      fail('depth', path.basename(file), L('影片放好了，但深度圖沒做成：', 'Video added, but the depth map failed: ') + e.message);
    }).finally(() => {
      depthPending -= 1;
      if (!depthPending) depthStatus = null;
      setStatus();
    });
  }
  async function add(paths) {
    if (!Array.isArray(paths) || !paths.length) {
      const r = await dialog.showOpenDialog({
        title: L('選影片當桌布（會複製一份）', 'Pick videos for wallpapers (copied in)'),
        properties: ['openFile', 'multiSelections'],
        filters: [{ name: L('影片', 'Videos'), extensions: ['mp4', 'webm', 'mov', 'm4v'] }],
      });
      if (r.canceled) return publicState();
      paths = r.filePaths;
    }
    const videos = paths.filter((p) => typeof p === 'string' && VIDEO_EXT.has(path.extname(p).toLowerCase()));
    if (!videos.length) return publicState();
    error = null;
    depthStatus = L('複製中…', 'Copying…');
    depthPending += 1; // the copying counts as one: the status stays until it is done
    setStatus();
    let first = null;
    const added = [];
    for (const src of videos) {
      try {
        fs.mkdirSync(LIB, { recursive: true });
        let dst = src;
        if (path.resolve(path.dirname(src)) !== path.resolve(LIB)) { // not already in there
          const ext = path.extname(src).toLowerCase();
          dst = freeName(path.basename(src, path.extname(src)), ext);
          await fs.promises.copyFile(src, dst);
        }
        first ||= dst;
        added.push(dst);
      } catch (e) {
        note(`wallpaper copy: ${e.message}`);
        error = { code: 'copy', name: path.basename(src), text: L(`複製不了 ${path.basename(src)}`, `Couldn't copy ${path.basename(src)}`) };
      }
    }
    depthPending -= 1;
    if (!depthPending) depthStatus = null;
    refresh();
    // Then the depth maps, one after another, in the background (a map already newer than its video stays).
    for (const f of added) {
      const d = depthOf(f);
      if (!d || mtimeOf(d) < mtimeOf(f)) makeDepth(f);
    }
    setStatus();
    if (first) return select(first);
    return publicState();
  }

  // The built-in campfire off the strip, or back on it with 顯示營火 (the Mac's setPixelHidden).
  function hidePixel(on) {
    state.hidePixel = on;
    save();
    refresh();
    tell();
    restartCarousel();
    return publicState();
  }

  // A tile's right-click 移除: one we added (a video, or a web wallpaper's folder) goes to the Recycle
  // Bin with its depth map. The campfire is only hidden. Leave Workshop downloads untouched.
  // If it was the one up, the next one takes its place.
  async function remove(id) {
    if (!items.length) refresh();
    const item = itemOf(id);
    const inLib = (p) => path.resolve(p).toLowerCase().startsWith(path.resolve(LIB).toLowerCase() + path.sep);
    if (!item || item.engine) return publicState();
    const builtIn = item.kind === 'pixel';
    if (!builtIn && (!['video', 'web'].includes(item.kind) || !inLib(item.id))) return publicState();
    const wasUp = state.current === id;
    if (wasUp) {
      const list = items.filter((x) => x.kind !== 'system');
      const i = list.findIndex((x) => x.id === id);
      const next = list.filter((x) => x.id !== id)[Math.max(0, i - 1)] || null;
      if (!next && state.enabled) await setEnabled(false);
      state.current = next ? next.id : 'system';
      save();
      tell();
      // Off the screen first: a playing video is locked on Windows.
      if (state.enabled) { await apply(); await new Promise((r) => setTimeout(r, 600)); }
    }
    if (builtIn) return hidePixel(true);
    const gone = item.kind === 'web' ? [path.dirname(item.id)] : [item.id, `${baseOf(item.id)}.depth.png`, `${baseOf(item.id)}.live.json`];
    for (const f of gone) {
      if (!fs.existsSync(f)) continue;
      try { await shell.trashItem(f); } catch (e) {
        note(`wallpaper remove: ${e.message}`);
        try { await fs.promises.rm(f, { recursive: true, force: true }); } catch (e2) {
          error = { code: 'remove', name: path.basename(f), text: L(`刪不掉 ${path.basename(f)}（可能正在播放）`, `Couldn't remove ${path.basename(f)} (maybe still playing)`) };
        }
      }
    }
    refresh();
    tell();
    restartCarousel();
    return publicState();
  }

  // ---- Wallpaper Engine from a Workshop link on the clipboard (WEImport.fromClipboard) ----
  const steam = createSteam({
    dataDir: DATA, libDir: LIB, note, L, freeName,
    status: (s) => { weStatus = s; setStatus(); },
  });
  async function importEngine() {
    if (!win32 || steam.busy()) return publicState();
    const id = itemID(clipboard.readText());
    if (!id) {
      fail('we', '', L('先複製創意工坊的網址（或編號），再按一次', 'Copy a Workshop link (or ID) first, then press again'));
      return publicState();
    }
    error = null;
    weBusy = true;
    tell();
    // Runs on; the island hears about it through the 'wallpaper' broadcasts.
    steam.run(id).then(async (r) => {
      weStatus = null;
      weBusy = false;
      setStatus();
      if (r.kind === 'video') await add([r.file]);
      else {
        refresh();
        const it = items.find((i) => i.id === r.file) || items.find((i) => i.id.startsWith(r.dir + path.sep));
        if (it) await select(it.id);
        else tell();
      }
    }).catch((e) => {
      weStatus = null;
      weBusy = false;
      error = { code: 'we', name: id, text: e.message };
      setStatus();
    });
    return publicState();
  }

  // ---- Wiring ----
  screen.on('display-added', () => scheduleRebuild(1000));
  screen.on('display-removed', () => scheduleRebuild(1000));
  screen.on('display-metrics-changed', () => scheduleRebuild(1500));

  handle('wallpaper:state', () => { refresh(); return publicState(); });
  handle('wallpaper:select', (id) => select(String(id)));
  handle('wallpaper:step', (d) => step(Number(d) < 0 ? -1 : 1));
  handle('wallpaper:enable', (on) => setEnabled(on));
  handle('wallpaper:carousel', (arg) => setCarousel({ on: !!arg?.on, seconds: INTERVALS.includes(Number(arg?.seconds)) ? Number(arg.seconds) : undefined }));
  handle('wallpaper:engine', (on) => { state.engine = !!on; save(); refresh(); tell(); return publicState(); });
  handle('wallpaper:add', (paths) => add(paths));
  handle('wallpaper:thumb', (id) => thumb(String(id)));
  handle('wallpaper:remove', (id) => remove(String(id)));
  handle('wallpaper:campfire', () => hidePixel(false));
  // The Wallpaper Engine pill: a Workshop link from the clipboard; 'cancel' stops the one running.
  handle('wallpaper:import', (arg) => {
    if (arg === 'cancel') { steam.cancel(); return publicState(); }
    return importEngine();
  });

  refresh();
  if (state.hidePixel && !firstWallpaper() && state.enabled) {
    setEnabled(false).catch((e) => note(`wallpaper restore: ${e.message}`));
  }
  if (state.enabled && win32) {
    // Back on from last time: wait for the desktop to be up after a login.
    setTimeout(() => { build().then(syncSoon).catch((e) => note(`wallpaper build: ${e.message}`)); }, 1500);
  }
  restartCarousel();

  function stop() {
    stopping = true;
    steam.cancel();
    clearInterval(feedTimer);
    feedTimer = null;
    clearTimeout(rebuildTimer);
    clearTimeout(syncTimer);
    clearInterval(carouselTimer);
    clearTimeout(workerIdle);
    stopWatch();
    closeAll();
    if (worker && !worker.isDestroyed()) worker.destroy();
    host.stop();
    folders.stop();
    powerMonitor.removeListener('lock-screen', onLock);
    powerMonitor.removeListener('suspend', onSuspend);
    powerMonitor.removeListener('unlock-screen', onUnlock);
    powerMonitor.removeListener('resume', onUnlock);
  }
  app.once('will-quit', () => { if (!stopping) stop(); });
  // 恢復初始設定 without the wallpapers (reset.js): ours off, the user's own back, and the files let go.
  async function leave() {
    await setEnabled(false).catch((e) => note(`wallpaper off: ${e.message}`));
    stop();
    await new Promise((r) => setTimeout(r, 600)); // a video that was playing is locked on Windows a little longer
  }
  return { stop, leave };
}

module.exports = { setup, FolderServer };
