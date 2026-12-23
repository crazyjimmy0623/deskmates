// Runs Deskmates' room window (room.js + editor.js, with iso.js, sprites.js, catalog.js, glyphs.js, common.js)
// without a browser, through a list of scenes, and writes down everything the room canvas is told
// to do, where everyone stands, and what building says, so DeskArt's RoomEngine can be compared:
//   node tools/deskart/record-room.js <deskmates repo> <out dir>
// writes room-cases.json (the scenes, with every click resolved to a point) and room-js.txt. Then
//   deskart-check room <out dir>   runs the same scenes in Swift and compares.
// The page's DOM is stubbed: elements swallow whatever they are told. Time (Date.now), Math.random
// (a fixed sequence) and requestAnimationFrame are the harness's; frames step by a fixed dt.
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const [, , repo = '..', out = '/tmp/deskart-room'] = process.argv;
const src = (p) => fs.readFileSync(path.resolve(repo, p), 'utf8');
fs.mkdirSync(out, { recursive: true });

// ---- A canvas that writes down everything done to it (same lines as record-iso.js) -------------
let lines = [];
let nextCanvas = 0;
let nextGrad = 0;
const num = (v) => String(v);
const fnv = (bytes) => { let h = 0x811c9dc5; for (let i = 0; i < bytes.length; i++) { h ^= bytes[i]; h = Math.imul(h, 0x01000193) >>> 0; } return h.toString(16); };
class Grad {
  constructor() { this.id = nextGrad++; }
  addColorStop(o, c) { lines.push(`grad#${this.id} stop ${num(o)} ${c}`); }
}
const paintText = (v) => (v instanceof Grad ? `grad#${v.id}` : String(v));
class Ctx {
  constructor(canvas) {
    this.canvas = canvas;
    this.t = { a: 1, b: 0, c: 0, d: 1, e: 0, f: 0 };
    this.stack = [];
    this.state = { fillStyle: '#000000', strokeStyle: '#000000', lineWidth: 1, globalAlpha: 1, globalCompositeOperation: 'source-over', filter: 'none', imageSmoothingEnabled: true, shadowColor: 'rgba(0, 0, 0, 0)', shadowBlur: 0, font: '10px sans-serif', textBaseline: 'alphabetic' };
    this.pixels = null;
  }
  L(s) { lines.push(`#${this.canvas.id} ${s}`); }
  save() { this.stack.push({ ...this.t }); this.L('save'); }
  restore() { const s = this.stack.pop(); if (s) this.t = s; this.L('restore'); }
  translate(x, y) { const t = this.t; t.e += t.a * x + t.c * y; t.f += t.b * x + t.d * y; this.L(`translate ${num(x)} ${num(y)}`); }
  scale(x, y) { const t = this.t; t.a *= x; t.b *= x; t.c *= y; t.d *= y; this.L(`scale ${num(x)} ${num(y)}`); }
  setTransform(a, b, c, d, e, f) {
    if (typeof a === 'object') ({ a, b, c, d, e, f } = a);
    this.t = { a, b, c, d, e, f };
    this.L(`setTransform ${[a, b, c, d, e, f].map(num).join(' ')}`);
  }
  getTransform() { return { ...this.t }; }
  fillRect(x, y, w, h) { this.L(`fillRect ${[x, y, w, h].map(num).join(' ')}`); }
  clearRect(x, y, w, h) { this.L(`clearRect ${[x, y, w, h].map(num).join(' ')}`); }
  drawImage(src, ...args) { this.L(`drawImage #${(src.canvas || src).id} ${args.map(num).join(' ')}`); }
  createLinearGradient(...a) { const g = new Grad(); this.L(`grad#${g.id} linear ${a.map(num).join(' ')}`); return g; }
  createRadialGradient(...a) { const g = new Grad(); this.L(`grad#${g.id} radial ${a.map(num).join(' ')}`); return g; }
  beginPath() { this.L('beginPath'); }
  ellipse(...a) { this.L(`ellipse ${a.map(num).join(' ')}`); }
  moveTo(x, y) { this.L(`moveTo ${num(x)} ${num(y)}`); }
  lineTo(x, y) { this.L(`lineTo ${num(x)} ${num(y)}`); }
  closePath() { this.L('closePath'); }
  fill() { this.L('fill'); }
  stroke() { this.L('stroke'); }
  setLineDash(a) { this.L(`setLineDash ${a.map(num).join(' ')}`); }
  // Text has no real metrics here: 0.6 of the font's px size per UTF-16 unit (the Swift recorder does the same).
  measureText(t) { this.L(`measureText ${t}`); const m = /([0-9.]+)px/.exec(this.state.font); return { width: t.length * (m ? Number(m[1]) : 10) * 0.6 }; }
  fillText(t, x, y) { this.L(`fillText ${t} ${num(x)} ${num(y)}`); }
  createImageData(w, h) { return { width: w, height: h, data: new Uint8ClampedArray(w * h * 4) }; }
  putImageData(img, dx, dy) {
    if (dx === 0 && dy === 0 && img.width === this.canvas.width && img.height === this.canvas.height) this.pixels = img;
    this.L(`put ${img.width} ${img.height} ${dx} ${dy} ${fnv(img.data)}`);
  }
  getImageData(x, y, w, h) {
    this.L(`get ${x} ${y} ${w} ${h}`);
    if (x === 0 && y === 0 && w === this.canvas.width && h === this.canvas.height && this.pixels) return this.pixels;
    return this.createImageData(w, h);
  }
}
for (const k of ['fillStyle', 'strokeStyle', 'lineWidth', 'globalAlpha', 'globalCompositeOperation', 'filter', 'imageSmoothingEnabled', 'shadowColor', 'shadowBlur', 'font', 'textBaseline']) {
  Object.defineProperty(Ctx.prototype, k, {
    get() { return this.state[k]; },
    set(v) { this.state[k] = v; this.L(`set ${k} ${k === 'fillStyle' || k === 'strokeStyle' ? paintText(v) : String(v)}`); },
  });
}
class RecCanvas {
  constructor(w, h) { this.width = w; this.height = h; this.id = nextCanvas++; lines.push(`new #${this.id} ${w} ${h}`); this.ctx = new Ctx(this); this.listeners = {}; this.style = stub(); }
  getContext() { return this.ctx; }
  toDataURL() { lastData = this; return 'data:image/png;base64,AAAA'; }
  addEventListener(type, fn) { (this.listeners[type] ||= []).push(fn); }
  dispatchEvent(e) { for (const fn of this.listeners[e.type] || []) fn(e); return true; }
  getBoundingClientRect() { const DPR = 2; return { left: 0, top: 0, width: this.width / DPR, height: this.height / DPR }; }
}
let lastData = null;

