// The island's screenshot cell, main-process side (mac/Sources/Deskmates/Card/Screenshot.swift ShotTool).
// The Mac hands everything to the system's screencapture; Windows has no such tool to call and wait
// for, so:
//   area / screen          : taken here (desktopCapturer). The area is picked on a frozen copy of
//                            the screen (shot/pick.html: crosshair, drag a box, Esc cancels).
//   window                 : the Snipping Tool's window snip (ms-screenclip:). It saves into the
//                            Screenshots folder, and the tray's watcher brings it in from there.
//   record area / screen   : recorded by the island page (getUserMedia + MediaRecorder), area
//                            picked live with the same picker; the chunks are written here.
// Pictures go to the Screenshots folder ("Deskmates 2026-11-30 14.30.12.png") and onto the
// clipboard; recordings to Videos\Screen Recordings. Both go into the tray.
//   'shot:take' ({ mode, delay })   -> { file } | { external: true } | { cancelled: true } | { error }
//   'shot:area' ({ mode })          -> { sourceId, crop: {x,y,width,height} (pixels), size: {width,height} } | { cancelled } | { error }
//   'shot:rec'  ('begin', { ext }) | ('chunk', bytes) | ('end') | ('abort')
const { app, BrowserWindow, ClipboardItem, clipboard, desktopCapturer, ipcMain, screen, shell } = require('electron');
const fs = require('fs');
const os = require('os');
const path = require('path');

const PRELOAD = path.join(__dirname, '..', 'preload.js');
const PICK = path.join(__dirname, '..', 'renderer', 'shot', 'pick.html');

