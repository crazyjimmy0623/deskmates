'use strict';
// The room as an ordinary window on Windows (src/main/windows.js, cover.js): others can cover it, 房間 brings
// it to the front before it puts it away, it minimizes to the taskbar, and wholly covered it draws nothing.
// Electron, and Windows' own calls, are stand-ins here.
// Run with: node --test scripts/room-window.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const Module = require('module');

const DISPLAY = { id: 1, bounds: { x: 0, y: 0, width: 1920, height: 1080 }, workArea: { x: 0, y: 0, width: 1920, height: 1040 } };
let mouse = { x: 0, y: 0 };
// What Windows does with a window: only what the calls below ask for.
class BrowserWindow {
  constructor(opts) {
    Object.assign(this, { opts, shown: false, iconic: false, top: opts.alwaysOnTop, calls: [], sent: [], on_: {} });
    this.webContents = { on() {}, once() {}, send: (_c, m) => this.sent.push(m), isLoading: () => false, setWindowOpenHandler() {}, setBackgroundThrottling() {} };
  }
  on(k, f) { (this.on_[k] ??= []).push(f); }
  once(k, f) { this.on(k, f); }
  emit(k) { for (const f of this.on_[k] || []) f({ preventDefault() {} }); }
  isDestroyed() { return false; }
  isVisible() { return this.shown && !this.iconic; }
  isMinimized() { return this.iconic; }
  getBounds() { return { ...this.bounds }; }
  setBounds(b) { this.bounds = b; }
  setIgnoreMouseEvents() {}
  setVisibleOnAllWorkspaces() {}
  loadFile() {}
  showInactive() { this.calls.push('showInactive'); this.shown = true; if (this.iconic) { this.iconic = false; this.emit('restore'); } }
  hide() { this.calls.push('hide'); this.shown = false; }
  minimize() { this.calls.push('minimize'); this.iconic = true; this.emit('minimize'); }
  moveTop() { this.calls.push('moveTop'); }
  setAlwaysOnTop(on) { this.calls.push(on ? 'top' : 'ordinary'); this.top = on; }
}
const electron = {
  BrowserWindow, app: { on() {}, getPath: () => '/nowhere' }, ipcMain: { on() {} }, powerMonitor: { on() {}, off() {}, isOnBatteryPower: () => false },
  nativeImage: { createEmpty: () => ({ addRepresentation() {} }) },
  screen: { getCursorScreenPoint: () => mouse, getDisplayNearestPoint: () => DISPLAY, getAllDisplays: () => [DISPLAY], screenToDipRect: (_w, r) => r },
};
const load = Module._load;
Module._load = function (request, ...rest) { return request === 'electron' ? electron : load.call(this, request, ...rest); };
const cover = require('../src/main/cover');
const { Windows } = require('../src/main/windows');

// The island and the room as made for a save from before (alwaysOnTop: true in it).
function make(t) {
  t.mock.timers.enable({ apis: ['setTimeout', 'setInterval', 'Date'] });
  mouse = { x: 0, y: 0 };
  const w = Object.create(Windows.prototype);
  Object.assign(w, {
    store: { settings: { alwaysOnTop: true, hideInFullscreen: true, island: {} } }, fullscreen: false, isleReady: true, isleDisplayId: 1,
    rw: { open: false, growing: false, zoomed: false, minimized: false, closing: false, carrying: false, over: [], underFor: 0 },
    saveRoomFrame() {}, savedRoomFrame: () => ({ x: 400, y: 200, width: 800, height: 600 }), updateIsleCover() {},
  });
  w.isle = w.overlayWindow();
  w.isle.shown = true;
  w.openRoom();
  w.applyTop();
  const s = { w, isle: w.isle, room: w.room, others: [], away: false };
  t.mock.method(cover, 'over', () => s.others);
  t.mock.method(cover, 'elsewhere', () => s.away);
  // 房間, and what it did to the room's window.
  s.press = () => { w.room.calls.length = 0; w.toggleIslandRoom(); return w.room.calls.filter((c) => c !== 'moveTop'); };
  s.told = (key) => w.room.sent.filter((m) => m.win && key in m.win).at(-1)?.win[key];
  s.open = () => { s.press(); t.mock.timers.tick(1000); };
  return s;
}
const OVER = { x: 0, y: 0, width: 1920, height: 1040 }; // maximized

test('an ordinary window in the taskbar, whatever the save says; the island stays on top', (t) => {
  const { w, isle, room } = make(t);
  assert.deepEqual([room.opts.alwaysOnTop, room.opts.skipTaskbar, room.opts.title, !!room.opts.icon], [false, false, 'Deskmates', true]);
  assert.deepEqual([isle.opts.alwaysOnTop, room.top, isle.top], [true, false, true]);
  assert.deepEqual([room.isVisible()], [false], 'not in the taskbar till it is opened');
  w.toggleIslandRoom(true);
  room.calls.length = 0;
  w.reassertTop();
  assert.deepEqual(room.calls, [], 'the island is put back on top every few seconds, the room is not');
  assert.ok(isle.calls.includes('moveTop'));
});