// An element that takes anything: properties it is given stick, everything else is another stub.
function stub() {
  const store = {};
  const fn = function () {};
  return new Proxy(fn, {
    get(t, k) {
      if (k in store) return store[k];
      if (k === 'then') return undefined;
      if (k === Symbol.toPrimitive) return () => '';
      if (k === Symbol.iterator) return function* () {};
      return stub();
    },
    set(t, k, v) { store[k] = v; return true; },
    apply() { return stub(); },
  });
}

// ---- The page, once per scene ------------------------------------------------------------------
function page() {
  const elements = {};
  const raf = [];
  const timers = new Map();
  const intervals = new Map();
  let nextTimer = 1;
  const io = []; // what the page sent to Deskmates' main process
  const clock = { now: 0 };
  let seed = 1;
  const g = {
    devicePixelRatio: 2, console,
    screen: { availWidth: 1440, availHeight: 900 },
    OffscreenCanvas: RecCanvas,
    requestAnimationFrame: (fn) => { raf.push(fn); return raf.length; },
    performance: { now: () => clock.now },
    setTimeout: (fn) => { const id = nextTimer++; timers.set(id, fn); return id; },
    clearTimeout: (id) => { timers.delete(id); },
    // On the harness's clock: fired as frames move it on (a blueprint going up, editor.js assemble).
    setInterval: (fn, ms) => { const id = nextTimer++; intervals.set(id, { fn, ms, next: clock.now + ms }); return id; },
    clearInterval: (id) => { intervals.delete(id); },
    matchMedia: () => stub(),
    addEventListener() {},
    MouseEvent: class { constructor(type, init = {}) { Object.assign(this, init); this.type = type; } preventDefault() {} },
    desk: {
      invoke: (ch, arg) => { if (ch === 'coins:spend') io.push(`spend ${arg}`); if (ch === 'room:set') io.push(`save ${JSON.stringify(arg)}`); return new Promise(() => {}); },
      send() {}, on() {},
    },
    Drawer: { create: () => ({ el: stub(), current: null, open() {}, close() {}, toggle() {}, contains: () => false }), widthBeside: () => 0 },
    Icons: { svg: () => '', fill() {} },
    Pixels: stub(),
    document: {
      getElementById: (id) => {
        if (id === 'room') return (elements.room ||= new RecCanvas(300, 150));
        return (elements[id] ||= stub());
      },
      createElement: (tag) => (tag === 'canvas' ? new RecCanvas(300, 150) : stub()),
      querySelectorAll: () => [],
      addEventListener() {},
      elementFromPoint: () => null,
    },
  };
  g.window = g;
  g.self = g;
  const ctx = vm.createContext(g);
  // The pictures, read the Node way (art.js in a page reads them with a request).
  ctx.Art = require(path.resolve(repo, 'src/shared/art.js'));
  vm.runInContext('Math.random = () => { __seed.v = (__seed.v * 16807) % 2147483647; return __seed.v / 2147483647; }; Date.now = () => __clock.now;', Object.assign(ctx, { __seed: { v: 1 }, __clock: clock }));
  for (const f of ['src/shared/catalog.js', 'src/shared/words.js', 'src/shared/sprites.js', 'src/shared/iso.js', 'src/renderer/glyphs.js', 'src/renderer/common.js', 'src/renderer/room/room.js', 'src/renderer/room/editor.js']) {
    vm.runInContext(src(f), ctx, { filename: f });
  }
  return {
    ctx, clock, io, elements,
    seed: (s) => { ctx.__seed.v = s; },
    flushFrame: () => { const q = raf.splice(0); for (const fn of q) if (fn.name !== 'tick') fn(performance.now()); },
    flushTimers: () => { const q = [...timers.values()]; timers.clear(); for (const fn of q) fn(); },
    fireIntervals: () => {
      for (const [id, iv] of [...intervals]) {
        while (intervals.has(id) && iv.next <= clock.now) { iv.next += iv.ms; iv.fn(); }
      }
    },
  };
}

