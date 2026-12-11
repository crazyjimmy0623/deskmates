// All Deskmates windows: the taskbar strip, the room and the island. Settings and the guild book open
// in a drawer, or in the island's card.
const { app, BrowserWindow, ipcMain, nativeImage, screen } = require('electron');
const { Worker } = require('worker_threads');
const { buildIcon } = require('./icon');
const { Orb, warmDrag, ORB_WINDOW, ORB_BALL } = require('./orb');
const path = require('path');
const { fileURLToPath } = require('url');

const PRELOAD = path.join(__dirname, '..', 'preload.js');
const page = (...p) => path.join(__dirname, '..', 'renderer', ...p);
const STRIP_HEIGHT = 380;
// The island's window: the screen's whole width (the mates walk to its edges; the card is as wide
// as its widest page), tall enough for the tallest page, at the top of the screen.
const ISLE = { height: 480 };
const DEBUG = !!process.env.DESKMATES_DEBUG;
// Our own island's room window (a copy of the Mac's RoomWindow.swift). The page draws the window
// (glass, traffic lights, edges); a "frame" below is the Mac window's frame, in screen points. The
// BrowserWindow is not that frame: it is a see-through sheet over the whole screen the frame is on
// (roomArena), clicks falling through it everywhere but on the frame, and the page draws the frame
// where we say (setRoomFrame). So opening, wrapping round the room, the build bar and dragging an
// edge all happen inside one page, in one frame of drawing: a BrowserWindow moved or resized shows
// what it held a frame or two late, and the room jumped and shook at every step.
const ROOM_SHADOW = 28;
const ROOM_MIN = { width: 280, height: 220 };
// No bigger than this (zoomed or dragged out), so the room doesn't grow without end on a big screen.
// (Tall enough for the room three screen pixels a tile pixel on a 1440-high screen at 150%.)
const ROOM_MAX = { width: 1920, height: 1200 };
// The biggest room in this work area, about its middle.
const roomMaxIn = (a) => {
  const width = Math.min(a.width, ROOM_MAX.width);
  const height = Math.min(a.height, ROOM_MAX.height);
  return { x: Math.round(a.x + (a.width - width) / 2), y: Math.round(a.y + (a.height - height) / 2), width, height };
};
const ROOM_FRAME_FILE = 'room-window.json';
// The Mac's open animation curve, CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1).
function bezier(x1, y1, x2, y2) {
  const at = (a, b, t) => 3 * a * t * (1 - t) ** 2 + 3 * b * t * t * (1 - t) + t ** 3;
  return (x) => {
    let lo = 0;
    let hi = 1;
    for (let i = 0; i < 24; i++) { const m = (lo + hi) / 2; if (at(x1, x2, m) < x) lo = m; else hi = m; }
    return at(y1, y2, (lo + hi) / 2);
  };
}
const GROW = bezier(0.2, 0.9, 0.3, 1);
const inRect = (p, r) => p.x >= r.x && p.y >= r.y && p.x < r.x + r.width && p.y < r.y + r.height;

// Always: never let a dropped file or link replace a page (that looks like the app vanishing),
// note crashes in deskmates.log, and bring a crashed page straight back.
function wireSafety(w, name) {
  const ours = (url) => {
    // Only our own pages: a dropped .html file would otherwise load with the full desk bridge.
    if (!url.startsWith('file:')) return false;
    try {
      const rel = path.relative(page(), fileURLToPath(url));
      return !rel.startsWith('..') && !path.isAbsolute(rel) && rel.endsWith('.html');
    } catch {
      return false;
    }
  };
  w.webContents.on('will-navigate', (e, url) => { if (!ours(url)) e.preventDefault(); });
  w.webContents.on('will-frame-navigate', (e) => { if (!ours(e.url)) e.preventDefault(); });
  w.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  w.webContents.on('render-process-gone', (_e, d) => {
    note(`${name} page gone: ${d.reason} (${d.exitCode})`);
    if (d.reason !== 'clean-exit' && !w.isDestroyed()) setTimeout(() => { if (!w.isDestroyed()) w.reload(); }, 500);
  });
  w.on('unresponsive', () => note(`${name} page not responding`));
}
function note(text) {
  try {
    const file = path.join(app.getPath('userData'), 'deskmates.log');
    require('fs').appendFileSync(file, `${new Date().toISOString()} ${text}\n`);
  } catch { /* nowhere to write */ }
}

function wireDebug(w, name) {
  if (!DEBUG) return;
  w.webContents.on('console-message', (e) => console.log(`[${name}] ${e.level}: ${e.message} (${e.sourceId?.split('/').pop()}:${e.lineNumber})`));
  w.webContents.on('render-process-gone', (_e, d) => console.log(`[${name}] renderer gone: ${d.reason}`));
  w.webContents.on('did-fail-load', (_e, code, desc) => console.log(`[${name}] load failed: ${code} ${desc}`));
  w.on('show', () => console.log(`[${name}] shown at ${JSON.stringify(w.getBounds())}`));
}
const TOP_LEVEL = 'screen-saver';
// Where the carried drop goes back into the bar (Windows.dockHint): the bar's outline at the top,
// dashed and faint as the drop nears, lit in the accent once letting go there docks it. Shaped like
// the bar it goes back into: a capsule 3.5 down, or with 瀏海 (islandStyle 'notch') flush with the top
// edge, only its lower corners rounded (its top edge is off the screen).
const DOCK_SLOT = `<!doctype html><style>html,body{margin:0;background:transparent;overflow:hidden}
.slot{position:absolute;left:50%;top:3.5px;width:338px;height:36px;margin-left:-169px;border-radius:18px;box-sizing:border-box;
border:1.5px dashed rgba(255,255,255,.6);background:rgba(0,0,0,.3);opacity:0;transform:scale(.9);
transition:opacity .16s,transform .28s cubic-bezier(.3,1.5,.5,1),background .16s,border-color .16s,box-shadow .16s}
.slot.notch{top:-2px;height:41.5px;border-radius:0 0 14px 14px;transform-origin:50% 0}
.slot.on{border-style:solid;border-color:rgba(251,185,84,.95);background:rgba(0,0,0,.6);box-shadow:0 0 18px rgba(251,185,84,.5)}
</style><div class="slot"></div><script>const s=document.querySelector('.slot');
function set(p,on,notch){s.classList.toggle('notch',!!notch);s.style.opacity=on?1:(p*.85).toFixed(3);s.style.transform=on?'scale(1.04)':'scale('+(.9+.08*p).toFixed(3)+')';s.classList.toggle('on',on)}</script>`;

class Windows {
  constructor(store) {
    this.store = store;
    this.strip = null;
    this.room = null;
    this.isle = null;
    this.fullscreen = false;
    // Our own island's room window: open, growing (or zooming), zoomed to the desktop, minimized, closing.
    this.rw = { open: false, growing: false, zoomed: false, minimized: false, closing: false, unzoomed: null, inside: false };
    ipcMain.on('isle:room', (e, from) => {
      if (!this.ownIsland) return;
      const ok = from && ['x', 'y', 'width', 'height'].every((k) => Number.isFinite(from[k])) && from.width > 4 && from.height > 4;
      this.rw.from = ok ? { x: from.x, y: from.y, width: from.width, height: from.height, at: Date.now() } : null;
      this.toggleIslandRoom();
    });
    ipcMain.on('orb:gesture', (e, action, at) => {
      if (!this.orb || e.sender !== this.orb.window.webContents) return;
      if (action === 'activate') this.toggleOrbCard();
      else if (action === 'hover') {
        clearInterval(this.leaveWatch);
        if (!this.isleHidden && !this.orb.moving && !this.grabOnLoad && this.store.settings.island?.orbTrigger !== 'click') {
          this.isle?.webContents.send('isle', { orbHover: 'enter' });
          this.captureGlass(); // ready by the time the card has grown (isle.js wantGlass)
        }
      } else if (action === 'leave') this.orbLeave();
      // The drop pulled off the bar is on the screen: the island stops drawing its stand-in (isle.js peel).
      else if (action === 'shown') this.isle?.webContents.send('isle', { peelHandoff: true });
      else if (action === 'move' && (this.orb.unstick(), !this.orb.moving)) {
        if (this.isleHidden || !this.orb.window.isVisible()) {
          note(`orb: pull refused (${this.isleHidden ? 'island hidden' : 'ball hidden'})`);
          e.sender.send('isle', { moveEnded: true });
          return;
        }
        clearInterval(this.leaveWatch);
        this.isle?.webContents.send('isle', { dismiss: 'drag' });
        this.orb.move(at);
        // Refused (still docking): the page is told, or it would go on thinking it is carried and take
        // no press and no pointing after.
        if (!this.orb.moving) e.sender.send('isle', { moveEnded: true });
      } else if (action === 'step') {
        // The page thinks it is carried and main doesn't (the end went missing): it is told.
        if (this.orb.moving) this.orb.step();
        else e.sender.send('isle', { moveEnded: true });
      }
      else if (action === 'drop') {
        this.orb.step(); // where the pointer was let go
        if (this.orb.endMove()) this.placeIsle();
      }
    });
    // One island: at the top of the screen it is the bar; pulled down off it, it becomes the drop (the
    // orb window) under the pointer and goes where it is let go; let go near the top's middle, it is
    // the bar again (dockIfAtTop).
    ipcMain.on('isle:undock', (e, at) => {
      if (e.sender !== this.isle?.webContents || process.platform !== 'win32' || !this.ownIsland || this.orb) return;
      // at: where the torn-off drop is (isle.js peel), a little behind the pointer; it springs on from there.
      const cur = screen.getCursorScreenPoint();
      const p = at && Number.isFinite(at.x) && Number.isFinite(at.y) && Math.hypot(at.x - cur.x, at.y - cur.y) < 200 ? { x: Math.round(at.x), y: Math.round(at.y) } : cur;
      const d = screen.getDisplayNearestPoint(p), a = d.workArea, n = ORB_BALL.size;
      this.grabOnLoad = Date.now();
      this.store.updateSettings({ island: { ...this.store.settings.island, launcher: 'orb', orbPosition: {
        display: d.id,
        x: Math.max(0, Math.min(1, (p.x - n / 2 - a.x) / Math.max(1, a.width - n))),
        y: Math.max(0, Math.min(1, (p.y - n / 2 - a.y) / Math.max(1, a.height - n))),
      } } }, { quiet: true });
      this.launcherSwitched();
    });
    ipcMain.on('isle:docked', e => {
      if (e.sender !== this.isle?.webContents) return;
      const w = this.dockingOrb;
      this.dockingOrb = null;
      // Not before it has got there (the bar is asked for while it is still on its way).
      const kill = () => { if (w && !w.isDestroyed()) w.destroy(); };
      const wait = (this.dockGlideEnd || 0) - Date.now();
      if (wait > 0) setTimeout(kill, wait); else kill();
    });
    ipcMain.on('isle:undock-drop', e => {
      if (e.sender !== this.isle?.webContents) return;
      this.grabOnLoad = 0;
      if (!this.orb?.moving) return;
      this.orb.step();
      if (this.orb.endMove()) this.placeIsle();
    });
    ipcMain.on('orb:alert', e => {
      if (this.orb && e.sender === this.isle?.webContents) this.orb.window.webContents.send('isle', { alert: true });
    });
    ipcMain.on('orb:badge', (e, badge) => {
      if (!this.orb || e.sender !== this.isle?.webContents) return;
      this.orb.window.webContents.send('isle', { badge });
      if (badge && 'open' in badge) {
        if (badge.open) this.orb.coveredAt = Date.now();
        this.orbCovered(!!badge.open);
      }
    });
    ipcMain.on('orb:shape', (e, info) => {
      if (!this.orb || e.sender !== this.orb.window.webContents) return;
      this.orb.shape(info);
      if (info?.bar > 0 && info.bar !== this.orbBar) { this.orbBar = info.bar; this.placeIsle(); }
    });
    ipcMain.on('orb:glass', e => {
      if ((this.orb || process.platform === 'win32') && e.sender === this.isle?.webContents) this.captureGlass();
    });
    ipcMain.on('orb:height', (e, height, span) => {
      if (!this.orb || e.sender !== this.isle?.webContents || !Number.isFinite(height)) return;
      this.cardSpan = span && Number.isFinite(span.left) && Number.isFinite(span.width) && span.width > 0 ? { left: span.left, width: span.width } : null;
      this.orbCardHeight = Math.ceil(Math.max(120, Math.min(ISLE.height, height)));
      this.placeIsle();
    });
    app.on('before-quit', () => {
      this.quitting = true;
      this.saveRoomFrame();
    });
    // Windows sometimes pushes topmost windows down (e.g. after clicking the taskbar); keep reclaiming the top.
    setInterval(() => this.reassertTop(), 3000);
  }

