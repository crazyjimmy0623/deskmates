// All Deskmates windows: the taskbar strip, the room and the island. Settings and the guild book open
// in a drawer, or in the island's card.
const { app, BrowserWindow, ipcMain, screen } = require('electron');
const { buildIcon } = require('./icon');
const path = require('path');
const { fileURLToPath } = require('url');

const PRELOAD = path.join(__dirname, '..', 'preload.js');
const page = (...p) => path.join(__dirname, '..', 'renderer', ...p);
const STRIP_HEIGHT = 380;
// The island's window: room for the widest card and its tallest page, top centre of the screen.
const ISLE = { width: 1080, height: 480 };
const DEBUG = !!process.env.DESKMATES_DEBUG;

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
    ipcMain.on('isle:room', () => this.ownIsland && this.toggleIslandRoom());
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
      this.placeRoom(); // room <-> island moves it between the corner and the notch
    } else {
      this.close('room');
      this.openStrip();
    }
    // One taskbar button: the island's, while it is there.
    if (this.room && !this.room.isDestroyed()) this.room.setSkipTaskbar(this.ownIsland);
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
    w.on('close', () => { if (this.strip === w || this.room === w || this.isle === w) app.quit(); });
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
    return !(this.fullscreen && this.store.settings.hideInFullscreen);
  }

  // Island mode: bring the room out under the notch, or put it away. Never takes focus (the island
  // calls this while you work elsewhere) and still hides in full screen. `seq`: the island numbers its
  // requests, so one that arrives late can't undo a newer one.
  toggleIslandRoom(open = !this.islandOpen, seq) {
    if (!this.island || !this.freshSeq(seq)) return;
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

  placeIsle() {
    if (!this.isle || this.isle.isDestroyed()) return;
    // The work area: under a taskbar docked at the top, not on it.
    const { workArea: area } = screen.getPrimaryDisplay();
    const width = Math.min(ISLE.width, area.width);
    this.isle.setBounds({ x: Math.round(area.x + (area.width - width) / 2), y: area.y, width, height: Math.min(ISLE.height, area.height) });
  }

  openIsle() {
    if (this.isle && !this.isle.isDestroyed()) return;
    const w = this.overlayWindow();
    this.isle = w;
    wireSafety(w, 'isle');
    wireDebug(w, 'isle');
    this.placeIsle();
    // Clicks pass through everywhere but the island, its card and the mates (the page flips this on hover).
    w.setIgnoreMouseEvents(true, { forward: true });
    w.loadFile(page('isle', 'index.html'));
    // Every load (a reload after a crash too) starts click-through, and hears whether the room is out.
    w.webContents.on('did-finish-load', () => {
      w.setIgnoreMouseEvents(true, { forward: true });
      w.webContents.send('isle', { roomOpen: !!this.islandOpen });
    });
    w.once('ready-to-show', () => { if (!(this.fullscreen && this.store.settings.hideInFullscreen)) w.showInactive(); });
    w.on('closed', () => { if (this.isle === w) this.isle = null; });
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