// ---- What is compared ------------------------------------------------------------------------
// Canvas ids and gradient ids depend on what else the page drew before, so the lines are rewritten
// without them: a gradient by what it is, a canvas drawn from by a running hash of everything done to it so far. Only the room canvas's own lines
// (while logging) and the harness's lines come out; the room canvas itself, drawn from (the light map
// and the bloom read it), is "@main". deskart-check room does the same in Swift.
function makeCanon() {
  const hash = new Map();
  const grads = new Map();
  const outp = [];
  let main = null;
  let logging = false;
  const fnvS = (s) => fnv(Buffer.from(s, 'utf8'));
  const feed = (L) => {
    if (L.startsWith('new #')) { hash.set(L.split(' ')[1].slice(1), fnvS('new')); return; }
    if (L.startsWith('grad#')) {
      const sp = L.indexOf(' ');
      const rest = L.slice(sp + 1);
      if (rest.startsWith('stop ')) grads.set(L.slice(5, sp), `${grads.get(L.slice(5, sp))}|${rest.slice(5)}`);
      return;
    }
    if (L.startsWith('#')) {
      const sp = L.indexOf(' ');
      const id = L.slice(1, sp);
      let op = L.slice(sp + 1);
      if (op.startsWith('grad#')) { const s2 = op.indexOf(' '); grads.set(op.slice(5, s2), op.slice(s2 + 1)); return; }
      if (op.startsWith('get ')) return;
      const m = /^set (fillStyle|strokeStyle) grad#(\d+)$/.exec(op);
      if (m) op = `set ${m[1]} {${grads.get(m[2])}}`;
      if (op.startsWith('drawImage #')) { const parts = op.split(' '); const from = parts[1].slice(1); parts[1] = from === main ? '@main' : `@${hash.get(from)}`; op = parts.join(' '); }
      hash.set(id, fnvS(`${hash.get(id)}\n${op}`));
      if (id === main && logging) outp.push(op);
      return;
    }
    if (L.startsWith('@main ')) { main = L.slice(6); return; }
    if (L === '@log on') { logging = true; return; }
    if (L === '@log off') { logging = false; return; }
    if (L.startsWith('icon ') && L.includes(' #')) { const parts = L.split(' '); parts[2] = `@${hash.get(parts[2].slice(1))}`; outp.push(parts.join(' ')); return; }
    outp.push(L);
  };
  return { feed, out: outp };
}