  // To every frame, so the guild and settings pages inside a drawer hear it too.
  broadcast(channel, data) {
    for (const w of this.overlays) {
      for (const f of w.webContents.mainFrame.framesInSubtree) {
        // A drawer pane not opened yet is about:blank, with no bridge to hear it.
        if (!f.url.startsWith('file:')) continue;
        try { f.send(channel, data); } catch { /* frame going away */ }
      }
    }
    // The ball's music capsule.
    if (channel === 'media' && this.orb && !this.orb.window.isDestroyed()) this.orb.window.webContents.send('media', data);
  }

  // ---- Mode & visibility ----------------------------------------------------

  get island() {
    return this.store.settings.mode === 'island';
  }

  // Island mode with no notch app to draw it (Windows): the island is a window of ours, and the room
  // comes out by its 房間 button. DESKMATES_ISLE=1 turns it on elsewhere, for working on it.
  get ownIsland() {
    return this.island && (process.platform === 'win32' || !!process.env.DESKMATES_ISLE);
  }

  // Bar <-> drop: only what that changes, at once (applyMode's part for the drop). Every window is
  // told the new settings once the drop is left alone: telling them all (each redoing its looks,
  // the room its characters) in the middle of the pull held the island and the drop up for a few
  // frames, the more so after the app had sat untouched.
  launcherSwitched() {
    const hadOrb = !!this.orb;
    this.applyOrb();
    if (this.isle && hadOrb !== !!this.orb) {
      this.placeIsle();
      this.followIsle();
    } else if (this.orb) this.placeIsle();
    clearTimeout(this.tellLater);
    const tell = () => {
      if (this.orb?.moving || this.orb?.docking || this.dockingOrb) { this.tellLater = setTimeout(tell, 500); return; }
      this.store.settingsChanged();
    };
    this.tellLater = setTimeout(tell, 1200);
  }

  get orbEnabled() {
    return process.platform === 'win32' && this.ownIsland && this.store.settings.island?.launcher !== 'edge';
  }

  // The ball said the pointer left. Windows says so too when another of our windows comes over it
  // for a moment (reassertTop): then the card would close under a pointer that never moved. So it is
  // passed on once the pointer really is off the ball.
  orbLeave() {
    clearInterval(this.leaveWatch);
    const off = () => {
      if (!this.orb || this.orb.window.isDestroyed()) return true;
      const p = screen.getCursorScreenPoint(), b = this.orb.ball();
      return Math.hypot(p.x - (b.x + b.width / 2), p.y - (b.y + b.height / 2)) > b.width / 2;
    };
    const leave = () => this.isle?.webContents.send('isle', { orbHover: 'leave' });
    if (off()) return leave();
    this.leaveWatch = setInterval(() => { if (off()) { clearInterval(this.leaveWatch); leave(); } }, 50);
  }

  // The card is open over the bar it grew out of. The ball stays the ball under the pointer that
  // opened it (a click there pins the card, a pull carries it off); once the pointer has moved off, or
  // was never on it, that spot belongs to the card underneath.
  orbCovered(on) {
    const orb = this.orb;
    if (!orb || orb.window.isDestroyed() || orb.covered === on) return;
    orb.covered = on;
    clearInterval(this.coverWatch);
    clearInterval(this.coverBeat);
    if (!on) { orb.window.setIgnoreMouseEvents(false); return; }
    // The island says so again every second while its card is out (isle.js orbBadge). Not heard for a
    // while, its page is stuck or gone, and the ball would stay out of reach for good (no pointing, no
    // click, no pull): it is given back.
    orb.coveredAt = Date.now();
    this.coverBeat = setInterval(() => {
      if (this.orb !== orb || orb.window.isDestroyed() || !orb.covered) return clearInterval(this.coverBeat);
      if (Date.now() - orb.coveredAt < 4000) return;
      note('orb: the card stopped saying it is out; the ball is given back');
      this.orbCovered(false);
    }, 1000);
    const pass = () => {
      if (this.orb !== orb || orb.window.isDestroyed() || !orb.covered) return true;
      if (orb.moving) return false;
      const p = screen.getCursorScreenPoint(), b = orb.ball();
      if (Math.hypot(p.x - (b.x + b.width / 2), p.y - (b.y + b.height / 2)) <= b.width / 2) return false;
      orb.window.setIgnoreMouseEvents(true);
      return true;
    };
    if (!pass()) this.coverWatch = setInterval(() => { if (pass()) clearInterval(this.coverWatch); }, 50);
  }

  toggleOrbCard() {
    if (!this.isle || this.isleHidden) return;
    this.isle.show();
    this.isle.focus();
    this.isle.webContents.send('isle', { orbToggle: true });
  }

  applyOrb() {
    if (!this.orbEnabled) {
      const old = this.orb;
      this.orb = null;
      // Docked: the drop, now in the bar's shape, stays a moment while the bar comes in over it.
      if (old && !old.window.isDestroyed()) {
        // Gone once the bar is drawn over it (isle.js says so: 'isle:docked'), or soon anyway.
        if (old.docking) {
          this.dockingOrb = old.window;
          setTimeout(() => { if (!old.window.isDestroyed()) old.window.destroy(); }, 450);
        } else old.window.destroy();
      }
      this.warmOrb();
      return;
    }
    if (!this.orb) {
      // The one loaded ahead (warmOrb), or a new one.
      const spare = this.spareOrb && !this.spareOrb.isDestroyed() ? this.spareOrb : null;
      this.spareOrb = null;
      clearTimeout(this.spareTimer);
      const w = spare || this.newOrbWindow();
      w.webContents.setBackgroundThrottling(false);
      this.orb = new Orb(w, this.store);
      this.orb.log = (text) => note(`orb: ${text}`);
      this.orb.onDrop = (sure) => this.dockIfAtTop(sure);
      this.orb.dockTest = (x, y) => this.dockZone(x, y);
      this.orb.onDrag = (x, y, start) => this.dockPull(x, y, start);
      w.setAlwaysOnTop(true, TOP_LEVEL);
      const ready = () => {
        this.labelOrb();
        if (this.orb?.window === w) { this.orb.side = ''; this.orb.tellSide(); }
        const grab = this.orb?.window === w && this.grabOnLoad && Date.now() - this.grabOnLoad < 3000;
        // The spare is loaded as a drop (warmOrb): not pulled off the bar, it spreads into the bar.
        if (!grab) w.webContents.send('isle', { rest: true });
        // Pulled off the bar: shown where the pointer is by now (it moved on while this came up), not
        // where it tore, so it never shows behind and then jumps to it.
        if (grab) { const c = screen.getCursorScreenPoint(); this.orb.place(c.x - ORB_BALL.size / 2, c.y - ORB_BALL.size / 2); }
        w.setIgnoreMouseEvents(false);
        if (!this.isleHidden) w.showInactive();
        // Pulled off the bar: carried on from here, by its middle, until the button is let go.
        if (grab && w.isVisible()) {
          this.grabOnLoad = 0;
          clearInterval(this.leaveWatch);
          this.isle?.webContents.send('isle', { dismiss: 'drag' });
          this.orb.move({ x: ORB_BALL.x + ORB_BALL.size / 2, y: ORB_BALL.y + ORB_BALL.size / 2 }, true);
          if (this.orb.moving) w.webContents.send('isle', { grabbed: true, pointer: screen.getCursorScreenPoint() });
        }
      };
      w.webContents.on('did-finish-load', ready);
      w.on('closed', () => { if (this.orb?.window === w) this.orb = null; });
      if (spare && !w.webContents.isLoading()) ready();
    } else this.labelOrb();
    this.orb.restore();
  }

