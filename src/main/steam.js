// The wallpaper page's "Wallpaper Engine" pill (the Mac's WallpaperEngine.swift): copy a Workshop link
// (or its number), press the pill -> download that one item from Steam -> a video goes into the
// wallpaper folder (and gets its depth map), a web wallpaper's folder goes in as it is, a scene is
// turned into a looping video by we_pkg.py + we_scene.py (needs uv and ffmpeg) and then goes in.
// The account must own Wallpaper Engine.
//
// Downloads go through DepotDownloader (open source; fetched from GitHub on first use and checked
// against the SHA-256 below). Login: the first time a QR code shows on the island, for the Steam
// mobile app; the password never passes through Deskmates. DepotDownloader remembers the login
// (-remember-password keeps a login token, not the password) in .NET's IsolatedStorage
// (%LOCALAPPDATA%\IsolatedStorage\...\AssemFiles\account.config); the account name is kept here so
// the next time needs no QR.
//
// createSteam(opts) -> { itemID(text), run(id), cancel(), busy() }
const { net } = require('electron');
const { spawn, execFileSync } = require('child_process');
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const zlib = require('zlib');

const APP = '431960';
const CONTENT_DEPOT = '431961';
const DD_VERSION = '3.4.0';
// DepotDownloader 3.4.0's Windows zips (change together with the version).
const DD_SHA256 = {
  x64: '41c9e9f0df54b3ad02e67a11726756e5c73283bd7c2e1b04acfa5ae4c2ed3767',
  arm64: '1449ba47775e9974036e615bedf00d72bef747cc5b93a78048ed4e0b2c63b2b3',
};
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

// The last QR code DepotDownloader printed: one module = two characters, "██" dark, "  " light, one
// line a row (it leaves a quiet zone round it). Rows of '1'/'0', cut to the dark part, or null.
function parseQR(text) {
  const at = text.lastIndexOf('sign in with this QR code');
  if (at < 0) return null;
  const lines = text.slice(at).split('\n').slice(1).map((l) => l.replace(/\r$/, ''));
  const rows = [];
  for (const line of lines) {
    if (!line.includes('█')) { if (rows.length) break; else continue; }
    const chars = [...line];
    const row = [];
    for (let i = 0; i < chars.length; i += 2) row.push(chars[i] === '█');
    rows.push(row);
  }
  if (rows.length < 21) return null; // not all printed yet
  const w = Math.max(...rows.map((r) => r.length));
  let first = Infinity;
  let last = -1;
  for (const r of rows) {
    const f = r.indexOf(true);
    const l = r.lastIndexOf(true);
    if (f >= 0) first = Math.min(first, f);
    if (l >= 0) last = Math.max(last, l);
  }
  if (!(first <= last) || last >= w) return null;
  const cut = rows.map((r) => [...r, ...Array(Math.max(0, w - r.length)).fill(false)].slice(first, last + 1).map((b) => (b ? '1' : '0')).join(''));
  if (cut.length !== cut[0].length) return null; // a QR code is square: not finished printing
  return cut;
}

// DepotDownloader writes in the console's code page (950 here: "█" is two bytes). UTF-8 when it is
// UTF-8 (a console set to 65001), else the system's OEM code page.
let oemDecoder = null;
function decodeConsole(buf) {
  if (buf.includes(Buffer.from('█', 'utf8'))) return buf.toString('utf8');
  if (!oemDecoder) {
    let cp = 437;
    try {
      const out = execFileSync('reg', ['query', 'HKLM\\SYSTEM\\CurrentControlSet\\Control\\Nls\\CodePage', '/v', 'OEMCP'], { windowsHide: true, encoding: 'utf8', timeout: 5000 });
      cp = Number(/OEMCP\s+REG_SZ\s+(\d+)/.exec(out)?.[1]) || 437;
    } catch { /* the usual one */ }
    const name = { 65001: 'utf-8', 950: 'big5', 936: 'gbk', 932: 'shift_jis', 949: 'euc-kr', 866: 'ibm866', 874: 'windows-874' }[cp] || (cp >= 1250 && cp <= 1258 ? `windows-${cp}` : null);
    try { oemDecoder = name ? new TextDecoder(name) : null; } catch { oemDecoder = null; }
    // The DOS code pages (437, 850...): "█" is 0xDB; nothing else that matters here is outside ASCII.
    if (!oemDecoder) oemDecoder = { decode: (b) => Buffer.from(b).toString('latin1').replace(/\u00db/g, '█') };
  }
  return oemDecoder.decode(buf);
}