// ---- The scenes ------------------------------------------------------------------------------
const Iso = require(path.resolve(repo, 'src/shared/iso.js'));
const T0 = 1700000000000;

function shopRoom() { return Iso.blueprintRoom('shop', 10); }
const actor = (o) => ({ kind: 'ai', name: o.id, state: 'idle', station: null, skin: 'office', accessory: null, hue: null, label: '', icon: '', helpers: 0, say: null, ...o });
const user = actor({ id: 'user', kind: 'user', name: '吉米', skin: 'commander', hue: 35 });
const ai = actor({ id: 'claude:a1', name: 'Deskmates', state: 'work', station: 'code', skin: 'knight', hue: 200, label: 'Edit · x.swift', icon: '💻', helpers: 2 });
const res = actor({ id: 'resident:r1', kind: 'resident', name: '小貓', state: 'sleep', skin: 'cat', accessory: 'scarf' });
// Everything the blueprints need (so one can be put up), a few more pieces, and the 10x10 plot (not 12x12).
const OWNED = [...new Set([...Object.keys(Iso.BLUEPRINTS).flatMap((id) => Iso.needsOf(Iso.generateRoom(id))), 'obj:plant', 'obj:poster', 'land:10'])]
  .filter((k) => k !== 'land:12');

const scenes = [
  {
    name: 'window-half-steps', room: Iso.starterRoom(), limit: { w: 230, h: 500 },
    settings: { timeOfDay: 'day', weather: 'clear' }, progress: { coins: 0, owned: [] }, seed: 31,
    steps: [290, 380, 460, 520, 630].map(w => ({ fit: { w, h: 800 } })),
  },
  {
    name: 'shop-three', room: shopRoom(), limit: { w: 560, h: 320 }, settings: { timeOfDay: 'night', weather: 'clear' },
    progress: { coins: 200, owned: OWNED }, seed: 7,
    steps: [
      { sync: [user, ai, res] },
      { run: 120, dt: 0.05, every: 30 },
      { sync: [user, { ...ai, state: 'wait', label: 'Bash' }, res] },
      { run: 60, dt: 0.05, every: 30 },
      { talk: { id: 'user', target: 'claude:a1', duration: 3000 } },
      { run: 60, dt: 0.05, every: 30 },
      { sync: [user, { ...ai, state: 'think', helpers: 0 }, { ...res, state: 'idle' }] },
      { run: 200, dt: 0.1, every: 100 },
      { sync: [user, { ...ai, state: 'leaving', helpers: 0 }, res] },
      { run: 100, dt: 0.1, every: 50 },
      { sync: [user, res] },
      { run: 2, dt: 0.05, every: 1 },
    ],
  },
  {
    name: 'build', room: shopRoom(), limit: { w: 560, h: 320 }, settings: { timeOfDay: 'day', weather: 'rain' },
    progress: { coins: 40, owned: OWNED }, seed: 3,
    steps: [
      { sync: [{ ...user, say: { text: '蓋房子囉', until: T0 + 60000 } }] },
      { run: 4, dt: 0.05, every: 2 },
      { build: { op: 'edit', on: true } },
      { build: { op: 'pick', type: 'plant' } },
      { build: { op: 'hover', at: { free: 'plant', nth: 0 } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'flip' } },
      { build: { op: 'hover', at: { free: 'plant', nth: 0, flip: true } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'click', at: { free: 'plant', nth: 0, flip: true } } },
      { build: { op: 'pick', type: 'desk' } },
      { build: { op: 'click', at: { free: 'desk', nth: 3 } } },
      { build: { op: 'click', at: { obj: 'chair' }, button: 2 } },
      { build: { op: 'click', at: { obj: 'chair' } } },
      { build: { op: 'hover', at: { free: 'chair', nth: 1 } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'click', at: { free: 'chair', nth: 1 } } },
      { build: { op: 'hover', at: { obj: 'plant' } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'click', at: { obj: 'plant' }, button: 2 } },
      { build: { op: 'erase', on: true } },
      { build: { op: 'hover', at: { obj: 'bookshelf' } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'click', at: { obj: 'bookshelf' } } },
      { build: { op: 'hover', at: { pickAt: 'block' } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'click', at: { pickAt: 'block' } } },
      { build: { op: 'hover', at: { pickAt: 'stair' } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'click', at: { pickAt: 'stair' } } },
      { build: { op: 'leave' } },
      { build: { op: 'erase', on: false } },
      { build: { op: 'pick', type: 'poster' } },
      { build: { op: 'hover', at: { free: 'poster', nth: 2 } } },
      { run: 1, dt: 0.05, every: 1 },
      { coins: 1 },
      { build: { op: 'pick', type: 'plant' } },
      { build: { op: 'click', at: { free: 'plant', nth: 4 } } },
      { build: { op: 'plan', id: 'cabin', dry: true } },
      { coins: 900 },
      { build: { op: 'plan', id: 'cabin', pay: 1 } },
      { build: { op: 'plan', id: 'cabin', pay: 'bill' } },
      { run: 2, dt: 0.05, every: 1 },
      { build: { op: 'edit', on: false } },
      { fit: { w: 900, h: 700 } },
      { run: 1, dt: 0.05, every: 1 },
      { icons: ['obj:desk', 'obj:lamp', 'block:grass', 'block:water', 'floor:wood', 'wall:brick', 'land:8', 'land:12', 'bp:shop', 'bp:lake', 'obj:nope'] },
    ],
  },
  {
    // Walls one tile edge at a time, ground dug and laid, a blueprint put up on the ground there is.
    name: 'walls', room: Iso.starterRoom(), limit: { w: 560, h: 420 }, settings: { timeOfDay: 'day', weather: 'clear' },
    progress: { coins: 120, owned: OWNED.filter((k) => k !== 'land:10').concat(['wall:mint']) }, seed: 5,
    steps: [
      { build: { op: 'edit', on: true } },
      { build: { op: 'shelf', id: 'wall' } },
      { build: { op: 'hover', at: { edge: 3 } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'click', at: { edge: 3 } } },
      { build: { op: 'paint', key: 'wall', id: 'nope' } },
      { build: { op: 'paint', key: 'wall', id: 'brick' } },
      { build: { op: 'hover', at: { edge: 3 } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'click', at: { edge: 3 } } },
      { build: { op: 'click', at: { edge: 9 } } },
      { build: { op: 'hover', at: { edge: 3 } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'paint', key: 'wall', id: 'mint' } },
      { build: { op: 'click', at: { edge: 3 } } },
      { build: { op: 'click', at: { edge: 3 } } },
      { build: { op: 'hover', at: { edge: 3 } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'click', at: { edge: 3 } } },
      { build: { op: 'paint', key: 'floor', id: 'wood' } },
      { build: { op: 'hover', at: { edge: 3 } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'block', kind: 'block', id: 'grass' } },
      { build: { op: 'hover', at: { blockAt: [7, 5, 'right'] } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'click', at: { blockAt: [7, 5, 'right'] } } },
      { build: { op: 'click', at: { bare: [10, 3] } } },
      { build: { op: 'click', at: { bare: [-1, 2] } } },
      { build: { op: 'erase', on: true } },
      { build: { op: 'hover', at: { blockAt: [4, 4] } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'click', at: { blockAt: [4, 4] } } },
      { build: { op: 'click', at: { blockAt: [11, 3] } } },
      { build: { op: 'erase', on: false } },
      { build: { op: 'plan', id: 'shop', dry: true } },
      { coins: 900 },
      { build: { op: 'plan', id: 'shop', pay: 'bill' } },
      { run: 2, dt: 0.05, every: 1 },
      { build: { op: 'edit', on: false } },
      { run: 1, dt: 0.05, every: 1 },
    ],
  },
  {
    // Railings put up by hand, floors painted a tile (or with Shift a storey) at a time, the stairs'
    // green spots, and the shadow, lines and level of a block held up in the air.
    name: 'rails', room: Iso.starterRoom(), limit: { w: 560, h: 420 }, settings: { timeOfDay: 'day', weather: 'clear' },
    progress: { coins: 120, owned: OWNED.concat(['floor:marble']) }, seed: 9,
    steps: [
      { build: { op: 'edit', on: true } },
      { build: { op: 'shelf', id: 'wall' } },
      { build: { op: 'paint', key: 'wall', id: 'rail' } },
      { build: { op: 'hover', at: { edge: 3 } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'click', at: { edge: 3 } } },
      { build: { op: 'hover', at: { edge: 3 } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'click', at: { edge: 5 } } },
      { build: { op: 'click', at: { edge: 3 } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'paint', key: 'floor', id: 'marble' } },
      { build: { op: 'hover', at: { blockAt: [4, 4, 'top'] } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'click', at: { blockAt: [4, 4, 'top'] } } },
      { build: { op: 'click', at: { blockAt: [3, 5, 'top'] } } },
      { build: { op: 'hover', at: { blockAt: [2, 3, 'top'] }, shift: true } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'paint', key: 'floor', id: 'wood' } },
      { build: { op: 'click', at: { blockAt: [2, 3, 'top'] }, shift: true } },
      { build: { op: 'paint', key: 'floor', id: 'marble' } },
      { build: { op: 'click', at: { blockAt: [2, 3, 'top'] }, shift: true } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'block', kind: 'block', id: 'grass' } },
      { build: { op: 'hover', at: { blockAt: [4, 4, 'top'] } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'click', at: { blockAt: [4, 4, 'top'] } } },
      { build: { op: 'hover', at: { blockAt: [4, 4, 'top'] } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'block', kind: 'block', id: 'deck' } },
      { build: { op: 'hover', at: { blockAt: [4, 4, 'top'] } } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'block', kind: 'stairs', id: 'stairs' } },
      { build: { op: 'leave' } },
      { run: 2, dt: 0.05, every: 1 },
      { build: { op: 'block', kind: 'spiral', id: 'spiral' } },
      { run: 1, dt: 0.05, every: 1 },
      { build: { op: 'edit', on: false } },
      { run: 1, dt: 0.05, every: 1 },
      { icons: ['wall:rail', 'block:stairs', 'block:spiral', 'block:room', 'block:loft'] },
    ],
  },
  {
    name: 'starter-noon', room: Iso.starterRoom(), limit: { w: 400, h: 400 }, settings: { timeOfDay: 'dusk', weather: 'snow' },
    progress: { coins: 0, owned: [] }, seed: 11,
    steps: [
      { sync: [user, { ...ai, helpers: 3, state: 'done' }] },
      { run: 80, dt: 0.05, every: 40 },
    ],
  },
  // The skies from the recruit machine: the aurora behind the house by day, fireflies at night.
  {
    name: 'starter-aurora', room: Iso.starterRoom(), limit: { w: 400, h: 400 }, settings: { timeOfDay: 'day', weather: 'aurora' },
    progress: { coins: 0, owned: ['sky:aurora'] }, seed: 13,
    steps: [
      { sync: [user, ai] },
      { run: 60, dt: 0.05, every: 20 },
      { icons: ['sky:aurora', 'sky:fireflies', 'sky:fireworks', 'sky:fullmoon', 'sky:bats', 'sky:meteors', 'sky:lanterns', 'sky:milkyway', 'sky:ufo'] },
    ],
  },
  // The festival skies: fireworks and the full moon behind the house, bats over it.
  {
    name: 'starter-fireworks', room: Iso.starterRoom(), limit: { w: 400, h: 400 }, settings: { timeOfDay: 'night', weather: 'fireworks' },
    progress: { coins: 0, owned: ['sky:fireworks'] }, seed: 19,
    steps: [{ sync: [user, ai] }, { run: 80, dt: 0.05, every: 20 }],
  },
  {
    name: 'starter-fullmoon', room: Iso.starterRoom(), limit: { w: 400, h: 400 }, settings: { timeOfDay: 'day', weather: 'fullmoon' },
    progress: { coins: 0, owned: ['sky:fullmoon'] }, seed: 23,
    steps: [{ sync: [user, ai] }, { run: 40, dt: 0.05, every: 20 }],
  },
  {
    name: 'starter-bats', room: Iso.starterRoom(), limit: { w: 400, h: 400 }, settings: { timeOfDay: 'night', weather: 'bats' },
    progress: { coins: 0, owned: ['sky:bats'] }, seed: 29,
    steps: [{ sync: [user, ai] }, { run: 60, dt: 0.05, every: 20 }],
  },
  {
    // A UFO (an AI compacted its context) all the way over and gone, over the orbs and under the editor's ghost.
    name: 'shop-ufo', room: shopRoom(), limit: { w: 560, h: 320 }, settings: { timeOfDay: 'night', weather: 'clear' },
    progress: { coins: 0, owned: [] }, seed: 37,
    steps: [
      { sync: [user, ai] },
      { run: 3, dt: 0.05, every: 1 },
      { ufo: true },
      { run: 126, dt: 0.05, every: 7 },
      { ufo: true },
      { build: { op: 'edit', on: true } },
      { run: 8, dt: 0.05, every: 4 },
    ],
  },
  {
    name: 'shop-fireflies', room: shopRoom(), limit: { w: 560, h: 320 }, settings: { timeOfDay: 'night', weather: 'fireflies' },
    progress: { coins: 0, owned: ['sky:fireflies'] }, seed: 17,
    steps: [
      { sync: [user, ai] },
      { run: 60, dt: 0.05, every: 20 },
    ],
  },
];

