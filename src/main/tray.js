// The island's tray page, main-process side. A copy of the macOS one (mac/Sources/Deskmates/Card/Tray.swift):
// the file tray (Watchers.swift Tray), the clipboard history beside it (Extras.swift ClipHistory)
// and new screenshots dropped into the tray (Extras.swift ScreenshotWatch).
const { app, clipboard, nativeImage, shell, Menu, BrowserWindow } = require('electron');
const fs = require('fs');
const os = require('os');
const path = require('path');

const CLIP_POLL = 1000;
const CLIP_MAX = 200000; // UTF-16 units: bigger copies aren't kept (the Mac's limit)
const ICON = 120; // px: the 60-point icon at 2x, so it stays sharp on a scaled screen
// Clipboard formats that say "don't keep this": the Windows ones a password manager sets
// (KeePass, 1Password, Bitwarden), standing in for the Mac's ConcealedType / TransientType.
const SECRET = ['ExcludeClipboardContentFromMonitorProcessing', 'Clipboard Viewer Ignore'];

function setup(ctx) {
  const { handle, ipcMain, broadcast, store } = ctx;
  const note = ctx.note || (() => {});
  const island = () => store.settings?.island || {};
  const L = (zh, en) => {
    const l = store.settings?.language || 'system';
    return (l === 'system' ? (app.getLocale().startsWith('zh') ? 'zh' : 'en') : l) === 'en' ? en : zh;
  };

  // ---- The tray: only paths, nothing copied. Moved or deleted files drop out (ones on a drive
  // that isn't plugged in stay) --------------------------------------------------------------

  const file = path.join(app.getPath('userData'), 'tray.json');
  let items = [];
  try {
    const raw = JSON.parse(fs.readFileSync(file, 'utf8'));
    if (Array.isArray(raw)) items = raw.filter((p) => typeof p === 'string' && path.isAbsolute(p));
  } catch { /* none yet */ }
  const save = () => {
    try {
      fs.writeFileSync(file, JSON.stringify(items));
    } catch (err) {
      note(`tray save: ${err?.message || err}`);
    }
  };
  const icons = new Map(); // path -> { url, image }
  const looking = new Set();
  // Recording the showreel (--showreel): nothing of this computer's files or clipboard is shown.
  const SHOWREEL = process.argv.includes('--showreel');
  const trayState = () => (SHOWREEL ? { items: [] } : { items: items.map((p) => ({ path: p, name: path.basename(p) || p, icon: icons.get(p)?.url || null })) });
  const sendTray = () => broadcast('tray', trayState());

  // What Explorer shows at "large icons": a picture's preview, everything else its icon, both at
  // the size asked (getFileIcon tops out at 32 px on Windows, blurry at 60).
  async function iconFor(p) {
    if (icons.has(p) || looking.has(p)) return;
    looking.add(p);
    let image = null;
    try {
      image = await nativeImage.createThumbnailFromPath(p, { width: ICON, height: ICON });
    } catch { /* no thumbnail: the plain icon */ }
    if (!image || image.isEmpty()) image = await app.getFileIcon(p, { size: 'large' }).catch(() => null);
    looking.delete(p);
    if (!image || image.isEmpty() || !items.includes(p)) return;
    icons.set(p, { url: image.toDataURL(), image });
    sendTray();
  }

  const add = (paths) => {
    let any = false;
    for (const p of paths) {
      if (typeof p !== 'string' || !path.isAbsolute(p) || items.includes(p)) continue;
      items.push(p);
      any = true;
    }
    if (!any) return;
    save();
    sendTray();
    items.forEach(iconFor);
  };
  const remove = (p) => {
    items = items.filter((q) => q !== p);
    icons.delete(p);
    save();
    sendTray();
  };
  const prune = () => {
    const alive = items.filter((p) => fs.existsSync(p) || !fs.existsSync(path.dirname(p)));
    if (alive.length === items.length) return;
    for (const p of items) if (!alive.includes(p)) icons.delete(p);
    items = alive;
    save();
    sendTray();
  };
  prune();
  items.forEach(iconFor);

  handle('tray:get', () => ({ ...trayState(), clips: clipState() }));
  handle('tray:add', (paths) => add(Array.isArray(paths) ? paths : []));
  handle('tray:open', (p) => (items.includes(p) ? shell.openPath(p) : ''));
  handle('tray:clear', () => {
    items = [];
    icons.clear();
    save();
    sendTray();
  });
  handle('tray:prune', () => prune());
  // Dragging one out of the card: the system drag, with the file's picture under the pointer.
  ipcMain.on('tray:drag', async (e, p) => {
    if (!items.includes(p) || !fs.existsSync(p)) return prune();
    let icon = icons.get(p)?.image;
    icon = icon && !icon.isEmpty() ? icon.resize({ width: 64, height: 64, quality: 'best' }) : await app.getFileIcon(p, { size: 'large' }).catch(() => null);
    // startDrag needs a picture; a clear pixel if even the plain icon can't be had.
    if (!icon || icon.isEmpty()) icon = nativeImage.createFromBuffer(Buffer.alloc(4), { width: 1, height: 1 });
    try {
      e.sender.startDrag({ file: p, icon });
    } catch (err) {
      note(`tray drag: ${err?.message || err}`);
    }
  });
  // Right click: the Mac's context menu, with Explorer for Finder.
  ipcMain.on('tray:menu', (e, p) => {
    if (!items.includes(p)) return;
    Menu.buildFromTemplate([
      { label: L('在檔案總管中顯示', 'Show in Explorer'), click: () => shell.showItemInFolder(p) },
      { label: L('從托盤拿掉', 'Remove from tray'), click: () => remove(p) },
    ]).popup({ window: BrowserWindow.fromWebContents(e.sender) || undefined });
  });

  // ---- Clipboard history: the last few bits of text copied, in memory only. What a password
  // manager marks as secret isn't kept ---------------------------------------------------------

  let clips = [];
  let last = null; // the clipboard's text when last looked at
  let clipTimer = null;
  // clipboardHistory: how many to keep (the Mac's Int, 8 by default; 0 = off). true/false work too.
  const limit = () => {
    const v = island().clipboardHistory;
    if (v === false) return 0;
    if (typeof v === 'number' && Number.isFinite(v)) return Math.max(0, Math.floor(v));
    return 8;
  };
  function clipState() { return { items: SHOWREEL ? [] : clips, limit: limit() }; } // nothing you copied in the recorded tour
  const sendClips = () => broadcast('clips', clipState());
  const push = (s) => {
    clips = [s, ...clips.filter((c) => c !== s)].slice(0, limit());
    sendClips();
  };
  // Electron 44's clipboard is the promise one (read/has/readText/writeText); older ones answer
  // straight away. Raw Windows formats are asked for as "electron application/osclipboard".
  const raw = (f) => `electron application/osclipboard;format="${f}"`;
  async function secret() {
    try {
      if (typeof clipboard.read === 'function') {
        const item = (await clipboard.read())[0];
        const types = item?.types || [];
        if (SECRET.some((f) => types.includes(raw(f)))) return true;
        // Windows' own "keep this out of clipboard history" (Win+V): a DWORD 0.
        if (!types.includes(raw('CanIncludeInClipboardHistory'))) return false;
        const b = new Uint8Array(await (await item.getType(raw('CanIncludeInClipboardHistory'))).arrayBuffer());
        return b.length >= 4 && !b[0] && !b[1] && !b[2] && !b[3];
      }
      if (SECRET.some((f) => clipboard.has(f))) return true;
      const b = clipboard.readBuffer('CanIncludeInClipboardHistory');
      return b.length >= 4 && b.readUInt32LE(0) === 0;
    } catch {
      return false;
    }
  }
  // A sync code copied by the settings card: the key to the save, so not kept here.
  ctx.app?.on?.('deskmates:secret-copy', (s) => { last = s; });
  let polling = false;
  async function pollClip() {
    if (polling) return;
    polling = true;
    try {
      const s = await clipboard.readText();
      if (s === last || !clipTimer) return;
      const first = last === undefined;
      last = s;
      // Kept as copied (indents, spaces at either end), so clicking it gives back exactly that.
      // A sync code is the key to the save: never kept, wherever it was copied from (to paste into the card).
      if (first || typeof s !== 'string' || !s.trim() || s.length > CLIP_MAX || require('./sync-code').normalize(s) || await secret()) return;
      if (s === last) push(s);
    } catch { /* the clipboard is busy: next time */ } finally {
      polling = false;
    }
  }
  // On or off with the setting (off empties it). What is on the clipboard already isn't counted.
  function startClips() {
    const n = limit();
    if (!n) {
      clearInterval(clipTimer);
      clipTimer = null;
      if (clips.length) clips = [];
      return;
    }
    if (clips.length > n) clips = clips.slice(0, n);
    if (clipTimer) return;
    last = undefined; // the first look only notes what is there
    clipTimer = setInterval(pollClip, CLIP_POLL);
    pollClip();
  }
  // Clicking one: copy it again (it moves to the front).
  handle('clip:copy', async (s) => {
    if (typeof s !== 'string') return false;
    last = s;
    push(s);
    await clipboard.writeText(s);
    return true;
  });
  handle('clip:clear', () => {
    clips = [];
    sendClips();
  });

  // ---- New screenshots into the tray: Windows saves Win+PrtScn and Snipping Tool shots in the
  // Screenshots folder (wherever it was moved to, OneDrive too). Only ones taken after it was
  // switched on --------------------------------------------------------------------------------

  const watchers = new Map(); // dir -> fs.FSWatcher
  const seen = new Set();
  const waiting = new Map(); // full path -> timeout
  let shotsOn = false;
  let started = 0;
  let dirs = null; // the Screenshots folders, once found
  let retry = null;

  // The Screenshots known folder from the shell (it follows a move to OneDrive and a translated
  // name), plus the usual places in case it can't be asked.
  function findDirs() {
    const guess = new Set();
    const home = os.homedir();
    try { guess.add(path.join(app.getPath('pictures'), 'Screenshots')); } catch { /* no Pictures */ }
    guess.add(path.join(home, 'Pictures', 'Screenshots'));
    for (const v of ['OneDrive', 'OneDriveConsumer', 'OneDriveCommercial']) if (process.env[v]) guess.add(path.join(process.env[v], 'Pictures', 'Screenshots'));
    if (process.platform !== 'win32') return Promise.resolve([...guess]);
    const cmd = "[Console]::OutputEncoding=[Text.Encoding]::UTF8; try { (New-Object -ComObject Shell.Application).NameSpace('shell:Screenshots').Self.Path } catch {}; "
      + "try { (Get-ItemProperty 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\User Shell Folders').'{B7BEDE81-DF94-4682-A7D8-57A52620B86F}' } catch {}";
    return new Promise((resolve) => {
      require('child_process').execFile('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', cmd], { windowsHide: true, timeout: 15000, encoding: 'utf8' }, (_err, out) => {
        const found = String(out || '').split(/\r?\n/).map((l) => l.trim()).filter((l) => path.isAbsolute(l));
        resolve([...new Set([...found, ...guess])]);
      });
    });
  }

  function shot(full) {
    clearTimeout(waiting.get(full));
    // A moment: the file is still being written when it first shows up.
    waiting.set(full, setTimeout(() => {
      waiting.delete(full);
      if (!shotsOn || seen.has(full)) return;
      fs.stat(full, (err, st) => {
        if (err || !st.isFile() || !st.size || Math.max(st.birthtimeMs, st.mtimeMs) < started - 2000) return;
        seen.add(full);
        add([full]);
        ctx.shotSeen?.(full); // the island's window snip came back (shot.js)
      });
    }, 700));
  }

  function watchDirs() {
    if (!shotsOn || !dirs) return;
    let missing = false;
    for (const dir of dirs) {
      if (watchers.has(dir)) continue;
      if (!fs.existsSync(dir)) { missing = true; continue; }
      try {
        const w = fs.watch(dir, { persistent: false }, (_type, name) => {
          if (name && /\.(png|jpe?g)$/i.test(name)) shot(path.join(dir, String(name)));
        });
        w.on('error', () => {
          w.close();
          watchers.delete(dir);
        });
        watchers.set(dir, w);
      } catch { missing = true; }
    }
    // The folder is made by the first screenshot ever: look again in a while.
    clearTimeout(retry);
    retry = missing ? setTimeout(watchDirs, 30000) : null;
  }

  function startShots() {
    const want = island().screenshotsToTray ?? true;
    if (!want && shotsOn) {
      shotsOn = false;
      for (const w of watchers.values()) w.close();
      watchers.clear();
      clearTimeout(retry);
    }
    if (!want || shotsOn) return;
    shotsOn = true;
    started = Date.now(); // from now on (none taken while it was off)
    if (dirs) return watchDirs();
    findDirs().then((d) => {
      dirs = d;
      watchDirs();
    });
  }

  // For the island's screenshot cell (shot.js): into the tray, and where pictures are saved.
  ctx.trayAdd = add;
  ctx.shotDir = () => (dirs || []).find((d) => fs.existsSync(d)) || null;

  // ---- On and off with the settings ---------------------------------------------------------

  let clipWas = limit();
  const onSettings = () => {
    startShots();
    startClips();
    if (limit() !== clipWas) {
      clipWas = limit();
      sendClips();
    }
  };
  store.on?.('settings', onSettings);
  startShots();
  startClips();

  return {
    stop() {
      clearInterval(clipTimer);
      clearTimeout(retry);
      for (const t of waiting.values()) clearTimeout(t);
      for (const w of watchers.values()) w.close();
      watchers.clear();
      store.off?.('settings', onSettings);
    },
  };
}

module.exports = { setup };