  newOrbWindow(spare = false) {
    const w = this.overlayWindow({ ...ORB_WINDOW, movable: true, skipTaskbar: true, focusable: false, minimizable: false });
    wireSafety(w, 'orb');
    // Shown from the start, empty and far off the screen: Windows fades a window in when it is first
    // shown, and that is over before there is anything in it to see (pulled off the bar, the drop
    // must be there whole at once).
    if (process.platform === 'win32' && !this.isleHidden) { w.setIgnoreMouseEvents(true); w.setBounds({ x: -30000, y: -30000, width: ORB_WINDOW.width, height: ORB_WINDOW.height }); w.showInactive(); }
    w.loadFile(page('isle', 'orb.html'), spare ? { query: { spare: '1' } } : undefined);
    return w;
  }

  // At the top as the bar, the drop's window is loaded ahead and kept hidden: pulled off the bar, it
  // is there under the pointer at once, not half a second later while a new one loads.
  warmOrb() {
    if (process.platform !== 'win32' || !this.ownIsland || this.orbEnabled) {
      if (!this.ownIsland && this.spareOrb && !this.spareOrb.isDestroyed()) this.spareOrb.destroy();
      return;
    }
    if (this.spareOrb && !this.spareOrb.isDestroyed()) return;
    clearTimeout(this.spareTimer);
    this.spareTimer = setTimeout(() => {
      if (this.orbEnabled || !this.ownIsland || (this.spareOrb && !this.spareOrb.isDestroyed())) return;
      const w = this.newOrbWindow(true);
      this.spareOrb = w;
      // Shown already, far off the screen and letting every click through: pulled off the bar it only
      // has to be moved. Showing a window then (Windows fades a new one in) left a gap. (Not
      // setOpacity: on a see-through window that turns its clear parts solid.)
      w.setIgnoreMouseEvents(true);
      w.webContents.once('did-finish-load', () => {
        if (this.spareOrb !== w || w.isDestroyed()) return;
        w.setBounds({ x: -30000, y: -30000, ...ORB_WINDOW });
        w.showInactive();
        // The rest of what a pull needs, also ahead of it: made in the middle of the first pull, the
        // slot's window held the main process (and so the drop, which main moves) for a few frames.
        this.hintWindow();
        warmDrag();
      });
      w.on('closed', () => { if (this.spareOrb === w) this.spareOrb = null; });
    }, 250);
  }

  // The orb card's glass: a small snapshot of the screen behind the island window, taken with our own
  // windows left out of it (content protection, only while it is taken), for the page to blur. Windows'
  // own backdrop blur fills a window's whole rectangle and can't be rounded off to the card.
  async captureGlass() {
    const isle = this.isle;
    if (this.glassBusy || !isle || isle.isDestroyed()) return;
    this.glassBusy = true;
    const shields = [isle, this.orb?.window].filter(w => w && !w.isDestroyed());
    try {
      const bounds = isle.getBounds();
      const d = screen.getDisplayMatching(bounds).bounds;
      // 40 past the window each way (inside the screen), so the blur's soft edge stays off the card;
      // and 260 below the window, since a taller page (mates, settings) grows the window after this.
      // Only under the card (the island says where it spans), not the window's whole width.
      const span = this.cardSpan;
      const left = span ? bounds.x + span.left : bounds.x, wide = span ? span.width : bounds.width;
      const x = Math.max(d.x, left - 40), y = Math.max(d.y, bounds.y - 40);
      const right = Math.min(d.x + d.width, left + wide + 40), bottom = Math.min(d.y + d.height, bounds.y + bounds.height + 260);
      const rect = { x, y, width: right - x, height: bottom - y };
      const phys = screen.dipToScreenRect(null, rect);
      const outW = Math.max(1, Math.round(rect.width / 3)), outH = Math.max(1, Math.round(rect.height / 3));
      for (const w of shields) w.setContentProtection(true);
      let shot;
      try {
        await new Promise(r => setTimeout(r, 40)); // the next composed frame leaves our windows out
        shot = await this.glassGrab({ x: phys.x, y: phys.y, width: phys.width, height: phys.height, outW, outH });
      } finally {
        for (const w of shields) if (!w.isDestroyed()) w.setContentProtection(false);
      }
      if (isle.isDestroyed()) return;
      const image = nativeImage.createFromBitmap(Buffer.from(shot.bits.buffer, shot.bits.byteOffset, shot.bits.byteLength), { width: shot.width, height: shot.height });
      isle.webContents.send('isle', { glass: { image: image.toJPEG(88), ...rect } });
    } catch (err) {
      if (DEBUG) console.log('[deskmates] glass', err);
    } finally {
      this.glassBusy = false;
    }
  }

  // The screen grab runs on a worker thread (glass-worker.js): on this one it held everything up.
  glassGrab(job) {
    if (!this.glassWorker) {
      const w = new Worker(path.join(__dirname, 'glass-worker.js'));
      this.glassWorker = w;
      this.glassJobs = new Map();
      w.on('message', (m) => {
        const job = this.glassJobs.get(m.id);
        this.glassJobs.delete(m.id);
        if (job) m.error ? job.reject(new Error(m.error)) : job.resolve(m);
      });
      const fail = (err) => {
        if (this.glassWorker === w) this.glassWorker = null;
        for (const j of this.glassJobs.values()) j.reject(err instanceof Error ? err : new Error('glass worker stopped'));
        this.glassJobs.clear();
      };
      w.on('error', fail);
      w.on('exit', fail);
      w.unref();
    }
    const id = (this.glassId = (this.glassId || 0) + 1);
    return new Promise((resolve, reject) => {
      this.glassJobs.set(id, { resolve, reject });
      this.glassWorker.postMessage({ id, ...job });
      setTimeout(() => {
        if (!this.glassJobs.delete(id)) return;
        reject(new Error('glass timed out'));
        // Stuck in the grab: a fresh thread next time.
        const stuck = this.glassWorker;
        this.glassWorker = null;
        stuck?.terminate().catch(() => {});
      }, 1500);
    });
  }

  // Let go near the middle of the top of the island's screen: back to the bar.
  // While the drop is carried: where it would go back into the bar is shown at the top (a slot,
  // faint as it nears, lit once letting go there docks it), and in that range the drop is drawn to
  // it. Pulled off the bar it starts inside that range: nothing pulls until it has been out of it.
  // x, y: where the ball would go (Orb.step); null when the carry ends. Returns where it goes.
  dockPull(x, y, start) {
    if (start) { this.dockArmed = false; clearTimeout(this.slotOff); }
    if (x == null) { this.dockHint(0, false); return null; }
    const n = ORB_BALL.size, cx = x + n / 2, cy = y + n / 2;
    const d = screen.getDisplayNearestPoint({ x: Math.round(cx), y: Math.round(cy) });
    if (this.store.settings.island?.islandScreen !== 'mouse' && d.id !== screen.getPrimaryDisplay().id) { this.dockHint(0, false); return { x, y }; }
    const a = d.workArea, top = d.bounds;
    const to = { x: Math.round(top.x + top.width / 2 - n / 2), y: Math.round(top.y + this.barMid() - n / 2) };
    const dx = Math.abs(cx - (a.x + a.width / 2)), dy = cy - a.y;
    const inside = dy <= 70 && dx <= 260;
    if (!inside) this.dockArmed = true;
    const near = Math.max(0, Math.min(1, 1 - (dy - 70) / 330)) * Math.max(0, Math.min(1, 1 - (dx - 260) / 420));
    const active = inside && this.dockArmed;
    this.dockHint(near, active, d);
    if (!this.dockArmed) return { x, y };
    const m = active ? 0.62 : 0.1 * near * near;
    return { x: Math.round(x + (to.x - x) * m), y: Math.round(y + (to.y - y) * m) };
  }

  // The slot's window (dockHint). It stays shown, empty and see-through, click-through: hidden for a
  // while, Chromium let its drawing surface go, and showing it again as a drop was pulled held up the
  // island's and the drop's frames too (they share the GPU process).
  hintWindow() {
    if (this.hintWin && !this.hintWin.isDestroyed()) return;
    const top = screen.getPrimaryDisplay().bounds;
    const hw = new BrowserWindow({ x: Math.round(top.x + top.width / 2 - 210), y: top.y, width: 420, height: 70, show: false,
      transparent: true, backgroundColor: '#00000000', frame: false,
      resizable: false, movable: false, focusable: false, skipTaskbar: true, hasShadow: false, alwaysOnTop: true,
      webPreferences: { sandbox: true, contextIsolation: true } });
    hw.setIgnoreMouseEvents(true);
    hw.setAlwaysOnTop(true, TOP_LEVEL);
    hw.webContents.once('did-finish-load', () => { if (!hw.isDestroyed()) hw.showInactive(); });
    hw.loadURL(`data:text/html;charset=utf-8,${encodeURIComponent(DOCK_SLOT)}`);
    this.hintWin = hw;
    this.hintKey = '';
  }

  // How far down the middle of the bar is (isle.css .shell): 3.5 + 36 / 2, or 39.5 / 2 flush with the top (瀏海).
  notchBar() { return this.store.settings.island?.islandStyle === 'notch'; }
  barMid() { return this.notchBar() ? 19.75 : 21.5; }

