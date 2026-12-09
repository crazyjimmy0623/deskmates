// The wallpaper page's "Wallpaper Engine" pill (the Mac's WallpaperEngine.swift): copy a Workshop link
// (or its number), press the pill -> that item, as Wallpaper Engine itself already downloaded it
// through Steam, goes into the wallpaper folder: a video (and gets its depth map), a web wallpaper's
// folder as it is, a scene turned into a looping video by we_pkg.py + we_scene.py (needs uv and
// ffmpeg) with the materials of the Wallpaper Engine installed on this computer.
//
// Only what is already on this computer is read, as linux-wallpaperengine does: no Steam login, no
// download from Steam, none of Wallpaper Engine's files fetched or kept. An item not subscribed yet
// opens its Workshop page in Steam; the user subscribes there.
//
// createSteam(opts) -> { itemID(text), run(id), cancel(), busy() }; workshopDirs() -> the folders.
const { shell } = require('electron');
const { spawn, execFile, execFileSync } = require('child_process');
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');

const fsp = fs.promises;
const APP = '431960';
const TOOLS_DIR = path.join(__dirname, 'wallpaper-tools').replace('app.asar', 'app.asar.unpacked');
const VIDEO_EXT = new Set(['.mp4', '.webm', '.mov', '.m4v']);

class Oops extends Error {}

// A Workshop link (...filedetails/?id=123) or the bare number.
function itemID(s) {
  const t = String(s || '').trim();
  const m = /[?&]id=(\d{5,})/.exec(t);
  if (m) return m[1];
  return /^\d{5,}$/.test(t) ? t : null;
}

// Every Steam library on this computer (async: never holds up the main thread).
async function steamLibraries() {
  const roots = new Set();
  const out = await new Promise((ok) => {
    execFile('reg', ['query', 'HKCU\\Software\\Valve\\Steam', '/v', 'SteamPath'], { windowsHide: true, encoding: 'utf8', timeout: 5000 }, (e, o) => ok(e ? '' : o));
  });
  const m = /SteamPath\s+REG_SZ\s+(.+)/.exec(out);
  if (m) roots.add(path.normalize(m[1].trim()));
  for (const p of [process.env['ProgramFiles(x86)'], process.env.ProgramFiles]) if (p) roots.add(path.join(p, 'Steam'));
  const libs = new Set();
  for (const r of roots) {
    try {
      const vdf = await fsp.readFile(path.join(r, 'steamapps', 'libraryfolders.vdf'), 'utf8');
      for (const mm of vdf.matchAll(/"path"\s+"([^"]+)"/g)) libs.add(path.normalize(mm[1].replace(/\\\\/g, '\\')));
    } catch { /* not this one */ }
    libs.add(r);
  }
  return [...libs];
}
const exists = (p) => fsp.access(p).then(() => true, () => false);
const existing = async (dirs) => {
  const there = await Promise.all(dirs.map(exists));
  return dirs.filter((_, i) => there[i]);
};

// Where Steam keeps Wallpaper Engine's Workshop items, in every library.
async function workshopDirs() {
  return existing((await steamLibraries()).map((l) => path.join(l, 'steamapps', 'workshop', 'content', APP)));
}

// The installed Wallpaper Engine's own materials (scenes are drawn with them), or null.
async function installedAssets() {
  const found = await existing((await steamLibraries()).map((l) => path.join(l, 'steamapps', 'common', 'wallpaper_engine', 'assets')));
  for (const d of found) if (await exists(path.join(d, 'materials'))) return d;
  return null;
}

