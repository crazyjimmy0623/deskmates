// All Deskmates windows: the taskbar strip, the room and the island. Settings and the guild book open
// in a drawer, or in the island's card.
const { app, BrowserWindow, ipcMain, screen } = require('electron');
const { buildIcon } = require('./icon');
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
// (glass, traffic lights, edges) inside a see-through margin that leaves room for its shadow; a
// "frame" below is the Mac window's frame, the BrowserWindow is that plus ROOM_SHADOW each side.
const ROOM_SHADOW = 28;
const ROOM_MIN = { width: 280, height: 220 };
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

class Windows {
  constructor(store) {
    this.store = store;
    this.strip = null;
    this.room = null;
    this.isle = null;
    this.fullscreen = false;
    // Our own island's room window: open, growing (or zooming), zoomed to the desktop, minimized, closing.
    this.rw = { open: false, growing: false, zoomed: false, minimized: false, closing: false, unzoomed: null, inside: false };
    ipcMain.on('isle:room', () => this.ownIsland && this.toggleIslandRoom());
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

  applyMode() {
    if (!this.island) this.islandOpen = false;
    if (this.ownIsland) this.openIsle();
    else this.close('isle');
    if (this.store.settings.mode === 'room' || this.island) {
      this.close('strip');
      this.openRoom();
      if (!this.ownIsland && this.rw.open) this.leaveRoomWindow();
      this.tellRoom({ own: this.ownIsland, margin: ROOM_SHADOW });
      this.placeRoom(); // room <-> island moves it between the corner and the notch
    } else {
      this.close('room');
      this.openStrip();
    }
    // One taskbar button: the island's, while it is there.
    if (this.room && !this.room.isDestroyed()) this.room.setSkipTaskbar(this.ownIsland);
    // Our own island's room window is dragged by its title bar (-webkit-app-region: drag), which
    // Windows only honours on a movable window; the strip and the old room move themselves.
    if (this.room && !this.room.isDestroyed()) this.room.setMovable(this.ownIsland);
    this.applyTop();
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
    const hidden = this.fullscreen && this.store.settings.hideInFullscreen;
    for (const w of this.overlays) {
      if (w === this.room && this.rw.closing) continue; // fading out: it hides itself
      // The island itself is always there; only the room waits to be called.
      const show = w === this.isle ? !hidden : this.shouldShow();
      if (show && !w.isVisible()) w.showInactive();
      if (!show && w.isVisible()) w.hide();
    }
  }

  setFullscreen(full) {
    if (this.fullscreen === full) return;
    if (DEBUG) console.log(`[deskmates] fullscreen=${full}`);
    this.fullscreen = full;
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
  }

  // ---- Strip ----------------------------------------------------------------

  placeStrip() {
    this.placeRoom();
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
    if (!this.room || this.room.isDestroyed() || this.island) return;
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
    w.webContents.on('did-finish-load', () => this.tellRoom({ own: this.ownIsland, margin: ROOM_SHADOW, open: this.rw.open, zoomed: this.rw.zoomed }));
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
    if (this.store.settings.island?.islandScreen === 'mouse') return screen.getDisplayNearestPoint(screen.getCursorScreenPoint());
    return screen.getPrimaryDisplay();
  }

  placeIsle(display = this.isleDisplay()) {
    if (!this.isle || this.isle.isDestroyed() || this.isleSwapping) return;
    // The work area: under a taskbar docked at the top, not on it.
    const area = display.workArea;
    this.isleDisplayId = display.id;
    const want = { x: area.x, y: area.y, width: area.width, height: Math.min(ISLE.height, area.height) };
    const b = this.isle.getBounds();
    if (b.x !== want.x || b.y !== want.y || b.width !== want.width || b.height !== want.height) this.isle.setBounds(want);
  }

  // Following the mouse: the pointer on another screen moves the island there — it shrinks away here
  // and grows out there (the page plays both halves; IslandSwap.swift).
  followIsle() {
    clearInterval(this.isleFollow);
    this.isleFollow = null;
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
    wireSafety(w, 'isle');
    wireDebug(w, 'isle');
    this.placeIsle();
    this.followIsle();
    // Clicks pass through everywhere but the island, its card and the mates (the page flips this on hover).
    w.setIgnoreMouseEvents(true, { forward: true });
    w.loadFile(page('isle', 'index.html'));
    // Every load (a reload after a crash too) starts click-through, and hears whether the room is out.
    w.webContents.on('did-finish-load', () => {
      w.setIgnoreMouseEvents(true, { forward: true });
      w.webContents.send('isle', { roomOpen: !!this.islandOpen });
    });
    w.once('ready-to-show', () => { if (!(this.fullscreen && this.store.settings.hideInFullscreen)) w.showInactive(); });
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

  // What the page should know about the window: { own, margin, open, growing, zoomed, inside, fade, show }.
  tellRoom(win) {
    if (!this.roomAlive || this.room.webContents.isLoading()) return;
    this.room.webContents.send('island', { win });
  }

  // The Mac window's frame: the BrowserWindow less its shadow margin.
  roomFrame() {
    const b = this.room.getBounds();
    return { x: b.x + ROOM_SHADOW, y: b.y + ROOM_SHADOW, width: b.width - 2 * ROOM_SHADOW, height: b.height - 2 * ROOM_SHADOW };
  }

  setRoomFrame(f) {
    const x = Math.round(f.x);
    const y = Math.round(f.y);
    this.room.setBounds({ x: x - ROOM_SHADOW, y: y - ROOM_SHADOW, width: Math.round(f.width) + 2 * ROOM_SHADOW, height: Math.round(f.height) + 2 * ROOM_SHADOW });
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
    // On the island's screen (the one the mouse is on: it just clicked the island's button), out from
    // under the island: a small piece under it first, then up to the last size and place.
    const display = screen.getDisplayNearestPoint(screen.getCursorScreenPoint());
    const a = display.workArea;
    const end = this.savedRoomFrame() || this.defaultRoomFrame(a);
    const start = { x: a.x + a.width / 2 - 180, y: a.y + 44, width: 360, height: 130 };
    this.setRoomFrame(start);
    this.tellRoom({ own: true, margin: ROOM_SHADOW, open: true, zoomed: false, show: true, fade: 'in' });
    if (!(this.fullscreen && this.store.settings.hideInFullscreen)) w.showInactive();
    this.animateRoom(start, end, 320);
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
    Object.assign(rw, { open: false, growing: false, zoomed: false, minimized: false, closing: false });
  }

  // Remembered where it was (not while growing or zoomed: the Mac keeps the frame from before).
  saveRoomFrame() {
    const rw = this.rw;
    if (!rw.open || rw.growing || rw.zoomed || rw.minimized || !this.roomAlive || !this.room.isVisible()) return;
    try {
      require('fs').writeFileSync(path.join(app.getPath('userData'), ROOM_FRAME_FILE), JSON.stringify(this.roomFrame()));
    } catch { /* nowhere to write */ }
  }

  savedRoomFrame() {
    try {
      const r = JSON.parse(require('fs').readFileSync(path.join(app.getPath('userData'), ROOM_FRAME_FILE), 'utf8'));
      if (![r.x, r.y, r.width, r.height].every(Number.isFinite) || r.width < ROOM_MIN.width || r.height < ROOM_MIN.height) return null;
      // Its title bar has to be all on some screen, so it never opens out of reach after a screen goes.
      const bar = [{ x: r.x, y: r.y }, { x: r.x + r.width - 1, y: r.y + 39 }];
      if (!screen.getAllDisplays().some((d) => bar.every((p) => inRect(p, d.workArea)))) return null;
      return r;
    } catch {
      return null;
    }
  }

  defaultRoomFrame(a) {
    const width = Math.min(960, a.width - 80);
    const height = Math.min(720, a.height - 80);
    return { x: Math.round(a.x + (a.width - width) / 2), y: Math.round(a.y + (a.height - height) / 2), width, height };
  }

  // From one frame to another along the Mac's curve; the page waits for it to finish before fitting the room.
  animateRoom(from, to, ms) {
    const rw = this.rw;
    clearInterval(rw.anim);
    rw.growing = true;
    this.tellRoom({ growing: true });
    const t0 = Date.now();
    const lerp = (a, b, k) => a + (b - a) * k;
    rw.anim = setInterval(() => {
      if (!this.roomAlive) return clearInterval(rw.anim);
      const t = Math.min(1, (Date.now() - t0) / ms);
      const k = GROW(t);
      this.setRoomFrame({ x: lerp(from.x, to.x, k), y: lerp(from.y, to.y, k), width: lerp(from.width, to.width, k), height: lerp(from.height, to.height, k) });
      if (t < 1) return;
      clearInterval(rw.anim);
      rw.growing = false;
      this.tellRoom({ growing: false });
    }, 1000 / 60);
  }

  stopRoomMoves() {
    const rw = this.rw;
    clearInterval(rw.anim);
    clearInterval(rw.sizer);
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
      const inside = inRect(screen.getCursorScreenPoint(), this.roomFrame());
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
          this.animateRoom(f, a, 250);
        }
        return null;
      }
      case 'resize': return this.resizeRoomEdge(arg);
      default: return null;
    }
  }

  // Wrap the window round the picture: about its middle, or (editing on or off: a bar more or less)
  // keeping its top edge and staying on the screen. Not while growing, zoomed or minimized. The size
  // it came out is returned.
  hugRoom({ w, h, keepTop }) {
    const rw = this.rw;
    const f = this.roomFrame();
    const now = { w: f.width, h: f.height };
    if (!Number.isFinite(w) || !Number.isFinite(h) || rw.growing || rw.zoomed || rw.minimized || (rw.sizer && !keepTop)) return now;
    w = Math.max(ROOM_MIN.width, Math.ceil(w));
    h = Math.max(ROOM_MIN.height, Math.ceil(h));
    if (keepTop) {
      const v = screen.getDisplayNearestPoint({ x: f.x + f.width / 2, y: f.y + f.height / 2 }).workArea;
      w = Math.min(w, v.width);
      h = Math.min(h, v.height);
      const x = f.x + Math.round((f.width - w) / 2);
      const y = Math.min(f.y, v.y + v.height - h); // no room below: it grows upwards
      this.setRoomFrame({ x, y, width: w, height: h });
    } else {
      if (Math.abs(f.width - w) <= 1 && Math.abs(f.height - h) <= 1) return now;
      this.setRoomFrame({ x: Math.round(f.x + f.width / 2 - w / 2), y: Math.round(f.y + f.height / 2 - h / 2), width: w, height: h });
    }
    const g = this.roomFrame();
    return { w: g.width, h: g.height };
  }

  // Resizing from an edge or corner the page's handles report ('n', 'se'...), following the mouse
  // until the page says it let go. A see-through frameless window has no resize border of its own.
  resizeRoomEdge({ edge, on }) {
    const rw = this.rw;
    clearInterval(rw.sizer);
    rw.sizer = null;
    if (!on || !/^(n|s|e|w|ne|nw|se|sw)$/.test(edge || '') || rw.growing) return null;
    if (rw.zoomed) this.setRoomZoomed(false);
    const p0 = screen.getCursorScreenPoint();
    const f0 = this.roomFrame();
    rw.sizer = setInterval(() => {
      if (!this.roomAlive || !rw.open) { clearInterval(rw.sizer); rw.sizer = null; return; }
      const p = screen.getCursorScreenPoint();
      const dx = p.x - p0.x;
      const dy = p.y - p0.y;
      const f = { ...f0 };
      if (edge.includes('e')) f.width = Math.max(ROOM_MIN.width, f0.width + dx);
      if (edge.includes('s')) f.height = Math.max(ROOM_MIN.height, f0.height + dy);
      if (edge.includes('w')) { f.width = Math.max(ROOM_MIN.width, f0.width - dx); f.x = f0.x + f0.width - f.width; }
      if (edge.includes('n')) { f.height = Math.max(ROOM_MIN.height, f0.height - dy); f.y = f0.y + f0.height - f.height; }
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