  // The slot at the top: a small see-through window of its own, under the drop, never in the way.
  dockHint(p, active, d) {
    const w = this.hintWin;
    if (p < 0.02 && !active) {
      if (w && !w.isDestroyed() && this.hintKey) {
        this.hintKey = '';
        w.webContents.executeJavaScript(`set(0, false, ${this.notchBar()})`).catch(() => {}); // faded out, its shape kept; the window stays (hintWindow)
      }
      return;
    }
    if (!w || w.isDestroyed()) {
      this.hintWindow(); // normally there already (warmOrb)
      return; // shown from the next step, once it has loaded
    }
    if (w.webContents.isLoading()) return;
    const top = d.bounds, b = { x: Math.round(top.x + top.width / 2 - 210), y: top.y, width: 420, height: 70 };
    const was = w.getBounds();
    if (was.x !== b.x || was.y !== b.y) w.setBounds(b);
    if (!w.isVisible()) w.showInactive();
    const notch = this.notchBar();
    const key = `${p.toFixed(2)}|${active}|${notch}`;
    if (key === this.hintKey) return;
    if (!this.hintKey) this.orb?.window.moveTop(); // the slot appearing: the drop stays above it
    this.hintKey = key;
    w.webContents.executeJavaScript(`set(${p.toFixed(3)}, ${active}, ${notch})`).catch(() => {});
  }

  // The ball (its top left at x, y) is where letting go puts it back as the bar.
  dockZone(x, y) {
    const n = ORB_BALL.size;
    const d = screen.getDisplayMatching({ x: Math.round(x), y: Math.round(y), width: n, height: n }), a = d.workArea;
    if (this.store.settings.island?.islandScreen !== 'mouse' && d.id !== screen.getPrimaryDisplay().id) return false;
    return y + n / 2 - a.y <= 70 && Math.abs(x + n / 2 - (a.x + a.width / 2)) <= 260;
  }

  // sure: let go there already (orb.js endMove asked dockZone, also for where a throw was headed).
  dockIfAtTop(sure = false) {
    if (!this.orb || this.orb.moving || this.orb.window.isDestroyed()) return false;
    const b = this.orb.ball(), n = ORB_BALL.size;
    const d = screen.getDisplayMatching(b);
    if (!sure && !this.dockZone(b.x, b.y)) return false;
    // Not gone at once and back as the bar a moment later: the drop glides up to where the bar sits,
    // spreads into its shape (orb.js dock) and the bar takes over from it there.
    const orb = this.orb, w = orb.window, top = d.bounds;
    const from = { x: b.x, y: b.y };
    // isle.js BAR: 2 x 169 wide, 36 high, 3.5 from the top; the orb window holds up to 308 of it.
    const to = { x: Math.round(top.x + top.width / 2 - n / 2), y: Math.round(top.y + this.barMid() - n / 2) };
    const dock = () => {
      this.store.updateSettings({ island: { ...this.store.settings.island, launcher: 'edge' } }, { quiet: true });
      this.launcherSwitched();
    };
    // It only widens a little: the bar spreads out of it as it lands (isle.js, 'docked-now').
    w.webContents.send('isle', { dock: { w: 58, h: 34 } });
    // The slot it goes into lights up (thrown from further off, it was faint or not there) and fades
    // once the bar has taken over.
    this.dockHint(1, true, d);
    clearTimeout(this.slotOff);
    this.slotOff = setTimeout(() => this.dockHint(0, false), 420);
    orb.docking = Date.now();
    // Short, and shorter from close by. The bar is asked for part way up: it takes a moment to come,
    // and is there as the drop arrives, not a beat after it (the drop would sit and wait).
    const far = Math.hypot(to.x - from.x, to.y - from.y);
    const t0 = Date.now(), T = Math.max(50, Math.min(100, far * 0.9));
    this.dockGlideEnd = t0 + T;
    let asked = false;
    clearInterval(this.dockTimer);
    this.dockTimer = setInterval(() => {
      if (w.isDestroyed()) return clearInterval(this.dockTimer);
      // Quicker and quicker: drawn up into the top.
      const t = Math.min(1, (Date.now() - t0) / T), e = t * t;
      orb.place(Math.round(from.x + (to.x - from.x) * e), Math.round(from.y + (to.y - from.y) * e));
      if (!asked && t >= 0.35) { asked = true; dock(); }
      if (t >= 1) clearInterval(this.dockTimer);
    }, 8);
    return true;
  }

  labelOrb() {
    const lang = this.store.settings.language;
    const zh = lang === 'zh' || ((!lang || lang === 'system') && app.getPreferredSystemLanguages().some(l => /^zh/i.test(l)));
    const hover = this.store.settings.island?.orbTrigger !== 'click';
    const action = hover ? (zh ? '滑入即展開，點一下固定' : 'Hover to open, click to pin') : (zh ? '點一下開關' : 'Click to toggle');
    this.orb?.window.webContents.send('isle', { orbHover: hover, orbHint: action + (zh ? '。按住拖曳可移動' : '. Drag to move.') });
  }

  applyMode() {
    if (!this.island) this.islandOpen = false;
    const hadOrb = !!this.orb;
    this.applyOrb();
    if (this.ownIsland) this.openIsle();
    else this.close('isle');
    if (this.store.settings.mode === 'room' || this.island) {
      this.close('strip');
      this.openRoom();
      if (!this.ownIsland && this.rw.open) this.leaveRoomWindow();
      // Not our own island's window any more: its bounds are placeRoom's again.
      if (!this.ownIsland) { this.rw.frame = null; this.rw.arena = null; }
      this.tellRoom({ own: this.ownIsland, margin: ROOM_SHADOW });
      this.placeRoom(); // room <-> island moves it between the corner and the notch
    } else {
      this.close('room');
      this.openStrip();
    }
    // One taskbar button: the island's, while it is there.
    if (this.room && !this.room.isDestroyed()) this.room.setSkipTaskbar(this.ownIsland);
    // Nothing of it is moved by Windows: the strip and the old room move themselves, and our own
    // island's room window is drawn on a sheet that stays where it is (roomArena).
    if (this.room && !this.room.isDestroyed()) this.room.setMovable(false);
    this.applyTop();
    if (this.isle && hadOrb !== !!this.orb) {
      this.placeIsle();
      this.followIsle();
    } else if (this.orb) this.placeIsle();
  }

  close(name) {
    const w = this[name];
    this[name] = null;
    if (w && !w.isDestroyed()) w.destroy();
  }

  // The strip or room is the app's taskbar window: clicking the taskbar button brings it up,
  // closing it from the taskbar quits.
  overlayWindow(opts) {
    const w = new BrowserWindow({
      show: false, transparent: true, backgroundColor: '#00000000', frame: false, resizable: false, movable: false,
      minimizable: true, maximizable: false, fullscreenable: false, hasShadow: false, alwaysOnTop: this.store.settings.alwaysOnTop,
      // Windows: no taskbar button; it lives in the notification area instead (index.js, the tray icon).
      skipTaskbar: process.platform === 'win32',
      title: 'Deskmates', icon: buildIcon(32), webPreferences: { preload: PRELOAD, nodeIntegrationInSubFrames: true }, ...opts,
    });
    // Our own island's room window only closes back into the island (Alt+F4 too), like the Mac's.
    w.on('close', (e) => {
      if (this.room === w && this.ownIsland && !this.quitting) {
        e.preventDefault();
        this.toggleIslandRoom(false);
        return;
      }
      if (this.strip === w || this.room === w || this.isle === w) app.quit();
    });
    this.applySpaces(w);
    return w;
  }

  bringUp() {
    if (this.island && !this.ownIsland) this.islandOpen = true;
    this.refreshVisibility();
    const w = this.front;
    if (!w) return;
    if (w.isMinimized()) w.restore();
    w.show();
    w.moveTop();
  }

  get overlays() {
    return [this.strip, this.room, this.isle].filter((w) => w && !w.isDestroyed());
  }

  // The window that stands for the app: the island when we draw it, else the strip or the room.
  get front() {
    return this.ownIsland && this.isle && !this.isle.isDestroyed() ? this.isle : this.overlays[0];
  }

  shouldShow() {
    // Island mode: the room only comes out when the island (or the Dock icon) calls it.
    if (this.island && !this.islandOpen) return false;
    if (this.ownIsland && (!this.rw.open || this.rw.minimized)) return false;
    return !(this.fullscreen && this.store.settings.hideInFullscreen);
  }

  // Island mode: bring the room out under the notch, or put it away. Never takes focus (the island
  // calls this while you work elsewhere) and still hides in full screen. `seq`: the island numbers its
  // requests, so one that arrives late can't undo a newer one.
  toggleIslandRoom(open, seq) {
    if (!this.island || !this.freshSeq(seq)) return;
    if (this.store.settings.island?.mates === false) open = false; // mates off (只用工具列): no room to come out
    if (this.ownIsland) return this.toggleRoomWindow(open);
    if (open === undefined) open = !this.islandOpen;
    this.islandOpen = open;
    if (!open) this.setIslandArea(null);   // next time: wherever the island says
    if (open) this.placeRoom();
    this.refreshVisibility();
    this.broadcast('isle', { roomOpen: !!this.islandOpen });
  }

  freshSeq(seq) {
    if (!Number.isFinite(seq)) return true;
    if (seq < (this.islandSeq || 0)) return false;
    this.islandSeq = seq;
    return true;
  }

