'use strict';
// Closing a window of ours: it shrinks into the island as it fades instead of vanishing (the Mac's
// Core/Tuck.swift; the room window does it in its own page, room/window.js tuck). The window's last
// picture goes on a see-through, click-through sheet over the screen it is on, where the window was,
// and shrinks into the middle of the island (carry.js home) in 0.34 s, gone by the time it gets there.
// The sheet is made while the window is open (ready()): a new window takes a moment to come up. No island
// on that screen: into the top of it, where the island would be. Reduced motion: the window just goes.
const os = require('node:os');
const { BrowserWindow, screen, nativeTheme, systemPreferences } = require('electron');

const MS = 340;
// The page: the window's picture in a box the size of the window (its title bar a plain strip of the
// title bar's colour: a picture of the page has none), then shrunk and faded on the Mac's curve.
const PAGE = `<!doctype html><meta charset="utf-8"><style>html,body{margin:0;background:transparent;overflow:hidden}
#b{position:absolute;overflow:hidden;transform-origin:50% 50%;opacity:0}#b img{position:absolute;display:block}</style>
<div id="b"><img alt=""></div><script>
const b = document.getElementById('b'), img = b.querySelector('img');
const px = (r) => ({ left: r.x + 'px', top: r.y + 'px', width: r.w + 'px', height: r.h + 'px' });
window.put = async (o) => {
  img.src = o.src;
  await img.decode();
  Object.assign(b.style, px(o.box), { background: o.bar, borderRadius: o.r + 'px', opacity: 1 });
  Object.assign(img.style, px(o.pic));
  await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
  return true;
};
window.go = async (o) => {
  b.animate([{ transform: 'none' }, { transform: 'translate(' + o.dx + 'px,' + o.dy + 'px) scale(' + o.k + ')' }],
    { duration: o.ms, easing: 'cubic-bezier(0.5, 0, 0.75, 0.25)', fill: 'forwards' });
  await b.animate([{ opacity: 1 }, { opacity: 1, offset: 0.45 }, { opacity: 0 }], { duration: o.ms, fill: 'forwards' }).finished;
  return true;
};
</script>`;

function setup({ windows, home }) {
  let sheet = null;
  let loaded = null;

  function ready() {
    if (sheet && !sheet.isDestroyed()) return sheet;
    sheet = new BrowserWindow({
      show: false, transparent: true, backgroundColor: '#00000000', frame: false, resizable: false, movable: false,
      minimizable: false, maximizable: false, fullscreenable: false, hasShadow: false, skipTaskbar: true,
      focusable: false, alwaysOnTop: true, title: 'Deskmates',
      webPreferences: { sandbox: true, contextIsolation: true, nodeIntegration: false, spellcheck: false, backgroundThrottling: false },
    });
    sheet.setIgnoreMouseEvents(true);
    sheet.webContents.on('will-navigate', (e) => e.preventDefault());
    sheet.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
    const w = sheet;
    loaded = w.loadURL(`data:text/html;charset=utf-8,${encodeURIComponent(PAGE)}`).then(() => true, () => false);
    w.on('closed', () => { if (sheet === w) { sheet = null; loaded = null; } });
    return sheet;
  }

  const still = () => {
    try { return !!systemPreferences.getAnimationSettings?.().prefersReducedMotion; } catch { return false; }
  };
  const within = (ms, p) => Promise.race([p, new Promise((r) => setTimeout(() => r(null), ms))]);
  const js = (w, fn, arg) => w.webContents.executeJavaScript(`${fn}(${JSON.stringify(arg)})`);

  // Shrinks `win` into the island and closes it (destroyed: no 'close' again). False: it just went.
  async function run(win) {
    let gone = false;
    const away = () => { if (!gone && !win.isDestroyed()) win.destroy(); gone = true; };
    try {
      if (win.isDestroyed() || !win.isVisible() || win.isMinimized() || still()) return false;
      const w = ready();
      const [pic, to, ok] = await within(1500, Promise.all([win.webContents.capturePage(), home(), loaded])) || [];
      if (!pic || pic.isEmpty() || !ok || win.isDestroyed() || w.isDestroyed()) return false;
      const bounds = win.getBounds();
      const content = win.getContentBounds();
      const d = screen.getDisplayMatching(bounds).bounds;
      // One row short of the screen: a see-through window exactly its size is taken for a full-screen one.
      const area = { x: d.x, y: d.y, width: d.width, height: d.height - 1 };
      const mid = (r) => ({ x: r.x + r.width / 2, y: r.y + r.height / 2 });
      const onIt = (p) => p.x >= area.x && p.x < area.x + area.width && p.y >= area.y && p.y < area.y + area.height;
      const end = to && onIt(mid(to)) ? to : { x: area.x + area.width / 2 - 85, y: area.y, width: 170, height: 36 };
      // The window as it was: its title bar (above the page) and the page; the frame's invisible sides left out.
      const bar = content.y - bounds.y;
      const top = bar >= 0 && bar <= 80 ? bounds.y : content.y;
      const box = { x: content.x - area.x, y: top - area.y, w: content.width, h: content.y + content.height - top };
      w.setBounds(area);
      w.showInactive();
      const put = await within(1000, js(w, 'put', {
        src: `data:image/jpeg;base64,${pic.toJPEG(92).toString('base64')}`,
        box, pic: { x: 0, y: content.y - top, w: content.width, h: content.height },
        bar: nativeTheme.shouldUseDarkColors ? '#202020' : '#f3f3f3',
        r: process.platform === 'win32' && Number(os.release().split('.')[2]) >= 22000 ? 8 : 0,
      }));
      if (!put) { w.hide(); return false; }
      away();
      // Under the island, as the Mac's goes (its sheet is a level below the island's).
      if (windows.isle && !windows.isle.isDestroyed() && windows.isle.isVisible()) windows.isle.moveTop();
      const c = mid(end);
      await within(MS + 600, js(w, 'go', {
        dx: c.x - area.x - (box.x + box.w / 2), dy: c.y - area.y - (box.y + box.h / 2),
        k: Math.min(1, Math.max(0.04, (end.width * 0.9) / box.w)), ms: MS,
      }));
      return true;
    } catch {
      return false;
    } finally {
      away();
      // Done with it: a see-through window the size of the screen is not kept about.
      if (sheet && !sheet.isDestroyed()) sheet.destroy();
    }
  }

  return { ready, run };
}

module.exports = { setup };