// The account name DepotDownloader remembered after a QR login: account.config (deflated protobuf)
// in .NET's IsolatedStorage. The names in its LoginTokens map (field 3); failing that, the first
// readable run that looks like an account name (as the Mac does).
function rememberedAccount() {
  const roots = [process.env.LOCALAPPDATA, process.env.APPDATA].filter(Boolean).map((r) => path.join(r, 'IsolatedStorage'));
  const found = [];
  const walk = (dir, depth) => {
    let ents = [];
    try { ents = fs.readdirSync(dir, { withFileTypes: true }); } catch { return; }
    for (const e of ents) {
      const p = path.join(dir, e.name);
      if (e.isDirectory() && depth < 6) walk(p, depth + 1);
      else if (e.name === 'account.config') { try { found.push({ p, t: fs.statSync(p).mtimeMs }); } catch { /* gone */ } }
    }
  };
  roots.forEach((r) => walk(r, 0));
  found.sort((a, b) => b.t - a.t);
  for (const { p } of found) {
    let data;
    try {
      const raw = fs.readFileSync(p);
      if (!raw.length) continue;
      try { data = zlib.inflateRawSync(raw); } catch { try { data = zlib.inflateSync(raw); } catch { data = raw; } }
    } catch { continue; }
    const ok = (s) => /^[A-Za-z0-9_]{3,64}$/.test(s);
    // protobuf: field 3 (LoginTokens) entries are { 1: name, 2: token }
    try {
      let i = 0;
      const varint = () => { let v = 0; let s = 0; let b; do { b = data[i++]; v += (b & 0x7f) * 2 ** s; s += 7; } while (b & 0x80 && i < data.length); return v; };
      while (i < data.length) {
        const key = varint();
        const field = Math.floor(key / 8);
        const wire = key & 7;
        if (wire === 2) {
          const len = varint();
          const sub = data.subarray(i, i + len);
          i += len;
          if (field === 3 && sub[0] === 0x0a) {
            const n = sub[1];
            const name = sub.subarray(2, 2 + n).toString('utf8');
            if (ok(name)) return name;
          }
        } else if (wire === 0) varint();
        else if (wire === 1) i += 8;
        else if (wire === 5) i += 4;
        else break;
      }
    } catch { /* not what was expected: the plain way below */ }
    const runs = Buffer.from(data).toString('latin1').split(/[^\x21-\x7e]+/).filter((s) => s.length >= 2);
    const name = runs.find(ok);
    if (name) return name;
  }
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

function createSteam({ dataDir, libDir, note = () => {}, L = (zh) => zh, status = () => {}, qr = () => {}, getUser = () => null, setUser = () => {}, freeName }) {
  const DD_DIR = path.join(dataDir, 'tools', 'DepotDownloader');
  const DD = path.join(DD_DIR, 'DepotDownloader.exe');
  const ASSETS = path.join(dataDir, 'we-assets');
  let busy = false;
  let stopAsked = false;
  let running = null; // the child process, to cancel
  let fetching = null; // the first download of the tool, to cancel

  const checkStop = () => { if (stopAsked) throw new Oops(L('取消了', 'Cancelled')); };

  // GET url -> file, redirects followed; 60 s without a byte or 10 minutes in all: failed.
  function download(url, file) {
    return new Promise((ok, fail) => {
      const req = net.request({ url, redirect: 'follow', useSessionCookies: false });
      fetching = req;
      let idle = null;
      const all = setTimeout(() => { req.abort(); fail(new Error('timed out')); }, 10 * 60000);
      const poke = () => { clearTimeout(idle); idle = setTimeout(() => { req.abort(); fail(new Error('stalled')); }, 60000); };
      const done = (e) => { clearTimeout(all); clearTimeout(idle); fetching = null; if (e) fail(e); else ok(); };
      poke();
      req.on('response', (res) => {
        if (res.statusCode !== 200) { res.resume?.(); return done(new Error(`HTTP ${res.statusCode}`)); }
        const out = fs.createWriteStream(file);
        res.on('data', (d) => { poke(); out.write(d); });
        res.on('end', () => out.end(() => done()));
        res.on('error', (e) => out.end(() => done(e)));
        res.on('aborted', () => out.end(() => done(new Error('aborted'))));
      });
      req.on('abort', () => done(new Error('aborted')));
      req.on('error', done);
      req.end();
    });
  }

  // First time: DepotDownloader (~33 MB) into userData/tools.
  async function ensureTool() {
    if (fs.existsSync(DD)) return;
    status(L('第一次：下載 Steam 下載工具（約 30MB）…', 'First time: downloading the Steam downloader (~30 MB)…'));
    const arch = process.arch === 'arm64' ? 'arm64' : 'x64';
    const url = `https://github.com/SteamRE/DepotDownloader/releases/download/DepotDownloader_${DD_VERSION}/DepotDownloader-windows-${arch}.zip`;
    const zip = path.join(os.tmpdir(), `deskmates-dd-${crypto.randomUUID()}.zip`);
    const part = path.join(path.dirname(DD_DIR), 'DepotDownloader.part');
    try {
      try { await download(url, zip); } catch (e) {
        checkStop();
        note(`DepotDownloader: ${e.message}`);
        throw new Oops(L('下載工具抓不下來（看看網路）', "Couldn't download the Steam downloader (check the network)"));
      }
      const hash = crypto.createHash('sha256').update(fs.readFileSync(zip)).digest('hex');
      if (hash !== DD_SHA256[arch]) throw new Oops(L('下載工具的檢查碼對不上，沒有裝', 'The Steam downloader failed its checksum; not installed'));
      fs.rmSync(part, { recursive: true, force: true });
      fs.mkdirSync(part, { recursive: true });
      // Windows' own tar (bsdtar) reads zips; PowerShell's Expand-Archive when it isn't there.
      try {
        execFileSync(path.join(process.env.SystemRoot || 'C:\\Windows', 'System32', 'tar.exe'), ['-xf', zip, '-C', part], { windowsHide: true, stdio: 'ignore', timeout: 120000 });
      } catch {
        execFileSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', 'Expand-Archive -LiteralPath $args[0] -DestinationPath $args[1] -Force', zip, part], { windowsHide: true, stdio: 'ignore', timeout: 180000 });
      }
      if (!fs.existsSync(path.join(part, 'DepotDownloader.exe'))) throw new Oops(L('下載工具解不開', "Couldn't unpack the Steam downloader"));
      fs.rmSync(DD_DIR, { recursive: true, force: true });
      fs.renameSync(part, DD_DIR);
    } catch (e) {
      fs.rmSync(part, { recursive: true, force: true });
      if (e instanceof Oops) throw e;
      throw new Oops(L('下載工具放不進來', "Couldn't install the Steam downloader"));
    } finally {
      fs.rmSync(zip, { force: true });
    }
  }

  // Run a program to the end; output (stdout + stderr) as text. onText sees it as it comes.
  function sh(exe, args, { cwd, env, decode = (b) => b.toString('utf8'), onText } = {}) {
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
        // Only the last part matters (download progress goes on for a long time).
        while (size > 400000 && bufs.length > 1) size -= bufs.shift().length;
        onText?.(() => decode(Buffer.concat(bufs).subarray(-60000)));
      };
      child.stdout.on('data', take);
      child.stderr.on('data', take);
      child.on('error', (e) => { bufs.push(Buffer.from(`\n${e.message}`)); });
      child.on('close', (code) => {
        if (running === child) running = null;
        ok({ ok: code === 0, cancelled: stopAsked, out: decode(Buffer.concat(bufs)) });
      });
    });
  }

  // One DepotDownloader run; a QR code in its output is shown on the island (it changes about every
  // 30 s; the island follows).
  function runDD(args) {
    let shown = '';
    return sh(DD, args, {
      cwd: DD_DIR,
      decode: decodeConsole,
      onText: (text) => {
        const bits = parseQR(text());
        const key = bits ? bits.join('') : '';
        if (bits && key !== shown) { shown = key; qr(bits); }
      },
    });
  }

  const authFailed = (out) => ['Unable to get steam3 credentials', 'Failed to authenticate', 'InvalidPassword', 'Enter account password', 'AccountLogonDenied', 'InitializeSteam failed']
    .some((s) => out.toLowerCase().includes(s.toLowerCase()));

  function checked(r) {
    if (r.cancelled) throw new Oops(L('取消了', 'Cancelled'));
    const low = r.out.toLowerCase();
    if (low.includes('not available from this account') || low.includes('accessdenied')) {
      throw new Oops(L('這個 Steam 帳號沒有 Wallpaper Engine', "This Steam account doesn't own Wallpaper Engine"));
    }
    if (!r.ok) throw new Oops(L('Steam 下載失敗：', 'Steam download failed: ') + tail(r.out));
    return r.out;
  }

  // Remembered login if there is one; else (or when it has expired) a QR code on the island.
  async function steam(args) {
    const user = getUser() || rememberedAccount();
    if (user) {
      const r = await runDD([...args, '-username', user, '-remember-password']);
      if (r.cancelled || !authFailed(r.out)) return checked(r);
      setUser(null); // expired: log in again with a QR code
    }
    checkStop();
    status(L('用手機 Steam App 掃島上的 QR 碼登入', 'Scan the QR code on the island with the Steam mobile app'));
    const r = await runDD([...args, '-qr', '-remember-password']);
    qr(null);
    if (r.cancelled) throw new Oops(L('取消了', 'Cancelled'));
    if (authFailed(r.out)) throw new Oops(L('Steam 登入沒成功（QR 碼過期或斷線），再按一次', "Steam login didn't go through (QR expired or connection dropped); press again"));
    // "Success! Next time you can login with -username NAME -remember-password instead of -qr."
    const name = /-username\s+(\S+)\s+-remember-password/.exec(r.out)?.[1] || rememberedAccount();
    if (name && /^[A-Za-z0-9_]{3,64}$/.test(name)) setUser(name);
    return checked(r);
  }

  // Scenes use Wallpaper Engine's own materials and particle textures: the first time, only the
  // assets folder of its content depot (~85 MB).
  async function ensureAssets() {
    if (fs.existsSync(path.join(ASSETS, 'assets', 'materials'))) return;
    status(L('第一次：下載 Wallpaper Engine 的素材（約 85MB）…', "First time: downloading Wallpaper Engine's assets (~85 MB)…"));
    const tmp = path.join(os.tmpdir(), `deskmates-weassets-${crypto.randomUUID()}`);
    fs.mkdirSync(tmp, { recursive: true });
    try {
      const list = path.join(tmp, 'files.txt');
      fs.writeFileSync(list, 'regex:^assets/\n');
      const out = path.join(tmp, 'depot');
      await steam(['-app', APP, '-depot', CONTENT_DEPOT, '-filelist', list, '-dir', out]);
      if (!fs.existsSync(path.join(out, 'assets', 'materials'))) throw new Oops(L('Wallpaper Engine 的素材下載不了', "Couldn't download Wallpaper Engine's assets"));
      fs.mkdirSync(ASSETS, { recursive: true });
      fs.rmSync(path.join(ASSETS, 'assets'), { recursive: true, force: true });
      try { fs.cpSync(path.join(out, 'assets'), path.join(ASSETS, 'assets'), { recursive: true }); } catch {
        throw new Oops(L('Wallpaper Engine 的素材放不進來', "Couldn't keep Wallpaper Engine's assets"));
      }
    } finally {
      fs.rmSync(tmp, { recursive: true, force: true });
    }
  }

  // A scene: unpack scene.pkg, then draw layers, effects and particles as a 22 s loop (4K; minutes).
  async function scene(src, title) {
    const uv = tool('uv');
    if (!uv) throw new Oops(L('場景桌布要先裝 uv：winget install astral-sh.uv', 'Scene wallpapers need uv: winget install astral-sh.uv'));
    const ffmpeg = tool('ffmpeg');
    if (!ffmpeg) throw new Oops(L('場景桌布要先裝 ffmpeg：winget install Gyan.FFmpeg', 'Scene wallpapers need ffmpeg: winget install Gyan.FFmpeg'));
    if (!fs.existsSync(path.join(TOOLS_DIR, 'we_scene.py'))) throw new Oops(L('app 裡找不到轉換工具', 'The converter is missing from the app'));
    await ensureAssets();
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
      const r = await sh(uv, [...py, path.join(TOOLS_DIR, 'we_scene.py'), sceneDir, path.join(ASSETS, 'assets'), out], { cwd: tmp, env });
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
    await ensureTool();
    checkStop();
    const down = path.join(dataDir, 'we-downloads', id);
    fs.rmSync(down, { recursive: true, force: true });
    fs.mkdirSync(down, { recursive: true });
    try {
      status(L('從 Steam 下載…', 'Downloading from Steam…'));
      await steam(['-app', APP, '-pubfile', id, '-dir', down]);
      let proj = {};
      try { proj = JSON.parse(fs.readFileSync(path.join(down, 'project.json'), 'utf8').replace(/^\uFEFF/, '')); } catch { /* below */ }
      if (!proj || typeof proj !== 'object' || !Object.keys(proj).length) {
        throw new Oops(L('下載不了（這個帳號要有買 Wallpaper Engine，網址也要對）', 'Download failed (the account must own Wallpaper Engine, and the link must be right)'));
      }
      const type = String(proj.type || '').toLowerCase();
      const title = fileName(proj.title || id);
      fs.mkdirSync(libDir, { recursive: true });
      fs.rmSync(path.join(down, '.DepotDownloader'), { recursive: true, force: true });
      if (type === 'video') {
        const noVideo = () => new Oops(L('影片桌布裡找不到影片', 'No video inside this wallpaper'));
        if (typeof proj.file !== 'string' || !VIDEO_EXT.has(path.extname(proj.file).toLowerCase())) throw noVideo();
        const src = path.resolve(down, proj.file);
        const rel = path.relative(down, src);
        if (!rel || rel.startsWith('..') || path.isAbsolute(rel) || !fs.existsSync(src)) throw noVideo(); // not outside the download
        const dst = freeName(title, path.extname(src).toLowerCase());
        try { fs.renameSync(src, dst); } catch {
          try { fs.copyFileSync(src, dst); } catch { throw new Oops(L('放不進桌布資料夾', "Couldn't move it into the wallpaper folder")); }
        }
        return { kind: 'video', file: dst };
      }
      if (type === 'web') {
        let name = title;
        let n = 2;
        while (fs.existsSync(path.join(libDir, name))) name = `${title} ${n++}`;
        const dst = path.join(libDir, name);
        try { fs.renameSync(down, dst); } catch {
          try { fs.cpSync(down, dst, { recursive: true }); } catch { throw new Oops(L('放不進桌布資料夾', "Couldn't move it into the wallpaper folder")); }
        }
        const file = typeof proj.file === 'string' ? path.resolve(dst, proj.file) : path.join(dst, 'index.html');
        return { kind: 'web', dir: dst, file };
      }
      if (type === 'scene') return await scene(down, title);
      throw new Oops(L(`這種桌布（${type || '?'}）還不支援`, `This kind of wallpaper (${type || '?'}) isn't supported yet`));
    } finally {
      fs.rmSync(down, { recursive: true, force: true }); // always: the download is never kept
    }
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
      qr(null);
      busy = false;
      running = null;
    }
  }

  // The island's Cancel: stop whatever is running (a download, the QR login, a scene render).
  function cancel() {
    if (!busy) return;
    stopAsked = true;
    if (running?.pid) killTree(running.pid);
    try { fetching?.abort(); } catch { /* done */ }
  }

  return { itemID, run, cancel, busy: () => busy };
}

module.exports = { createSteam, itemID, parseQR, decodeConsole, rememberedAccount, fileName, tool };