  // Island mode: the card has a space for the room; sit in it (centred, top-aligned) until told to go.
  // { x, y, w, h }: where, in screen points; maxW / maxH: the most the card can grow to hold it.
  placeIslandRoom(p) {
    if (!this.island || this.ownIsland) return;
    const n = (v) => (Number.isFinite(v) ? v : null);
    const r = p && { x: n(p.x), y: n(p.y), w: n(p.w), h: n(p.h), maxW: n(p.maxW) ?? n(p.w), maxH: n(p.maxH) ?? n(p.h) };
    if (!r || [r.x, r.y, r.w, r.h].some((v) => v === null) || !this.freshSeq(p.seq)) return;
    this.setIslandArea(r);
    this.toggleIslandRoom(true);
  }

  // The room page sizes its zoom and drawer to fit the card (null: the whole screen, as usual).
  setIslandArea(r) {
    if (this.ownIsland) r = null; // our own island never sizes the room: it stands in its corner
    const limit = r ? { w: r.maxW, h: r.maxH } : null;
    if (JSON.stringify(limit) !== JSON.stringify(this.islandLimit || null)) {
      this.islandLimit = limit;
      this.broadcast('island', { limit });
    }
    this.islandRect = r;
  }

  // The room window's size, for the island to make room for it.
  roomSize() {
    const w = this.room;
    if (!w || w.isDestroyed()) return null;
    const b = w.getBounds();
    return { w: b.width, h: b.height };
  }

  // What the island app asks the room page for (null when there is no room page to ask).
  async askRoom(js) {
    const w = this.room;
    if (!w || w.isDestroyed() || w.webContents.isLoading()) return null;
    return w.webContents.executeJavaScript(js, true);
  }

  // macOS: on every desktop (Space), like the taskbar. A full-screen app gets a Space of its own;
  // the characters only follow it there when they aren't meant to hide in full screen.
  applySpaces(w) {
    if (process.platform !== 'darwin') return;
    w.setVisibleOnAllWorkspaces(true, { visibleOnFullScreen: !this.store.settings.hideInFullscreen, skipTransformProcessType: true });
  }

  refreshVisibility() {
    for (const w of this.overlays) this.applySpaces(w);
    this.updateIsleCover();
    for (const w of this.overlays) {
      if (w === this.room && this.rw.closing) continue; // fading out: it hides itself
      // The island itself is always there; only the room waits to be called.
      const show = w === this.isle ? !this.isleHidden : this.shouldShow();
      if (show && !w.isVisible()) w.showInactive();
      if (!show && w.isVisible()) w.hide();
    }
    const ball = this.orb?.window;
    if (ball && !ball.webContents.isLoading()) {
      if (this.isleHidden && ball.isVisible()) ball.hide();
      if (!this.isleHidden && !ball.isVisible()) ball.showInactive();
    }
  }

  get isleHidden() {
    return this.fullscreen && this.store.settings.hideInFullscreen && !this.isleOverride
      && (this.foregroundDisplay == null || this.foregroundDisplay === this.isleDisplayId);
  }

  updateIsleCover(force = false) {
    const w = this.isle;
    if (!w || w.isDestroyed()) return;
    // The bar stays full size over maximized windows; it no longer tucks into a small pill.
    const compact = false;
    const orbMode = !!this.orbEnabled;
    if (force || compact !== this.isleCompact || orbMode !== this.sentOrbMode) {
      this.isleCompact = compact;
      this.sentOrbMode = orbMode;
      w.webContents.send('isle', { compact, orbMode });
    }
  }

  setForegroundCover(fullscreen, maximized, displayId, bounds) {
    this.foregroundBounds = bounds;
    this.maximized = maximized;
    this.foregroundDisplay = displayId;
    this.fullscreen = fullscreen;
    this.refreshVisibility();
  }

  applyTop() {
    const top = this.store.settings.alwaysOnTop;
    // The island is no use under another window: it stays on top whatever the setting says.
    for (const w of this.overlays) w.setAlwaysOnTop(top || w === this.isle, TOP_LEVEL);
  }

  reassertTop() {
    for (const w of this.overlays) {
      if (!w.isVisible() || !(this.store.settings.alwaysOnTop || w === this.isle)) continue;
      w.setAlwaysOnTop(true, TOP_LEVEL);
      w.moveTop();
    }
    if (this.orb?.window.isVisible()) this.orb.window.moveTop();
  }

  // ---- Strip ----------------------------------------------------------------

  placeStrip() {
    this.placeRoom();
    // The screens changed: our own island's room window is put on its screen's sheet again.
    if (this.ownIsland && this.roomAlive && this.rw.open && this.rw.frame) { this.rw.arena = null; this.setRoomFrame(this.rw.frame); }
    this.placeIsle();
    if (!this.strip || this.strip.isDestroyed()) return;
    const { workArea } = screen.getPrimaryDisplay();
    this.strip.setBounds({ x: workArea.x, y: workArea.y + workArea.height - STRIP_HEIGHT, width: workArea.width, height: STRIP_HEIGHT });
  }

  openStrip() {
    if (this.strip && !this.strip.isDestroyed()) return;
    const w = this.overlayWindow();
    this.strip = w;
    wireSafety(w, 'strip');
    wireDebug(w, 'strip');
    this.placeStrip();
    // Clicks pass through the strip except over a character (the renderer flips this on hover).
    w.setIgnoreMouseEvents(true, { forward: true });
    w.loadFile(page('strip', 'index.html'));
    w.once('ready-to-show', () => this.shouldShow() && w.showInactive());
    w.on('closed', () => { if (this.strip === w) this.strip = null; });
  }

  // ---- Room -----------------------------------------------------------------

  // The room floats above the taskbar, bottom right unless the user dragged it somewhere.
  // Its size comes from the renderer; the bottom-right corner stays put when it grows. With the
  // drawer open the window reaches down to the taskbar, so the drawer sits on it wherever the room
  // is; the gap under the room is returned for the renderer to keep the room where it was.
  placeRoom() {
    if (!this.room || this.room.isDestroyed()) return 0;
    const width = this.roomWidth || 680;
    const roomH = this.roomHeight || 560;
    // Island mode: hangs under the notch, centred, growing downwards. (Our own island leaves the room
    // in its corner, like room mode.)
    if (this.island && !this.ownIsland) {
      const area = screen.getPrimaryDisplay().workArea;
      const height = Math.max(roomH, this.drawerH || 0);
      const r = this.islandRect;
      this.gap = 0;
      // In the card's space when the island gave one, else just under the menu bar.
      const x = r ? r.x + (r.w - width) / 2 : area.x + (area.width - width) / 2;
      this.room.setBounds({ x: Math.round(x), y: Math.round(r ? r.y : area.y + 6), width, height });
      return 0;
    }
    // Our own island's room is a window of its own that the page sizes (toggleRoomWindow, roomWin).
    if (this.ownIsland) return 0;
    const pos = this.store.settings.roomPos;
    const area = pos ? screen.getDisplayNearestPoint({ x: pos.right, y: pos.bottom }).workArea : screen.getPrimaryDisplay().workArea;
    const right = pos ? Math.min(pos.right, area.x + area.width) : area.x + area.width - 8;
    const bottom = pos ? Math.min(pos.bottom, area.y + area.height) : area.y + area.height;
    // Taller than the screen means the toolbar is out of reach: step the zoom down instead.
    if (roomH > area.height && this.store.settings.roomZoom > 1) {
      this.store.updateSettings({ roomZoom: this.store.settings.roomZoom - 1 });
      return 0;
    }
    const gap = this.drawerH ? area.y + area.height - bottom : 0;
    const height = Math.max(roomH + gap, this.drawerH || 0);
    this.gap = gap;
    this.room.setBounds({ x: Math.max(area.x, right - width), y: Math.max(area.y, bottom + gap - height), width, height });
    return gap;
  }

  // Drag the room window with the cursor until the renderer reports the mouse is up.
  dragRoom(on) {
    clearInterval(this.dragTimer);
    if (!this.room || this.room.isDestroyed() || (this.island && !this.ownIsland)) return;
    // Our own island's room window, by its title bar (window.js): its frame follows the mouse from
    // here (the page draws it there; the sheet under it only moves when it goes to another screen).
    if (this.ownIsland) {
      this.rw.dragging = !!on;
      if (!on) { this.saveRoomFrame(); return; }
      if (this.rw.zoomed && !this.rw.growing) this.setRoomZoomed(false);
      const start = screen.getCursorScreenPoint();
      const f0 = this.roomFrame();
      this.dragTimer = setInterval(() => {
        if (!this.room || this.room.isDestroyed() || !this.rw.open) { this.rw.dragging = false; return clearInterval(this.dragTimer); }
        const p = screen.getCursorScreenPoint();
        const f = this.rw.frame;
        const x = f0.x + p.x - start.x, y = f0.y + p.y - start.y;
        if (!f || f.x !== x || f.y !== y) this.setRoomFrame({ ...f0, x, y });
      }, 8);
      return;
    }
    if (!on) {
      const b = this.room.getBounds();
      this.store.updateSettings({ roomPos: { right: b.x + b.width, bottom: b.y + b.height - (this.gap || 0) } });
      return;
    }
    const start = screen.getCursorScreenPoint();
    const b0 = this.room.getBounds();
    this.dragTimer = setInterval(() => {
      if (!this.room || this.room.isDestroyed()) return clearInterval(this.dragTimer);
      const p = screen.getCursorScreenPoint();
      this.room.setBounds({ ...b0, x: b0.x + p.x - start.x, y: b0.y + p.y - start.y });
    }, 16);
  }