const outLines = [];
const resolved = [];
for (const sc of scenes) {
  lines = [];
  nextCanvas = 0;
  nextGrad = 0;
  const P = page();
  const { ctx, clock } = P;
  P.seed(sc.seed);
  clock.now = T0;
  const S = ctx.RoomApp.state;
  S.settings = { ...sc.settings };
  S.progress = { coins: sc.progress.coins, owned: [...sc.progress.owned] };
  S.islandLimit = sc.limit;
  const roomJSON = JSON.stringify(sc.room);
  S.room = ctx.Iso.migrate(JSON.parse(roomJSON));
  ctx.layout();
  const canvas = P.elements.room;
  const canon = makeCanon();
  const drain = () => { for (const L of lines) canon.feed(L); lines = []; };
  lines.push(`@main ${canvas.id}`);
  lines.push(`fit ${ctx.RoomApp.Z()} ${canvas.width} ${canvas.height}`);
  const steps = [];
  const log = (s) => lines.push(s);
  const pos = () => {
    for (const v of S.views.values()) {
      log(`pos ${v.id} ${v.x} ${v.y} ${v.z} cell ${v.cell} spot ${v.spot} at ${v.atStation} face ${v.facing} drop ${v.drop} path ${v.path.map((c) => c.id).join(',')} talk ${!!v.talking} gone ${!!v.gone}`);
    }
  };
  const afterStep = () => {
    P.flushFrame();
    P.flushTimers();
    for (const s of P.io.splice(0)) log(s);
  };
  // A point on the picture (0..1) over a tile, an object, or a block's top.
  // A point on the picture (0..1): the nth tile (or wall spot) a piece can go, an object (as the
  // editor's objectAt finds it), or what erase would pick (a block, a step). Found by scanning the picture.
  const pointOf = (at) => {
    const I = ctx.Iso;
    const room = S.room;
    const z = ctx.RoomApp.Z();
    const seen = [];
    for (let py = 2; py < canvas.height / z; py += 3) {
      for (let px = 2; px < canvas.width / z; px += 3) {
        const fx = (px * z) / canvas.width;
        const fy = (py * z) / canvas.height;
        // The point as the editor will see it.
        const p = { x: (fx * (canvas.width / 2)) * 2 / z, y: (fy * (canvas.height / 2)) * 2 / z };
        if (at.free) {
          const def = I.OBJECTS[at.free];
          const w = def.wall ? I.wallAt(room, p.x, p.y) : null;
          const t = def.wall ? w : I.tileAt(room, p.x, p.y, { water: !!def.onWater });
          if (!t) continue;
          const flip = def.wall ? w.flip : !!at.flip;
          if (!I.canPlace(room, at.free, t.x, t.y, flip, t.f)) continue;
          const k = `${t.x},${t.y},${t.f},${flip}`;
          if (!seen.includes(k)) seen.push(k);
          if (seen.length - 1 === at.nth && seen.at(-1) === k) return { x: fx, y: fy };
        } else if (at.obj) {
          const w = I.wallAt(room, p.x, p.y);
          const t = I.tileAt(room, p.x, p.y, { water: true });
          let found = -1;
          room.objects.forEach((o, i) => {
            const def = I.OBJECTS[o.type];
            if (!def || (o.f || 0) !== (def.wall ? w?.f : t?.f)) return;
            if (def.wall) return;
            const f = I.footprint(o);
            if (t && t.x >= f.x && t.x < f.x + f.w && t.y >= f.y && t.y < f.y + f.d && (found < 0 || !def.flat)) found = i;
          });
          if (found >= 0 && room.objects[found].type === at.obj) return { x: fx, y: fy };
        } else if (at.edge !== undefined) {
          const e = I.edgeAt(room, p.x, p.y);
          if (!e) continue;
          const k = `${e.plane},${e.at},${e.u},${e.f}`;
          if (!seen.includes(k)) seen.push(k);
          if (seen.length - 1 === at.edge && seen.at(-1) === k) return { x: fx, y: fy };
        } else if (at.bare) {
          if (I.pickBlock(room, p.x, p.y)) continue;
          const g = I.pick(room, p.x, p.y, 0);
          if (g.x === at.bare[0] && g.y === at.bare[1]) return { x: fx, y: fy };
        } else if (at.blockAt) {
          const d = I.pickAt(room, p.x, p.y, () => ({ frame: 0, active: false, now: clock.now, hour: 14, meeting: false }));
          if (d?.block && d.block.x === at.blockAt[0] && d.block.y === at.blockAt[1] && (!at.blockAt[2] || d.block.face === at.blockAt[2])) return { x: fx, y: fy };
        } else if (at.pickAt) {
          const d = I.pickAt(room, p.x, p.y, () => ({ frame: 0, active: false, now: clock.now, hour: 14, meeting: false }));
          if (d && d[at.pickAt]) return { x: fx, y: fy };
        }
      }
    }
    throw new Error(`no point for ${JSON.stringify(at)}`);
  };
  let frame = 0;
  for (const st0 of sc.steps) {
    const st = JSON.parse(JSON.stringify(st0));
    if (st.sync) {
      log(`sync ${st.sync.map((a) => a.id).join(',')}`);
      ctx.syncActors(st.sync);
    } else if (st.run) {
      for (let i = 0; i < st.run; i++) {
        clock.now += st.dt * 1000;
        P.fireIntervals();
        for (const v of S.views.values()) ctx.updateView(v, st.dt, clock.now);
        const show = i % st.every === 0;
        log(`frame ${frame++} ${clock.now}`);
        pos();
        if (show) log('@log on');
        ctx.draw(clock.now);
        if (show) log('@log off');
        drain();
      }
    } else if (st.talk) {
      log(`talk ${st.talk.id}`);
      ctx.onFx({ type: 'talk', actorId: st.talk.id, targetId: st.talk.target, duration: st.talk.duration });
    } else if (st.ufo) {
      log('ufo');
      ctx.onFx({ type: 'ufo' });
    } else if (st.coins !== undefined) {
      S.progress.coins = st.coins;
      log(`coins ${st.coins}`);
    } else if (st.fit) {
      S.islandLimit = st.fit;
      ctx.layout();
      log(`fit ${ctx.RoomApp.Z()} ${canvas.width} ${canvas.height}`);
    } else if (st.build) {
      const b = st.build;
      if (b.at) Object.assign(b, pointOf(b.at));
      if (b.pay === 'bill') b.pay = ctx.__islandBuild({ op: 'state' }).house.plans.find((q) => q.id === b.id).pay;
      const op = { op: b.op, on: !!b.on, type: b.type || '', x: b.x || 0, y: b.y || 0, button: b.button === 2 ? 2 : 0, n: b.n || 0, id: b.id || '', pay: Number.isFinite(b.pay) ? b.pay : null, dry: !!b.dry, key: b.key || '', kind: b.kind || '', shift: !!b.shift };
      log(`build ${b.op}`);
      ctx.__islandBuild(op);
    } else if (st.icons) {
      for (const id of st.icons) {
        lastData = null;
        let r = null;
        try { r = ctx.__islandIcon(id); } catch { r = null; } // an unknown piece throws in iso.js; nothing to show
        log(r ? `icon ${id} #${lastData.id} ${lastData.width} ${lastData.height}` : `icon ${id} null`);
      }
    }
    afterStep();
    if (st.build) { log(`state ${JSON.stringify(ctx.__islandBuild({ op: 'state' }))}`); afterStep(); }
    log(`coins ${S.progress.coins}`);
    steps.push(st);
    drain();
  }
  resolved.push({ name: sc.name, room: roomJSON, limit: sc.limit, settings: sc.settings, progress: sc.progress, seed: sc.seed, t0: T0, steps });
  drain();
  outLines.push(`# scene ${sc.name}`, ...canon.out);
}
fs.writeFileSync(path.join(out, 'room-cases.json'), JSON.stringify({ scenes: resolved }));
fs.writeFileSync(path.join(out, 'room-js.txt'), `${outLines.join('\n')}\n`);
console.log(`${resolved.length} scenes, ${outLines.length} lines -> ${out}`);