function setup(ctx) {
  const { handle, broadcast } = ctx;
  const note = ctx.note || (() => {});
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  const stamp = () => {
    const d = new Date();
    const p = (n) => String(n).padStart(2, '0');
    return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())} ${p(d.getHours())}.${p(d.getMinutes())}.${p(d.getSeconds())}`;
  };
  const unique = (dir, base, ext) => {
    let f = path.join(dir, `${base}.${ext}`);
    for (let i = 2; fs.existsSync(f); i++) f = path.join(dir, `${base} (${i}).${ext}`);
    return f;
  };
  // Where the pictures go: the Screenshots folder the tray watches (it follows a move to OneDrive).
  const picDir = () => {
    const dir = ctx.shotDir?.() || path.join(app.getPath('pictures'), 'Screenshots');
    fs.mkdirSync(dir, { recursive: true });
    return dir;
  };
  const videoDir = () => {
    const dir = path.join(app.getPath('videos'), 'Screen Recordings');
    fs.mkdirSync(dir, { recursive: true });
    return dir;
  };
  // Done: into the tray, and a word by the island (ShotTool.done -> shotNote).
  const done = (file, video) => {
    ctx.trayAdd?.([file]);
    broadcast('shot', { saved: file, video });
  };

  const under = () => screen.getDisplayNearestPoint(screen.getCursorScreenPoint());
  // The display's source, its picture at full resolution when asked for.
  async function source(display, picture) {
    const px = { width: Math.round(display.size.width * display.scaleFactor), height: Math.round(display.size.height * display.scaleFactor) };
    const list = await desktopCapturer.getSources({ types: ['screen'], thumbnailSize: picture ? px : { width: 1, height: 1 } });
    const s = list.find((x) => x.display_id === String(display.id)) || (list.length === 1 ? list[0] : null);
    if (!s) throw new Error('no screen source');
    return { s, px };
  }

  // ---- The picker: a window over the whole display, a box dragged on it ----------------------

  let picker = null; // { win, resolve }
  function pick(display, image, lang) {
    if (picker) return Promise.resolve(null);
    return new Promise((resolve) => {
      const b = display.bounds;
      const win = new BrowserWindow({
        x: b.x, y: b.y, width: b.width, height: b.height, show: false, frame: false, transparent: true, backgroundColor: '#00000000',
        resizable: false, movable: false, minimizable: false, maximizable: false, fullscreenable: false, skipTaskbar: true,
        hasShadow: false, alwaysOnTop: true, enableLargerThanScreen: true, title: 'Deskmates',
        webPreferences: { preload: PRELOAD },
      });
      picker = { win, resolve };
      win.setAlwaysOnTop(true, 'screen-saver');
      const finish = (r) => {
        if (!picker || picker.win !== win) return;
        picker = null;
        if (!win.isDestroyed()) win.destroy();
        resolve(r);
      };
      picker.finish = finish;
      win.on('blur', () => finish(null));
      win.on('closed', () => finish(null));
      win.once('ready-to-show', () => {
        win.setBounds(b); // a scaled second screen: placed on it first, then sized in its own scale
        win.show();
        win.focus();
      });
      win.loadFile(PICK, { query: { mode: image ? 'photo' : 'video', ...(image ? { bg: image } : {}), lang: lang === 'en' ? 'en' : 'zh' } });
    });
  }
  ipcMain.on('shot:picked', (e, r) => {
    if (!picker || BrowserWindow.fromWebContents(e.sender) !== picker.win) return;
    const ok = r && [r.x, r.y, r.width, r.height].every(Number.isFinite) && r.width >= 2 && r.height >= 2;
    picker.finish(ok ? r : null);
  });

  // ---- Pictures --------------------------------------------------------------------------------

  let snipAt = 0; // a Snipping Tool window snip was asked for (its file comes in through the tray)
  ctx.shotSeen = () => {
    if (Date.now() - snipAt > 120000) return;
    snipAt = 0;
    broadcast('shot', { snip: true });
  };

  async function savePicture(image) {
    const file = unique(picDir(), `Deskmates ${stamp()}`, 'png');
    const png = image.toPNG();
    fs.writeFileSync(file, png);
    // Copied too, ready to paste (Electron 44's clipboard only has the promise API; older ones writeImage).
    try {
      if (clipboard.writeImage) clipboard.writeImage(image);
      else await clipboard.write([new ClipboardItem({ 'image/png': new Blob([png], { type: 'image/png' }) })]);
    } catch (err) { note(`shot clipboard: ${err?.message || err}`); }
    done(file, false);
    return file;
  }

  handle('shot:take', async (arg = {}) => {
    const mode = String(arg.mode || '');
    const delay = Math.max(0, Math.min(30, Number(arg.delay) || 0));
    try {
      if (mode === 'window') {
        if (delay) await wait(delay * 1000);
        snipAt = Date.now();
        // The Snipping Tool's own window snip (its overlay: hover a window, click it; Esc cancels).
        await shell.openExternal('ms-screenclip://capture/image?window&user-agent=Deskmates')
          .catch(() => shell.openExternal('ms-screenclip:'));
        return { external: true };
      }
      if (mode !== 'screen' && mode !== 'area') return { error: 'mode' };
      if (delay) await wait(delay * 1000);
      const display = under();
      const { s } = await source(display, true);
      const image = s.thumbnail;
      if (!image || image.isEmpty()) return { error: 'empty' };
      if (mode === 'screen') return { file: await savePicture(image) };
      // The area: picked on a still copy (what was there when you clicked, the card already gone).
      const still = path.join(os.tmpdir(), `deskmates-pick-${Date.now()}.jpg`);
      fs.writeFileSync(still, image.toJPEG(92));
      const r = await pick(display, still, arg.lang);
      fs.rm(still, () => {});
      if (!r) return { cancelled: true };
      const k = image.getSize().width / display.bounds.width;
      const crop = clampRect({ x: r.x * k, y: r.y * k, width: r.width * k, height: r.height * k }, image.getSize());
      return { file: await savePicture(image.crop(crop)) };
    } catch (err) {
      note(`shot: ${err?.stack || err}`);
      return { error: String(err?.message || err) };
    }
  });

  // ---- Recording: the island page records; it asks here which screen and where ----------------

  handle('shot:area', async (arg = {}) => {
    try {
      const display = under();
      const { s, px } = await source(display, false);
      let crop = { x: 0, y: 0, width: px.width, height: px.height };
      if (arg.mode === 'recArea') {
        const r = await pick(display, null, arg.lang);
        if (!r) return { cancelled: true };
        const k = display.scaleFactor;
        crop = clampRect({ x: r.x * k, y: r.y * k, width: r.width * k, height: r.height * k }, px);
      }
      // Encoders want even sizes.
      crop.width -= crop.width % 2;
      crop.height -= crop.height % 2;
      return { sourceId: s.id, crop, size: px };
    } catch (err) {
      note(`shot area: ${err?.stack || err}`);
      return { error: String(err?.message || err) };
    }
  });

  let rec = null; // { file, fd }
  handle('shot:rec', (op, arg) => {
    if (op === 'begin') {
      if (rec) try { fs.closeSync(rec.fd); } catch { /* gone */ }
      const ext = arg?.ext === 'mp4' ? 'mp4' : 'webm';
      const file = unique(videoDir(), `Deskmates ${stamp()}`, ext);
      rec = { file, fd: fs.openSync(file, 'w') };
      return { file };
    }
    if (!rec) return null;
    if (op === 'chunk') {
      const buf = Buffer.from(arg instanceof Uint8Array ? arg : new Uint8Array(arg || []));
      if (buf.length) fs.writeSync(rec.fd, buf);
      return true;
    }
    const r = rec;
    rec = null;
    try { fs.closeSync(r.fd); } catch { /* gone */ }
    const size = (() => { try { return fs.statSync(r.file).size; } catch { return 0; } })();
    if (op === 'abort' || !size) {
      fs.rm(r.file, () => {});
      return null;
    }
    done(r.file, true);
    return { file: r.file };
  });

  return {
    stop() {
      picker?.finish(null);
      if (rec) try { fs.closeSync(rec.fd); } catch { /* gone */ }
    },
  };
}

function clampRect(r, size) {
  const x = Math.max(0, Math.min(size.width - 1, Math.round(r.x)));
  const y = Math.max(0, Math.min(size.height - 1, Math.round(r.y)));
  return { x, y, width: Math.max(1, Math.min(size.width - x, Math.round(r.width))), height: Math.max(1, Math.min(size.height - y, Math.round(r.height))) };
}

module.exports = { setup };