  openRoom() {
    if (this.room && !this.room.isDestroyed()) return;
    const w = this.overlayWindow();
    this.room = w;
    wireSafety(w, 'room');
    wireDebug(w, 'room');
    this.placeRoom();
    // Clicks pass through the empty corners around the diorama (the renderer flips this on hover).
    w.setIgnoreMouseEvents(true, { forward: true });
    w.loadFile(page('room', 'index.html'));
    // Every load (a reload after a crash too) hears whether it is our own island's room window.
    w.webContents.on('did-finish-load', () => this.tellRoom({ own: this.ownIsland, margin: ROOM_SHADOW, open: this.rw.open, zoomed: this.rw.zoomed, ...(this.ownIsland && this.rw.frame ? { frame: this.frameInArena() } : {}) }));
    // Dragged by its title bar: no longer zoomed to the desktop (the Mac's isZoomed goes false too).
    w.on('will-move', () => { if (this.rw.zoomed && !this.rw.growing) this.setRoomZoomed(false); });
    // Hidden in island mode, but the characters keep walking for the island's pictures.
    w.webContents.setBackgroundThrottling(false);
    w.once('ready-to-show', () => this.shouldShow() && w.showInactive());
    w.on('closed', () => { if (this.room === w) this.room = null; });
    if (DEBUG) {
      // Dump what the room canvas actually contains, for debugging without looking at the screen.
      setTimeout(async () => {
        if (w.isDestroyed()) return;
        // DESKMATES_DEBUG_JS: a script to run in the room first (open the editor, pick a tab...).
        if (process.env.DESKMATES_DEBUG_JS) {
          await w.webContents.executeJavaScript(process.env.DESKMATES_DEBUG_JS).catch((e) => console.log(`[room] debug js: ${e}`));
          await new Promise((r) => setTimeout(r, 1500));
        }
        const out =require('path').join(require('os').tmpdir(), 'deskmates-room.png');
        const url = await w.webContents.executeJavaScript('document.getElementById("room").toDataURL("image/png")').catch((e) => String(e));
        if (url.startsWith('data:')) require('fs').writeFileSync(out, Buffer.from(url.split(',')[1], 'base64'));
        console.log(`[room] canvas dump -> ${url.startsWith('data:') ? out : url}`);
        // And the whole window as composed, drawer included.
        const shot = require('path').join(require('os').tmpdir(), 'deskmates-window.png');
        require('fs').writeFileSync(shot, (await w.webContents.capturePage()).toPNG());
        console.log(`[room] window dump -> ${shot}`);
        // DESKMATES_DEBUG_STEPS: a JSON list of more scripts, a window dump after each (-1, -2...).
        const steps = (() => { try { return JSON.parse(process.env.DESKMATES_DEBUG_STEPS || '[]'); } catch { return []; } })();
        for (const [i, js] of steps.entries()) {
          if (w.isDestroyed()) return;
          // '@guild ...' runs inside the drawer's guild page.
          const frame = js.startsWith('@guild ') ? w.webContents.mainFrame.framesInSubtree.find((f) => f.url.includes('/guild/')) : null;
          await (frame || w.webContents).executeJavaScript(js.replace(/^@guild /, '')).then((r) => console.log(`[room] debug step ${i + 1} -> ${String(r).slice(0, 300)}`)).catch((e) => console.log(`[room] debug step ${i + 1}: ${e}`));
          await new Promise((r) => setTimeout(r, 1800));
          const file = require('path').join(require('os').tmpdir(), `deskmates-window-${i + 1}.png`);
          require('fs').writeFileSync(file, (await w.webContents.capturePage()).toPNG());
          console.log(`[room] window dump ${i + 1} -> ${file}`);
        }
      }, 6000);
    }
  }

  // ---- Island ---------------------------------------------------------------

  // Which screen the island is on (settings.island.islandScreen, Settings.swift 島在哪個螢幕): the main
  // one, or whichever the pointer is on ('mouse').
  isleDisplay() {
    if (this.orb) return this.orb.display();
    if (this.store.settings.island?.islandScreen === 'mouse') return screen.getDisplayNearestPoint(screen.getCursorScreenPoint());
    return screen.getPrimaryDisplay();
  }

  placeIsle(display = this.isleDisplay()) {
    if (!this.isle || this.isle.isDestroyed() || this.isleSwapping) return;
    // The work area: under a taskbar docked at the top, not on it.
    const area = display.workArea;
    this.orb?.restore();
    const moved = this.isleDisplayId !== display.id;
    this.isleDisplayId = display.id;
    const want = { x: area.x, y: area.y, width: area.width, height: Math.min(ISLE.height, area.height) };
    if (this.orb) {
      const ball = this.orb.ball();
      const height = Math.min(this.orbCardHeight || ISLE.height, want.height);
      // In place, like the Mac's island: the card's top edge is the bar's (orb.html: 30 high, 9 down
      // from the ball's square), or its bottom edge where there is no room below (height: the card and
      // 20 under it for the spring's overshoot).
      const below = ball.y + 8;
      const top = below + height <= area.y + area.height ? below : ball.y + 39 + 20 - height;
      const cardY = Math.max(area.y, Math.min(top, area.y + area.height - height));
      // Include the ball in the animation surface so the first frame can start exactly under it.
      want.y = Math.min(ball.y, cardY);
      want.height = Math.max(cardY + height, ball.y + ball.height) - want.y;
      this.orbCenter = ball.x + ball.width / 2 - area.x;
      this.cardOffset = cardY - want.y;
      this.orbAnchorY = ball.y + ball.height / 2 - cardY - 1;
    } else this.orbCenter = null;
    const b = this.isle.getBounds();
    if (b.x !== want.x || b.y !== want.y || b.width !== want.width || b.height !== want.height) this.isle.setBounds(want);
    if (!this.isle.webContents.isLoading() && this.isleReady) {
      if (this.sentCenter !== this.orbCenter || this.sentAnchorY !== this.orbAnchorY || this.sentOffset !== this.cardOffset || this.sentBar !== this.orbBar) {
        this.sentBar = this.orbBar;
        this.sentCenter = this.orbCenter;
        this.sentAnchorY = this.orbAnchorY;
        this.sentOffset = this.cardOffset;
        this.isle.webContents.send('isle', { orbCenter: this.orbCenter, anchorY: this.orbAnchorY, cardOffset: this.cardOffset, orbBar: this.orbBar });
      }
      if (moved) this.refreshVisibility();
      else this.updateIsleCover();
    }
  }

  // Following the mouse: the pointer on another screen moves the island there — it shrinks away here
  // and grows out there (the page plays both halves; IslandSwap.swift).
  followIsle() {
    clearInterval(this.isleFollow);
    this.isleFollow = null;
    if (this.orb) return;
    if (this.store.settings.island?.islandScreen !== 'mouse') {
      if (this.isle && this.isleDisplayId !== screen.getPrimaryDisplay().id) this.placeIsle();
      return;
    }
    const check = () => {
      if (!this.isle || this.isle.isDestroyed() || this.isleSwapping) return;
      const d = this.isleDisplay();
      if (d.id !== this.isleDisplayId) this.swapIsle(d);
    };
    this.isleFollow = setInterval(check, 300);
    check();
  }

  async swapIsle(display) {
    const w = this.isle;
    this.isleSwapping = true;
    const wait = (ms) => new Promise((r) => setTimeout(r, ms));
    try {
      w.webContents.send('isle', { swap: 'out' });
      await wait(240);
      if (w.isDestroyed()) return;
      this.isleSwapping = false;
      this.placeIsle(display);
      this.isleSwapping = true;
      await wait(60); // the page has its new width before it grows
      if (!w.isDestroyed()) w.webContents.send('isle', { swap: 'in' });
    } finally {
      this.isleSwapping = false;
    }
  }

  openIsle() {
    if (this.isle && !this.isle.isDestroyed()) return;
    const w = this.overlayWindow();
    this.isle = w;
    // Never paused: a see-through window on top that Windows counts as covered (or one hidden and
    // shown again) stopped drawing, and the card's last frame (its glass, half closed) stayed on the
    // screen over everything.
    w.webContents.setBackgroundThrottling(false);
    wireSafety(w, 'isle');
    wireDebug(w, 'isle');
    this.placeIsle();
    this.followIsle();
    // Clicks pass through everywhere but the island, its card and the mates (the page flips this on hover).
    w.setIgnoreMouseEvents(true, { forward: true });
    this.isleReady = false;
    w.loadFile(page('isle', 'index.html'));
    // Every load (a reload after a crash too) starts click-through, and hears whether the room is out.
    w.webContents.on('did-finish-load', () => {
      w.setIgnoreMouseEvents(true, { forward: true });
      this.updateIsleCover(true);
      w.webContents.send('isle', { orbCenter: this.orbCenter, anchorY: this.orbAnchorY, cardOffset: this.cardOffset });
      w.webContents.send('isle', { roomOpen: !!this.islandOpen });
      // First run (no save yet): the island opens its settings card by itself once, as on the Mac.
      if (this.store.firstRun && !this.firstRunShown) {
        this.firstRunShown = true;
        setTimeout(() => { if (this.isle === w && !w.isDestroyed()) w.webContents.send('dock:open', { pane: 'settings' }); }, 2000);
      }
    });
    w.once('ready-to-show', () => { this.isleReady = true; if (!this.isleHidden) w.showInactive(); });
    w.on('blur', () => {
      if (!this.isleOverride) return;
      this.isleOverride = false;
      this.refreshVisibility();
    });
    w.on('closed', () => {
      if (this.isle !== w) return;
      this.isle = null;
      clearInterval(this.isleFollow);
    });
    if (DEBUG) {
      // DESKMATES_DEBUG_ISLE: scripts to run in the island page (a JSON list), a window dump after each.
      setTimeout(async () => {
        const steps = (() => { try { return JSON.parse(process.env.DESKMATES_DEBUG_ISLE || '["0"]'); } catch { return ['0']; } })();
        for (const [i, js] of steps.entries()) {
          if (w.isDestroyed()) return;
          // '@settings' / '@guild': open the card on that page, as a menu would; '@room': the 房間 button.
          if (js === '@room') this.toggleIslandRoom();
          else if (js[0] === '@') w.webContents.send('dock:open', { pane: js.slice(1) });
          else await w.webContents.executeJavaScript(js, true).catch((e) => console.log(`[isle] debug step ${i}: ${e}`));
          await new Promise((r) => setTimeout(r, 1500));
          if (w.isDestroyed()) return;
          const file = path.join(require('os').tmpdir(), `deskmates-isle-${i}.png`);
          try {
            require('fs').writeFileSync(file, (await w.webContents.capturePage()).toPNG());
            console.log(`[isle] window dump ${i} -> ${file}`);
          } catch (e) {
            console.log(`[isle] window dump ${i}: ${e}`);
          }
        }
      }, 5000);
    }
  }