test('房間: out, in front; covered, to the front first; in front, away', (t) => {
  const s = make(t);
  assert.deepEqual(s.press(), ['showInactive', 'top', 'ordinary']);
  t.mock.timers.tick(1000);
  s.others = [OVER];
  s.isle.sent.length = 0;
  t.mock.method(s.w, 'frontRoom', function () { Windows.prototype.frontRoom.call(this); s.others = []; this.lookOver(); });
  assert.deepEqual(s.press(), ['top', 'ordinary'], 'to the front, never focused');
  assert.equal(s.w.rw.open, true);
  assert.equal(s.told('show'), true, 'seen for a moment');
  s.press();
  assert.equal(s.w.rw.open, false);
  t.mock.timers.tick(600);
  assert.equal(s.room.shown, false, 'and out of the taskbar');
});

test('some of it showing counts as seen, a sliver at the edge does not', (t) => {
  const s = make(t);
  s.open();
  const f = s.w.rw.frame;
  s.others = [{ ...f, width: f.width / 2 }];
  assert.equal(s.w.lookOver(), false);
  s.others.push({ ...f, x: f.x + f.width / 2, width: f.width / 2 - 8 });
  assert.equal(s.w.lookOver(), true, 'two windows side by side');
  // Hanging down behind the taskbar: that part is not to be seen anyway.
  s.w.rw.frame = { ...f, y: 900 };
  s.others = [OVER];
  assert.equal(s.w.lookOver(), true);
});

test('called up and still under a window that stays on top: the next press puts it away', (t) => {
  const s = make(t);
  s.open();
  s.others = [OVER];
  s.press();
  assert.equal(s.w.rw.open, true);
  s.press();
  assert.equal(s.w.rw.open, false);
});

test('on another desktop: it comes to this one', (t) => {
  const s = make(t);
  s.open();
  s.away = true;
  assert.deepEqual(s.press(), ['hide', 'showInactive', 'top', 'ordinary']);
});

test('the yellow light: down to the taskbar, not gone; its button or 房間 brings it back', (t) => {
  const s = make(t);
  s.open();
  s.room.calls.length = 0;
  s.w.roomWin('min');
  s.w.refreshVisibility(); // another program came to the front meanwhile
  assert.deepEqual(s.room.calls, [], 'it fades first');
  t.mock.timers.tick(170);
  assert.deepEqual(s.room.calls, ['minimize']);
  s.w.refreshVisibility();
  s.w.setForegroundCover(true, false, 1, null);
  assert.deepEqual(s.room.calls, ['minimize'], 'nor put back or hidden by what others do');
  // Its taskbar button (Windows restores it).
  s.room.iconic = false;
  s.room.emit('restore');
  assert.deepEqual([s.w.rw.minimized, s.told('fade')], [false, 'in']);
  s.w.roomWin('min');
  t.mock.timers.tick(170);
  assert.deepEqual(s.press(), ['showInactive', 'top', 'ordinary']);
  assert.deepEqual([s.w.rw.open, s.w.rw.minimized, s.told('fade')], [true, false, 'in']);
});

test('Win+D: minimized by Windows, the page rests; put away from there, it is gone', (t) => {
  const s = make(t);
  s.open();
  s.room.minimize();
  assert.deepEqual([s.w.rw.minimized, s.told('fade')], [true, 'out']);
  s.w.refreshVisibility();
  assert.equal(s.room.iconic, true);
  s.w.toggleIslandRoom(false);
  assert.deepEqual([s.w.rw.open, s.room.shown], [false, false]);
});

test('a full-screen app only covers it: it stays, and 房間 still brings it out', (t) => {
  const s = make(t);
  s.open();
  s.room.calls.length = 0;
  s.w.setForegroundCover(true, false, 1, null);
  assert.deepEqual(s.room.calls, []);
  assert.equal(s.isle.shown, false, 'the island goes, as before');
  s.w.toggleIslandRoom(false);
  t.mock.timers.tick(600);
  assert.deepEqual(s.press(), ['showInactive', 'top', 'ordinary']);
});