// A title as a file name: no slashes, colons, control characters or Windows' reserved ones.
function fileName(s) {
  const t = String(s || '').replace(/[\\/:*?"<>|\x00-\x1f]/g, '').trim();
  const cut = [...t].slice(0, 60).join('').replace(/^[. ]+|[. ]+$/g, '');
  return /^(con|prn|aux|nul|com\d|lpt\d)$/i.test(cut) || !cut ? 'Wallpaper Engine' : cut;
}

// A program on PATH (or where its installer usually puts it).
function tool(name) {
  const exe = `${name}.exe`;
  const home = os.homedir();
  const dirs = [
    ...(process.env.PATH || process.env.Path || '').split(path.delimiter),
    path.join(home, '.local', 'bin'), path.join(home, '.cargo', 'bin'),
    path.join(process.env.LOCALAPPDATA || '', 'Microsoft', 'WinGet', 'Links'),
  ];
  for (const d of dirs) {
    if (!d) continue;
    const p = path.join(d.replace(/^"|"$/g, ''), exe);
    try { if (fs.statSync(p).isFile()) return p; } catch { /* not here */ }
  }
  return null;
}

const tail = (s) => String(s || '').split('\n').map((l) => l.trim()).filter(Boolean).pop() || '';
const killTree = (pid) => { try { execFileSync('taskkill', ['/PID', String(pid), '/T', '/F'], { windowsHide: true, stdio: 'ignore', timeout: 10000 }); } catch { /* gone */ } };

function createSteam({ dataDir, libDir, note = () => {}, L = (zh) => zh, status = () => {}, freeName }) {
  let busy = false;
  let stopAsked = false;
  let running = null; // the child process, to cancel

  // Earlier versions downloaded through a Steam downloader and kept Wallpaper Engine's materials
  // here: gone now.
  for (const d of ['tools/DepotDownloader', 'tools/DepotDownloader.part', 'we-assets', 'we-downloads']) {
    fsp.rm(path.join(dataDir, d), { recursive: true, force: true }).catch(() => {});
  }

  const checkStop = () => { if (stopAsked) throw new Oops(L('取消了', 'Cancelled')); };

  // Run a program to the end; output (stdout + stderr) as text.
  function sh(exe, args, { cwd, env } = {}) {
    return new Promise((ok) => {
      let child;
      try {
        child = spawn(exe, args, { cwd, env, windowsHide: true, stdio: ['ignore', 'pipe', 'pipe'] });
      } catch (e) { return ok({ ok: false, cancelled: false, out: e.message }); }
      running = child;
      const bufs = [];
      let size = 0;
      const take = (d) => {
        bufs.push(d);
        size += d.length;
        while (size > 400000 && bufs.length > 1) size -= bufs.shift().length; // only the end matters
      };
      child.stdout.on('data', take);
      child.stderr.on('data', take);
      child.on('error', (e) => { bufs.push(Buffer.from(`\n${e.message}`)); });
      child.on('close', (code) => {
        if (running === child) running = null;
        ok({ ok: code === 0, cancelled: stopAsked, out: Buffer.concat(bufs).toString('utf8') });
      });
    });
  }

  // A scene: unpack scene.pkg, then draw layers, effects and particles as a 22 s loop (4K; minutes).
  async function scene(src, title) {
    const uv = tool('uv');
    if (!uv) throw new Oops(L('場景桌布要先裝 uv：winget install astral-sh.uv', 'Scene wallpapers need uv: winget install astral-sh.uv'));
    const ffmpeg = tool('ffmpeg');
    if (!ffmpeg) throw new Oops(L('場景桌布要先裝 ffmpeg：winget install Gyan.FFmpeg', 'Scene wallpapers need ffmpeg: winget install Gyan.FFmpeg'));
    if (!fs.existsSync(path.join(TOOLS_DIR, 'we_scene.py'))) throw new Oops(L('app 裡找不到轉換工具', 'The converter is missing from the app'));
    const assets = await installedAssets();
    if (!assets) throw new Oops(L('場景桌布要用這台電腦上 Wallpaper Engine 的素材：請先從 Steam 安裝 Wallpaper Engine', "Scene wallpapers use the materials of Wallpaper Engine on this computer: install Wallpaper Engine from Steam first"));
    checkStop();
    const tmp = path.join(os.tmpdir(), `deskmates-we-${crypto.randomUUID()}`);
    fs.mkdirSync(tmp, { recursive: true });
    // ffmpeg where the script looks for it, whatever PATH Deskmates was started with.
    const env = { ...process.env, PATH: `${path.dirname(ffmpeg)}${path.delimiter}${process.env.PATH || ''}` };
    // -X utf8: its messages come out as UTF-8 (-I ignores PYTHONIOENCODING).
    const py = ['run', '-q', '--with', 'numpy', '--with', 'opencv-python-headless', '--with', 'pillow', '--with', 'lz4', 'python', '-I', '-X', 'utf8'];
    try {
      let sceneDir = src;
      const pkg = path.join(src, 'scene.pkg');
      if (fs.existsSync(pkg)) {
        status(L('拆場景…', 'Unpacking the scene…'));
        sceneDir = path.join(tmp, 'scene');
        const r = await sh(uv, [...py, path.join(TOOLS_DIR, 'we_pkg.py'), pkg, sceneDir], { cwd: tmp, env });
        if (r.cancelled) throw new Oops(L('取消了', 'Cancelled'));
        if (!r.ok) throw new Oops(L('拆不開場景：', "Couldn't unpack the scene: ") + tail(r.out));
      }
      status(L('轉成影片（要幾分鐘）…', 'Rendering to video (a few minutes)…'));
      const out = path.join(tmp, 'out.mp4');
      const r = await sh(uv, [...py, path.join(TOOLS_DIR, 'we_scene.py'), sceneDir, assets, out], { cwd: tmp, env });
      if (r.cancelled) throw new Oops(L('取消了', 'Cancelled'));
      if (!r.ok || !fs.existsSync(out)) throw new Oops(L('這個場景轉不了：', "Couldn't render this scene: ") + tail(r.out));
      // Into the wallpaper folder only when finished: the list never sees half a file.
      fs.mkdirSync(libDir, { recursive: true });
      const dst = freeName(title, '.mp4');
      try { fs.renameSync(out, dst); } catch { fs.copyFileSync(out, dst); }
      return { kind: 'video', file: dst };
    } finally {
      fs.rmSync(tmp, { recursive: true, force: true });
    }
  }

  async function runItem(id) {
    status(L('找這張桌布…', 'Looking for this wallpaper…'));
    let src = null;
    for (const d of await workshopDirs()) {
      if (await exists(path.join(d, id, 'project.json'))) { src = path.join(d, id); break; }
    }
    if (!src) {
      // Not on this computer: its Workshop page in Steam, where the user subscribes to it.
      shell.openExternal(`steam://url/CommunityFilePage/${id}`).catch(() => {});
      throw new Oops(L(
        '這台電腦上還沒有這張：Steam 已打開它的頁面，按「訂閱」，等 Wallpaper Engine 下載好再按一次',
        "It isn't on this computer yet: Steam has opened its page. Subscribe, let Wallpaper Engine download it, then press again",
      ));
    }
    checkStop();
    let proj = {};
    try { proj = JSON.parse((await fsp.readFile(path.join(src, 'project.json'), 'utf8')).replace(/^﻿/, '')); } catch { /* below */ }
    if (!proj || typeof proj !== 'object' || !Object.keys(proj).length) throw new Oops(L('這張桌布讀不出來', "Couldn't read this wallpaper"));
    const type = String(proj.type || '').toLowerCase();
    const title = fileName(proj.title || id);
    const inside = (f) => {
      const p = path.resolve(src, f);
      const rel = path.relative(src, p);
      return rel && !rel.startsWith('..') && !path.isAbsolute(rel) ? p : null; // never outside the item
    };
    fs.mkdirSync(libDir, { recursive: true });
    if (type === 'video') {
      const file = typeof proj.file === 'string' && VIDEO_EXT.has(path.extname(proj.file).toLowerCase()) ? inside(proj.file) : null;
      if (!file || !(await exists(file))) throw new Oops(L('影片桌布裡找不到影片', 'No video inside this wallpaper'));
      status(L('複製中…', 'Copying…'));
      const dst = freeName(title, path.extname(file).toLowerCase());
      try { await fsp.copyFile(file, dst); } catch { throw new Oops(L('放不進桌布資料夾', "Couldn't copy it into the wallpaper folder")); }
      return { kind: 'video', file: dst };
    }
    if (type === 'web') {
      let name = title;
      let n = 2;
      while (fs.existsSync(path.join(libDir, name))) name = `${title} ${n++}`;
      const dst = path.join(libDir, name);
      status(L('複製中…', 'Copying…'));
      try { await fsp.cp(src, dst, { recursive: true }); } catch { throw new Oops(L('放不進桌布資料夾', "Couldn't copy it into the wallpaper folder")); }
      const file = typeof proj.file === 'string' ? path.resolve(dst, proj.file) : path.join(dst, 'index.html');
      return { kind: 'web', dir: dst, file };
    }
    if (type === 'scene') return scene(src, title);
    throw new Oops(L(`這種桌布（${type || '?'}）還不支援`, `This kind of wallpaper (${type || '?'}) isn't supported yet`));
  }

  // id -> { kind: 'video', file } | { kind: 'web', dir, file }. Throws with a message for the island.
  async function run(id) {
    if (busy) throw new Oops(L('還在處理上一個', 'Still working on the last one'));
    busy = true;
    stopAsked = false;
    try {
      return await runItem(id);
    } catch (e) {
      if (e instanceof Oops) throw e;
      note(`wallpaper engine: ${e.stack || e}`);
      throw new Oops(e.message || String(e));
    } finally {
      busy = false;
      running = null;
    }
  }

  // The island's Cancel: stop the scene render (copying is quick and just finishes).
  function cancel() {
    if (!busy) return;
    stopAsked = true;
    if (running?.pid) killTree(running.pid);
  }

  return { itemID, run, cancel, busy: () => busy };
}

module.exports = { createSteam, itemID, workshopDirs, fileName, tool };