  resizeRoom(width, height, drawerH = 0) {
    if (DEBUG) console.log(`[deskmates] room ${width}x${height} drawer ${drawerH}`);
    this.roomWidth = Math.ceil(width);
    this.roomHeight = Math.ceil(height);
    this.drawerH = drawerH;
    return this.placeRoom();
  }

  // ---- Our own island's room window (RoomWindow.swift) ------------------------------
  // The 房間 button grows it out from under the island; it can be dragged by its title bar, resized
  // from its edges, minimized and zoomed to the desktop with its traffic lights, and it hugs the
  // picture (the page works out the size). Only on our own island (Windows).

  get roomAlive() {
    return !!this.room && !this.room.isDestroyed();
  }

  // What the page should know about the window: { own, margin, open, frame, growing, zoomed, inside, fade, show }.
  tellRoom(win) {
    if (!this.roomAlive || this.room.webContents.isLoading()) return;
    this.room.webContents.send('island', { win });
  }

  // The Mac window's frame, in screen points: where the page draws the window.
  roomFrame() {
    if (this.rw.frame) return { ...this.rw.frame };
    const b = this.room.getBounds();
    return { x: b.x + ROOM_SHADOW, y: b.y + ROOM_SHADOW, width: b.width - 2 * ROOM_SHADOW, height: b.height - 2 * ROOM_SHADOW };
  }

  // The see-through sheet the frame is drawn on: the whole screen its middle is on. One row short of
  // it: a see-through window exactly the size of the screen is taken for a full-screen one (it turns
  // black, the taskbar drops behind it).
  roomArena(f) {
    const b = screen.getDisplayNearestPoint({ x: Math.round(f.x + f.width / 2), y: Math.round(f.y + f.height / 2) }).bounds;
    return { x: b.x, y: b.y, width: b.width, height: b.height - 1 };
  }

  // The sheet under this frame (moved only when the frame goes to another screen).
  placeArena(f) {
    const rw = this.rw;
    const a = this.roomArena(f);
    const was = rw.arena;
    if (!was || was.x !== a.x || was.y !== a.y || was.width !== a.width || was.height !== a.height) this.room.setBounds(a);
    rw.arena = a;
  }

  // The frame as the page wants it: from the sheet's corner.
  frameInArena(f = this.rw.frame) {
    const a = this.rw.arena || { x: 0, y: 0 };
    return { x: f.x - a.x, y: f.y - a.y, w: f.width, h: f.height };
  }

  // The window is here now (more: growing, hold... for the page, in the same message).
  setRoomFrame(f, more = {}) {
    const rw = this.rw;
    rw.frame = { x: Math.round(f.x), y: Math.round(f.y), width: Math.round(f.width), height: Math.round(f.height) };
    this.placeArena(rw.frame);
    this.tellRoom({ frame: this.frameInArena(), ...more });
  }

  // Click 房間: out it comes; again: away. Out of sight (minimized) counts as not there: the click calls it back.
  toggleRoomWindow(open) {
    const rw = this.rw;
    if (open === undefined) open = !rw.open || rw.minimized;
    if (open && rw.open && rw.minimized) return this.openRoomWindow();
    if (open === rw.open && !rw.closing) return;
    if (open) this.openRoomWindow();
    else this.closeRoomWindow();
  }

  openRoomWindow() {
    if (!this.roomAlive) return;
    const w = this.room;
    const rw = this.rw;
    if (rw.open) {
      // Minimized: back where it was, and seen for a moment so you know where it is.
      if (rw.minimized) {
        rw.minimized = false;
        if (!(this.fullscreen && this.store.settings.hideInFullscreen)) w.showInactive();
        this.tellRoom({ fade: 'in', show: true });
      } else {
        w.moveTop();
        this.tellRoom({ show: true });
      }
      this.broadcast('isle', { roomOpen: true });
      return;
    }
    clearTimeout(rw.hideTimer);
    rw.open = true;
    rw.closing = false;
    rw.minimized = false;
    rw.zoomed = false;
    this.islandOpen = true;
    // On the island's screen (the one the mouse is on: it just clicked the island's button), out of that
    // button: a small piece there first, then down to the last size and place. (Opened some other way,
    // with the mouse nowhere near the island: out from under the island.)
    const cur = screen.getCursorScreenPoint();
    const display = screen.getDisplayNearestPoint(cur);
    const a = display.workArea;
    const saved = this.savedRoomFrame();
    rw.userSized = !!saved;
    const end = saved || this.defaultRoomFrame(a);
    // The showreel's open (rw.openFull): straight out to the whole desktop, zoomed, not small first.
    const full = !!rw.openFull;
    rw.openFull = false;
    const to = full ? roomMaxIn(a) : end;
    if (full) { rw.unzoomed = end; rw.zoomed = true; }
    // Where it comes from has to be on the screen it ends on (the sheet it is drawn on is that screen).
    const arena = this.roomArena(to);
    const onIt = (r) => inRect({ x: r.x + r.width / 2, y: r.y + r.height / 2 }, arena);
    // Asked from the island's card (just now): the room starts as that card, over it, and grows from it.
    const card = rw.from && Date.now() - rw.from.at < 1000 && onIt(rw.from) ? rw.from : null;
    rw.from = null;
    const byButton = !card && cur.y < a.y + 160 && Math.abs(cur.x - (a.x + a.width / 2)) < 700;
    const small = byButton ? { x: cur.x - 110, y: cur.y - 20, width: 220, height: 80 } : { x: a.x + a.width / 2 - 180, y: a.y + 44, width: 360, height: 130 };
    // (Remembered on another screen than the island's: it comes up where it was, a little smaller.)
    const start = card || (onIt(small) ? small : { x: to.x + to.width * 0.04, y: to.y + to.height * 0.04, width: to.width * 0.92, height: to.height * 0.92 });
    // Out of the island's 房間 button: the window is its last size at once (nothing of it seen), and in
    // it the page grows a glass from the button to just round the room, the room growing along, then
    // the glass fades away (room/window.js emerge). Otherwise the window grows from a small piece and
    // fades in.
    const EMERGE_MS = 900;
    this.setRoomFrame(card ? to : start);
    // (The card: from the sheet's corner, like the frame; the page wraps the window round the room
    // before it grows, so where the frame is can still change.)
    const emerge = card ? { x: card.x - arena.x, y: card.y - arena.y, w: card.width, h: card.height, ms: EMERGE_MS } : false;
    this.tellRoom({ own: true, margin: ROOM_SHADOW, open: true, zoomed: full, show: true, fade: card ? 'now' : 'in', frame: this.frameInArena(), emerge });
    if (!(this.fullscreen && this.store.settings.hideInFullscreen)) w.showInactive();
    clearTimeout(rw.emergeTimer);
    if (card) {
      rw.growing = true;
      rw.emergeTimer = setTimeout(() => {
        rw.growing = false;
        this.tellRoom({ emerge: false });
      }, EMERGE_MS + 120);
    } else this.animateRoom(start, to, byButton ? 460 : 320);
    this.startRoomBeat();
    this.broadcast('isle', { roomOpen: true });
  }

  closeRoomWindow() {
    const rw = this.rw;
    if (!rw.open) return;
    this.saveRoomFrame();
    rw.open = false;
    this.islandOpen = false;
    this.stopRoomMoves();
    clearInterval(rw.beat);
    rw.inside = false;
    this.broadcast('isle', { roomOpen: false });
    if (!this.roomAlive) return;
    // Building stops, and the window fades out (0.16 s) before it goes.
    this.tellRoom({ open: false, fade: 'out' });
    if (rw.minimized || !this.room.isVisible()) {
      rw.minimized = false;
      this.room.hide();
      return;
    }
    rw.closing = true;
    clearTimeout(rw.hideTimer);
    rw.hideTimer = setTimeout(() => {
      rw.closing = false;
      if (!rw.open && this.roomAlive) this.room.hide();
    }, 170);
  }

  // Switched away from our own island with the window out: back to an ordinary hidden room page.
  leaveRoomWindow() {
    const rw = this.rw;
    this.stopRoomMoves();
    clearInterval(rw.beat);
    clearTimeout(rw.hideTimer);
    Object.assign(rw, { open: false, growing: false, zoomed: false, minimized: false, closing: false, frame: null, arena: null });
  }

  // Remembered where it was (not while growing or zoomed: the Mac keeps the frame from before).
  saveRoomFrame() {
    const rw = this.rw;
    if (!rw.open || rw.growing || rw.zoomed || rw.minimized || !this.roomAlive || !this.room.isVisible()) return;
    try {
      require('fs').writeFileSync(path.join(app.getPath('userData'), ROOM_FRAME_FILE), JSON.stringify({ ...this.roomFrame(), user: !!rw.userSized }));
    } catch { /* nowhere to write */ }
  }

  savedRoomFrame() {
    try {
      const r = JSON.parse(require('fs').readFileSync(path.join(app.getPath('userData'), ROOM_FRAME_FILE), 'utf8'));
      // Only a size you chose (dragged an edge): one the window only shrank to round a small room isn't kept.
      if (!r.user || ![r.x, r.y, r.width, r.height].every(Number.isFinite) || r.width < ROOM_MIN.width || r.height < ROOM_MIN.height || r.width > ROOM_MAX.width || r.height > ROOM_MAX.height) return null;
      // Its title bar has to be all on some screen, so it never opens out of reach after a screen goes.
      const bar = [{ x: r.x, y: r.y }, { x: r.x + r.width - 1, y: r.y + 39 }];
      if (!screen.getAllDisplays().some((d) => bar.every((p) => inRect(p, d.workArea)))) return null;
      return r;
    } catch {
      return null;
    }
  }