test('someone in the air: the sheet is over everything, and an ordinary window again once they are down', (t) => {
  const s = make(t);
  s.open();
  s.w.carryTop(true);
  s.others = [OVER]; // (can't be: it is over them)
  assert.equal(s.w.lookOver(), false);
  s.w.applyTop(); // a setting changed meanwhile
  s.w.frontRoom();
  assert.equal(s.room.top, true);
  s.w.reassertTop();
  assert.deepEqual(s.room.calls.slice(-2), ['top', 'moveTop'], 'kept over the island too');
  s.w.carryTop(false);
  assert.equal(s.room.top, false);
  // Closed with them flying home: up till they are down, then gone.
  s.others = [];
  s.press();
  s.w.carryTop(true);
  t.mock.timers.tick(600);
  assert.deepEqual([s.room.top, s.room.shown], [true, true]);
  s.w.carryTop(false);
  assert.equal(s.room.shown, false);
});

test('wholly covered for a second the room stops drawing, uncovered it goes on at once', (t) => {
  const s = make(t);
  s.open();
  assert.equal(s.told('covered'), false);
  s.others = [OVER];
  t.mock.timers.tick(800);
  assert.equal(s.told('covered'), false);
  t.mock.timers.tick(400);
  assert.equal(s.told('covered'), true);
  s.others = [];
  t.mock.timers.tick(200);
  assert.equal(s.told('covered'), false);
});

test('the mouse on a window lying over the room is not on the room', (t) => {
  const s = make(t);
  s.open();
  const f = s.w.rw.frame;
  s.others = [{ ...f, width: 300 }, { x: 0, y: 0, width: 50, height: 50 }];
  mouse = { x: f.x + 400, y: f.y + 100 };
  t.mock.timers.tick(200);
  assert.equal(s.told('inside'), true);
  assert.deepEqual(s.told('over'), [{ x: f.x, y: f.y, w: 300, h: f.height }], 'the one beside it is left out');
  mouse = { x: f.x + 100, y: f.y + 100 };
  t.mock.timers.tick(200);
  assert.equal(s.told('inside'), false);
});

test('what counts as lying over it: ordinary windows of other programs in front', () => {
  const rect = (b, r) => [r.x, r.y, r.x + r.width, r.y + r.height].forEach((v, i) => b.writeInt32LE(v, i * 4));
  // Front to back; the room is 1.
  const list = [
    { id: 9, r: { x: 1, y: 1, width: 10, height: 10 } },
    { id: 8, hidden: true }, { id: 7, style: 0x80000 }, { id: 6, style: 0x20 }, { id: 5, pid: process.pid }, { id: 4, cloaked: 2 }, { id: 3, cls: 'XamlExplorerHostIslandWindow' },
    { id: 2, r: { x: -8, y: 5, width: 100, height: 50 }, frame: { x: 0, y: 5, width: 84, height: 42 } },
    { id: 1 }, { id: 11 },
  ];
  const at = (h) => list.find((x) => x.id === h);
  const n = {
    shown: (h) => !at(h).hidden, inFront: (h) => list[list.indexOf(at(h)) - 1]?.id || 0, pid: (h) => at(h).pid || 1, classOf: (h) => at(h).cls || 'App', style: (h) => at(h).style || 0x100,
    rect: (h, b) => { rect(b, at(h).r || { x: 0, y: 0, width: 500, height: 500 }); return true; },
    attr: (h, a, b) => { if (a === 14) b.writeInt32LE(at(h).cloaked || 0); else if (at(h).frame) rect(b, at(h).frame); else return 1; return 0; },
  };
  const win = { getNativeWindowHandle: () => { const b = Buffer.alloc(8); b.writeBigUInt64LE(1n); return b; } };
  assert.deepEqual(cover.over(win, n), [{ x: 0, y: 5, width: 84, height: 42 }, { x: 1, y: 1, width: 10, height: 10 }]);
  assert.equal(cover.elsewhere(win, n), false);
  // Win+D that leaves the room up: the desktop is in front of it.
  list.splice(0, list.length, { id: 12, cls: 'Progman', r: OVER }, { id: 1 });
  assert.equal(cover.hides(cover.over(win, n), { x: 400, y: 200, width: 800, height: 600 }), true);
  assert.deepEqual([cover.over(win, null), cover.elsewhere(win, null)], [[], false], 'where Windows can\'t be asked');
});

test('the page: a click or the mouse under another window is not on the room', () => {
  const src = require('fs').readFileSync(require('path').join(__dirname, '../src/renderer/room/window.js'), 'utf8').replace(/\r\n/g, '\n');
  const code = src.match(/  const under = [\s\S]*?\n  const inFrame = [\s\S]*?\n  };\n/)[0];
  const inFrame = new Function('rect', 'over', 'margin', `${code} return inFrame;`)({ x: 100, y: 100, w: 400, h: 300 }, [{ x: 0, y: 0, w: 200, h: 200 }], 28);
  assert.deepEqual([inFrame(150, 150, 0), inFrame(98, 150, 5), inFrame(300, 150, 0), inFrame(98, 250, 5), inFrame(98, 250, 0)], [false, false, true, true, false]);
});