  // The frame the room takes opened straight to the whole desktop (rw.openFull) from where the mouse is.
  roomZoomFrame() {
    return roomMaxIn(screen.getDisplayNearestPoint(screen.getCursorScreenPoint()).workArea);
  }

  // The first time (nothing remembered): big for this screen, up to ROOM_MAX; dragged smaller, that is remembered.
  defaultRoomFrame(a) {
    const width = Math.min(a.width - 80, ROOM_MAX.width, Math.max(960, Math.round(a.width * 0.6)));
    const height = Math.min(a.height - 80, ROOM_MAX.height, Math.max(720, Math.round(a.height * 0.85)));
    return { x: Math.round(a.x + (a.width - width) / 2), y: Math.round(a.y + (a.height - height) / 2), width, height };
  }

  // From one frame to another along the Mac's curve: the page draws the way there itself (window.js
  // frame, the same curve), every step with the room laid out for it; it waits for the end before
  // fitting the room. `hold`: the room keeps its size on the way (the window only wraps round it).
  animateRoom(from, to, ms, hold = false) {
    const rw = this.rw;
    clearTimeout(rw.anim);
    rw.growing = true;
    this.placeArena(to);
    this.setRoomFrame(to, { growing: true, from: this.frameInArena(from), ms, hold });
    rw.anim = setTimeout(() => {
      if (!this.roomAlive) return;
      rw.growing = false;
      this.tellRoom({ growing: false, emerge: false });
    }, ms + 30);
  }

  stopRoomMoves() {
    const rw = this.rw;
    clearTimeout(rw.anim);
    clearInterval(rw.sizer);
    clearTimeout(rw.emergeTimer);
    rw.growing = false;
    rw.sizer = null;
  }

  // Five times a second while it is out: is the mouse over it (the page fades its glass in and out).
  startRoomBeat() {
    const rw = this.rw;
    clearInterval(rw.beat);
    rw.beat = setInterval(() => {
      if (!this.roomAlive || !rw.open) return clearInterval(rw.beat);
      if (rw.minimized || !this.room.isVisible()) return;
      const at = screen.getCursorScreenPoint();
      const f = this.roomFrame();
      const inside = inRect(at, f);
      // The sheet the window is drawn on covers the whole screen: it must never be left taking
      // clicks with the mouse off the window and no button held (a mouse-up the page missed).
      const near = inRect(at, { x: f.x - 12, y: f.y - 12, width: f.width + 24, height: f.height + 24 });
      // (Nor left following the mouse: an edge or the title bar still held when the button is up.)
      const stuck = this.mouseDown === false && (rw.sizer || rw.dragging || (rw.taking && !near));
      rw.stuck = stuck ? (rw.stuck || 0) + 1 : 0;
      if (rw.stuck >= 2) {
        rw.stuck = 0;
        rw.taking = false;
        clearInterval(rw.sizer);
        rw.sizer = null;
        clearInterval(this.dragTimer);
        rw.dragging = false;
        this.room.setIgnoreMouseEvents(true, { forward: true });
        this.tellRoom({ inside: false, letGo: true });
        return;
      }
      if (inside === rw.inside) return;
      rw.inside = inside;
      this.tellRoom({ inside });
    }, 200);
  }

  setRoomZoomed(on) {
    this.rw.zoomed = on;
    this.tellRoom({ zoomed: on });
  }

  // The page's window ops ('room:win' from room-window.js): hug, min, zoom, resize.
  roomWin(op, arg = {}) {
    const rw = this.rw;
    if (!this.ownIsland || !this.roomAlive || !rw.open) return null;
    switch (op) {
      case 'hug': return this.hugRoom(arg);
      case 'min':
        // Out of sight until 房間 is pressed again (a window off the taskbar has nowhere to minimize to).
        if (rw.minimized || rw.growing) return null;
        this.saveRoomFrame();
        rw.minimized = true;
        this.tellRoom({ fade: 'out' });
        clearTimeout(rw.hideTimer);
        rw.hideTimer = setTimeout(() => { if (rw.minimized && this.roomAlive) this.room.hide(); }, 170);
        return null;
      case 'zoom': {
        // Green light: the whole desktop, and back to where it was.
        if (rw.growing) return null;
        const f = this.roomFrame();
        if (rw.zoomed && rw.unzoomed) {
          this.setRoomZoomed(false);
          this.animateRoom(f, rw.unzoomed, 250);
        } else {
          rw.unzoomed = f;
          const a = screen.getDisplayNearestPoint({ x: f.x + f.width / 2, y: f.y + f.height / 2 }).workArea;
          this.setRoomZoomed(true);
          this.animateRoom(f, roomMaxIn(a), 250);
        }
        return null;
      }
      case 'resize': return this.resizeRoomEdge(arg);
      default: return null;
    }
  }

  // Wrap the window round the picture: about its middle, or (editing on or off: a bar more or less)
  // keeping its top edge and staying on the screen. Not while growing, zoomed or minimized. Always
  // smoothly (the page draws the way there, the room staying the size it is), but `now`: at once,
  // for the page's own opening (the room isn't seen yet). The size it will be is returned, and how
  // long it takes to get there (ms; none when it doesn't move).
  hugRoom({ w, h, keepTop, now }) {
    const rw = this.rw;
    const f = this.roomFrame();
    const same = { w: f.width, h: f.height };
    if (!Number.isFinite(w) || !Number.isFinite(h) || (rw.growing && !now) || rw.zoomed || rw.minimized || (rw.sizer && !keepTop)) return same;
    w = Math.min(ROOM_MAX.width, Math.max(ROOM_MIN.width, Math.ceil(w)));
    h = Math.min(ROOM_MAX.height, Math.max(ROOM_MIN.height, Math.ceil(h)));
    // Its middle is kept to the half point from one wrap to the next (worked out from the frame each
    // time, a window an odd number of points wider than the next walked a point sideways every time
    // the build bar came and went).
    const was = rw.hugged;
    const kept = was && was.to.x === f.x && was.to.y === f.y && was.to.width === f.width && was.to.height === f.height ? was : null;
    const cx = kept ? kept.cx : f.x + f.width / 2;
    const cy = kept ? kept.cy : f.y + f.height / 2;
    let to;
    if (keepTop) {
      const v = screen.getDisplayNearestPoint({ x: f.x + f.width / 2, y: f.y + f.height / 2 }).workArea;
      w = Math.min(w, v.width);
      h = Math.min(h, v.height);
      // No room below: it grows upwards.
      to = { x: Math.round(cx - w / 2), y: Math.min(f.y, v.y + v.height - h), width: w, height: h };
    } else {
      if (Math.abs(f.width - w) <= 1 && Math.abs(f.height - h) <= 1) return same;
      to = { x: Math.round(cx - w / 2), y: Math.round(cy - h / 2), width: w, height: h };
    }
    if (to.x === f.x && to.y === f.y && to.width === f.width && to.height === f.height) return same;
    rw.hugged = { to, cx, cy: keepTop ? to.y + h / 2 : cy };
    if (now) { this.setRoomFrame(to); return { w, h }; }
    // The build bar takes 0.38 s to slide up (window.css .rw-edit): the window makes room as it does.
    const ms = keepTop ? 380 : 260;
    this.animateRoom(f, to, ms, true);
    return { w, h, ms };
  }

  // Resizing from an edge or corner the page's handles report ('n', 'se'...), following the mouse
  // until the page says it let go. A see-through frameless window has no resize border of its own.
  resizeRoomEdge({ edge, on }) {
    const rw = this.rw;
    clearInterval(rw.sizer);
    rw.sizer = null;
    if (!on || !/^(n|s|e|w|ne|nw|se|sw)$/.test(edge || '') || rw.growing) return null;
    if (rw.zoomed) this.setRoomZoomed(false);
    rw.userSized = true;
    const p0 = screen.getCursorScreenPoint();
    const f0 = this.roomFrame();
    rw.sizer = setInterval(() => {
      if (!this.roomAlive || !rw.open) { clearInterval(rw.sizer); rw.sizer = null; return; }
      const p = screen.getCursorScreenPoint();
      const dx = p.x - p0.x;
      const dy = p.y - p0.y;
      const f = { ...f0 };
      const cw = (v) => Math.min(ROOM_MAX.width, Math.max(ROOM_MIN.width, v));
      const ch = (v) => Math.min(ROOM_MAX.height, Math.max(ROOM_MIN.height, v));
      if (edge.includes('e')) f.width = cw(f0.width + dx);
      if (edge.includes('s')) f.height = ch(f0.height + dy);
      if (edge.includes('w')) { f.width = cw(f0.width - dx); f.x = f0.x + f0.width - f.width; }
      if (edge.includes('n')) { f.height = ch(f0.height - dy); f.y = f0.y + f0.height - f.height; }
      const g = this.roomFrame();
      if (g.x !== f.x || g.y !== f.y || g.width !== f.width || g.height !== f.height) this.setRoomFrame(f);
    }, 1000 / 60);
    return null;
  }

  // ---- Drawer ---------------------------------------------------------------

  // Settings and the guild book open in the strip's or room's drawer, never a window of their own.
  openDrawer(pane, tab) {
    this.bringUp();
    const w = this.front;
    if (!w) return;
    const send = () => {
      w.webContents.send('dock:open', { pane, tab });
      w.focus();
    };
    if (w.webContents.isLoading()) w.webContents.once('did-finish-load', send);
    else send();
  }

  openSettings() {
    this.openDrawer('settings');
  }

  openGuild(tab) {
    this.openDrawer('guild', tab);
  }
}

module.exports = { note, Windows };
