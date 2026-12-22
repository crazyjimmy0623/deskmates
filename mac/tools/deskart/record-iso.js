// Records every canvas call Deskmates' iso.js makes for a list of rooms and sprites, so the Swift
// port (DeskArt Iso*.swift) can be compared with it line by line:
//   node tools/deskart/record-iso.js <deskmates repo> <out dir>
// writes cases.json (what to draw) and iso-js.txt (what JavaScript did). Then
//   deskart-check iso <out dir>   writes iso-swift.txt and reports the first differences.
// Each case loads iso.js afresh (empty sprite cache), so a case only depends on itself. Canvases get
// ids in the order they are made; image data is logged as an FNV-1a hash of its bytes.
const fs = require('fs');
const path = require('path');

const [, , repo = '..', out = '/tmp/deskart-iso'] = process.argv;
const isoPath = path.resolve(repo, 'src/shared/iso.js');
require(path.resolve(repo, 'src/shared/sprites.js'));
fs.mkdirSync(out, { recursive: true });

// ---- A canvas that writes down everything done to it -----------------------------------------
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
    this.state = { fillStyle: '#000000', strokeStyle: '#000000', lineWidth: 1, globalAlpha: 1, globalCompositeOperation: 'source-over', filter: 'none', imageSmoothingEnabled: true };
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
  drawImage(src, ...args) { this.L(`drawImage #${(src.canvas || src).id} ${args.map(num).join(' ')}`); }
  createLinearGradient(...a) { const g = new Grad(); this.L(`grad#${g.id} linear ${a.map(num).join(' ')}`); return g; }
  createRadialGradient(...a) { const g = new Grad(); this.L(`grad#${g.id} radial ${a.map(num).join(' ')}`); return g; }
  beginPath() { this.L('beginPath'); }
  ellipse(...a) { this.L(`ellipse ${a.map(num).join(' ')}`); }
  stroke() { this.L('stroke'); }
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
for (const k of ['fillStyle', 'strokeStyle', 'lineWidth', 'globalAlpha', 'globalCompositeOperation', 'filter', 'imageSmoothingEnabled']) {
  Object.defineProperty(Ctx.prototype, k, {
    get() { return this.state[k]; },
    set(v) { this.state[k] = v; this.L(`set ${k} ${k === 'fillStyle' || k === 'strokeStyle' ? paintText(v) : String(v)}`); },
  });
}
global.OffscreenCanvas = class {
  constructor(w, h) { this.width = w; this.height = h; this.id = nextCanvas++; lines.push(`new #${this.id} ${w} ${h}`); this.ctx = new Ctx(this); }
  getContext() { return this.ctx; }
};
const freshIso = () => { delete require.cache[isoPath]; return require(isoPath); };

// ---- What to draw ----------------------------------------------------------------------------
// Rooms are rebuilt from a recipe (blueprint, starter plot, then edits), the same way on both sides.
const topTile = (Iso, room, x, y) => {
  let best = null;
  for (const t of room.tiles) if (t[0] === x && t[1] === y && (!best || room.zones[t[2]].z > room.zones[best[2]].z)) best = t;
  return best;
};
const hitAt = (Iso, room, x, y, face) => { const t = topTile(Iso, room, x, y); return t ? { x, y, f: t[2], z: room.zones[t[2]].z, face } : null; };
function buildRoom(Iso, spec, log) {
  let room;
  if (spec.make === 'starter') room = Iso.starterRoom();
  else if (spec.make === 'blueprint') room = Iso.blueprintRoom(spec.id, spec.over ? buildRoom(Iso, spec.over, []) : spec.n);
  else room = Iso.generateRoom(spec.id);
  (spec.edits || []).forEach((e, i) => {
    const [op, ...a] = e;
    let r;
    if (op === 'placeBlock') r = Iso.placeBlock(room, a[0], { x: a[1], y: a[2], z: a[3] });
    else if (op === 'addTile') r = Iso.addTile(room, a[0], a[1], a[2]);
    else if (op === 'setLand') r = Iso.setLand(room, a[0]);
    else if (op === 'removeTop') r = Iso.removeBlock(room, hitAt(Iso, room, a[0], a[1], 'top'));
    else if (op === 'stairs') r = Iso.placeStairs(room, hitAt(Iso, room, a[0], a[1], a[2]));
    else if (op === 'spiral') r = Iso.placeSpiral(room, hitAt(Iso, room, a[0], a[1], 'top'));
    else if (op === 'removeFlightAt') r = Iso.removeFlightAt(room, a[0], a[1]);
    else if (op === 'place') { r = Iso.canPlace(room, a[0], a[1], a[2], a[3], a[4]); if (r) room.objects.push({ type: a[0], x: a[1], y: a[2], flip: a[3], f: a[4] }); Iso.resetCells(room); }
    else if (op === 'tidy') r = Iso.tidy(room);
    else if (op === 'wall') r = Iso.toggleWall(room, a[0] ? { plane: a[0], at: a[1], u: a[2], f: a[3] } : null, a[4]);
    else if (op === 'dig') r = Iso.removeBlock(room, hitAt(Iso, room, room.tiles[0][0], room.tiles[0][1], 'top')); // the first square there is
    else if (op === 'rail') r = Iso.toggleRail(room, a[0] ? { plane: a[0], at: a[1], u: a[2], f: a[3] } : null);
    else if (op === 'paintTile') r = Iso.paintTile(room, a[0], a[1], a[2], a[3]);
    else if (op === 'clearPaint') r = Iso.clearPaint(room, a[0]);
    else if (op === 'dropRails') delete room.rails;
    else if (op === 'dropWalls') delete room.walls; // a room from before walls were built by hand
    log.push(`edit ${i} ${op} ${JSON.stringify(r === undefined ? null : r)}`);
  });
  return room;
}

const priceOf = (k) => { let s = 0; for (let i = 0; i < k.length; i++) s += k.charCodeAt(i); return (s % 50) + 1; };

// Everything the model says about a room, one line each.
function roomData(Iso, room, log) {
  const C = Iso.cells(room);
  const L = Iso.derive(room);
  log.push(`room ${JSON.stringify(room)}`);
  log.push(`layout ${L.id} ${JSON.stringify(L.areas.map((a) => [a.rects, a.walls, a.rails]))}`);
  log.push(`autoRails ${JSON.stringify(Iso.autoRails(room))} floors ${room.tiles.map(([x, y, f]) => Iso.tileFloor(room, f, x, y)).join(',')}`);
  const S = Iso.size(room);
  const o = Iso.origin(room);
  log.push(`size ${S.w} ${S.h} origin ${o.x} ${o.y}`);
  log.push(`cells ${JSON.stringify(C.list)}`);
  log.push(`links ${JSON.stringify(C.list.map((c) => Iso.neighbours(room, c).map((n) => n.id)))}`);
  log.push(`walk ${[...Iso.walkable(room)].join(',')}`);
  log.push(`spots ${JSON.stringify(Iso.stationSpots(room))}`);
  log.push(`needs ${JSON.stringify(Iso.needsOf(room))} cost ${Iso.roomCost(room, priceOf)} ${Iso.roomCost(room, priceOf, 100)} land ${Iso.landOf(room)} ${Iso.landCount(room)}`);
  log.push(`auto ${JSON.stringify(Iso.autoWalls(room))}`);
  const d = Iso.door(room);
  log.push(`door ${d ? d.id : null}`);
  for (let k = 0; k < 24; k++) {
    const fx = (k * 37 + 11) % S.w;
    const fy = (k * 53 + 7) % S.h;
    const pb = Iso.pickBlock(room, fx, fy);
    const pk = Iso.pick(room, fx, fy, 32);
    const ta = Iso.tileAt(room, fx, fy);
    const tw = Iso.tileAt(room, fx, fy, { water: true });
    const wa = Iso.wallAt(room, fx, fy);
    const ed = Iso.edgeAt(room, fx, fy);
    log.push(`edge ${ed ? `${ed.plane} ${ed.at} ${ed.u} ${ed.f} ${ed.x} ${ed.y} ${Iso.wallIndex(room, ed)}` : 'null'}`);
    log.push(`at ${fx} ${fy} pick ${pk.x} ${pk.y} | ${pb ? (pb.stair ? `stair ${pb.stair.id} ${pb.x} ${pb.y} ${pb.z} ${pb.score}` : `${pb.x} ${pb.y} ${pb.f} ${pb.z} ${pb.face} ${pb.score}`) : 'null'}`
      + ` | ${ta ? `${ta.x} ${ta.y} ${ta.f}` : 'null'} | ${tw ? `${tw.x} ${tw.y} ${tw.f}` : 'null'} | ${wa ? `${wa.f} ${wa.flip} ${wa.x} ${wa.y}` : 'null'}`);
  }
}

const cases = [];
const rooms = [];
for (const id of ['shop', 'cyber', 'lake', 'beach', 'cabin']) rooms.push({ make: 'generate', id });
for (const id of ['shop', 'lake', 'cabin']) rooms.push({ make: 'blueprint', id, n: 12 });
rooms.push({ make: 'blueprint', id: 'beach', n: 10 });
rooms.push({ make: 'starter' });
rooms.push({ make: 'starter', edits: [['setLand', 10]] });
rooms.push({ make: 'starter', edits: [['setLand', 12], ['setLand', 8]] });
rooms.push({
  make: 'starter',
  edits: [
    ['placeBlock', 'brick', 3, 2, 32], ['placeBlock', 'brick', 4, 2, 32], ['placeBlock', 'brick', 3, 2, 64], ['placeBlock', 'brick', 4, 2, 64],
    ['placeBlock', 'room', 5, 2, 32], ['placeBlock', 'room', 6, 2, 32], ['placeBlock', 'room', 5, 3, 32], ['placeBlock', 'room', 6, 3, 32],
    ['placeBlock', 'water', 6, 6, 32], ['placeBlock', 'water', 7, 6, 0], ['placeBlock', 'water', 6, 7, 0],
    ['placeBlock', 'deck', 1, 5, 32], ['placeBlock', 'deck', 2, 5, 32], ['placeBlock', 'glass', 0, 6, 32], ['placeBlock', 'loft', 5, 2, 96],
    ['placeBlock', 'grass', 7, 3, 32], ['placeBlock', 'brick', 9, 9, 32], ['placeBlock', 'brick', 3, 2, 400],
    ['stairs', 3, 3, 'top'], ['stairs', 4, 4, 'top'], ['stairs', 3, 2, 'left'], ['stairs', 4, 2, 'right'], ['spiral', 2, 2],
    ['place', 'lamp', 0, 2, false, 0], ['place', 'window', 5, 2, false, 99], ['tidy'], ['removeTop', 4, 2],
    ['setLand', 10], ['placeBlock', 'brick', 9, 9, 32], ['spiral', 4, 3], ['removeFlightAt', 3, 3], ['addTile', 9, 8, 0],
  ],
});
rooms.push({
  make: 'generate', id: 'shop',
  edits: [['removeTop', 3, 1], ['spiral', 4, 4], ['stairs', 8, 3, 'top'], ['placeBlock', 'deck', 7, 4, 96], ['place', 'umbrella', 7, 4, false, 6], ['removeFlightAt', 2, 6]],
});
rooms.push({ make: 'generate', id: 'nonsense' });
// Walls built by hand: put up, repainted, taken down, on a floor that goes away; a room from before
// walls were listed (worked out, then made real by the first wall built).
rooms.push({
  make: 'generate', id: 'shop',
  edits: [['wall', 'x', 0, 2, 1, 'brick'], ['wall', 'x', 0, 2, 1, 'brick'], ['wall', 'y', 3, 4, 0, 'glass'], ['wall', 'y', 3, 4, 0, 'mint'],
    ['wall', 'x', 5, 5, 0, 'nope'], ['wall', null, 0, 0, 0, 'brick'], ['wall', 'x', 40, 40, 0, 'brick'], ['wall', 'y', 1, 1, 6, 'stone'], ['removeTop', 1, 1]],
});
rooms.push({ make: 'generate', id: 'cabin', edits: [['dropWalls'], ['tidy'], ['wall', 'x', 2, 2, 1, 'log']] });
rooms.push({ make: 'generate', id: 'lake', edits: [['dropWalls']] });
// Railings by hand and floors painted tile by tile.
rooms.push({
  make: 'generate', id: 'shop',
  edits: [['rail', 'y', 3, 0, 3], ['rail', 'y', 3, 0, 3], ['rail', 'x', 0, 4, 2], ['rail', 'x', 0, 0, 0], ['rail', null, 0, 0, 0],
    ['paintTile', 2, 2, 2, 'marble'], ['paintTile', 3, 2, 2, 'carpet'], ['paintTile', 3, 2, 2, 'tile'], ['paintTile', 4, 2, 2, 'terra'], ['paintTile', 2, 7, 0, 'wood'],
    ['paintTile', 2, 2, 2, 'nope'], ['paintTile', 6, 7, 0, 'stone'], ['paintTile', 3, 7, 0, 'plank'], ['paintTile', 0, 0, 2, null],
    ['clearPaint', 0], ['placeBlock', 'deck', 0, 6, 64], ['removeTop', 2, 2]],
});
rooms.push({ make: 'generate', id: 'lake', edits: [['rail', 'x', 0, 0, 0], ['paintTile', 1, 1, 0, 'wood'], ['dropRails'], ['placeBlock', 'deck', 0, 0, 96]] });
rooms.push({ make: 'starter', edits: [['placeBlock', 'deck', 1, 1, 32], ['placeBlock', 'loft', 4, 4, 64], ['rail', 'y', 1, 1, 1], ['paintTile', 1, 1, 1, 'grass'], ['clearPaint', 1], ['paintTile', 1, 1, 1, 'carpet'], ['paintTile', 1, 1, 1, null]] });
// Ground dug and laid: holes in the lawn, the last square kept, laid out past 8x8 and behind the
// corner (everything moves over), and no further than 16 across.
rooms.push({
  make: 'starter',
  edits: [['wall', 'y', 2, 3, 0, 'brick'], ['removeTop', 0, 0], ['removeTop', 3, 3], ['removeTop', 7, 7], ['placeBlock', 'grass', 8, 3, 0], ['placeBlock', 'grass', 9, 3, 0],
    ['placeBlock', 'grass', -1, 2, 0], ['placeBlock', 'grass', 2, -1, 0], ['placeBlock', 'brick', 3, 0, 0], ['removeTop', 3, 0], ['removeTop', 3, 0],
    ['placeBlock', 'grass', 16, 4, 0], ['placeBlock', 'grass', 15, 4, 0], ['addTile', 3, 20, 0], ['place', 'desk', 4, 3, false, 0]],
});
rooms.push({ make: 'starter', edits: Array.from({ length: 66 }, () => ['dig']) });
rooms.push({ make: 'blueprint', id: 'cabin', over: { make: 'starter', edits: [['removeTop', 0, 0], ['placeBlock', 'grass', 11, 11, 0], ['placeBlock', 'grass', -2, 4, 0]] } });

const states = [
  { hour: 12, frame: 1, active: true, meeting: true, now: 1700000000000 },
  { hour: 17, frame: 2, active: false, now: 1700000123456 },
  { hour: 19, frame: 3, active: true, weather: 'rain', now: 1700000222222 },
  { hour: 22, frame: 5, active: true, weather: 'snow', meeting: true, now: 1700000333333 },
  { hour: 3, frame: 0, active: false, weather: 'petals', now: 1700000444444 },
  { hour: 9, frame: 7, active: true, weather: 'leaves', now: 1700000555555 },
  { frame: 4, active: true, now: 1700000666666 },
  { hour: 5.5, frame: 6, active: true, weather: 'rain', now: 1700000777777 },
  { hour: 22, frame: 2, active: true, weather: 'aurora', now: 1700000888888 },
  { hour: 13, frame: 1, active: false, weather: 'fireflies', now: 1700000999999 },
  { hour: 21, frame: 3, active: true, weather: 'fireflies', meeting: true, now: 1700001111111 },
  { hour: 10, frame: 5, active: true, weather: 'aurora', now: 1700001222222 },
  { hour: 23, frame: 1, active: true, weather: 'fireworks', now: 1700001333333 },
  { hour: 12, frame: 6, active: false, weather: 'fireworks', now: 1700001444444 },
  { hour: 21, frame: 2, active: true, weather: 'fullmoon', now: 1700001555555 },
  { hour: 15, frame: 4, active: true, weather: 'fullmoon', now: 1700001666666 },
  { hour: 1, frame: 7, active: false, weather: 'bats', now: 1700001777777 },
  { hour: 11, frame: 3, active: true, weather: 'bats', now: 1700001888888 },
  { hour: 22, frame: 1, active: false, weather: 'meteors', now: 1700001901234 },
  { hour: 2, frame: 5, active: true, weather: 'lanterns', now: 1700001933333 },
  { hour: 14, frame: 0, active: false, weather: 'milkyway', now: 1700001966666 },
  { hour: 23, frame: 6, active: true, weather: 'ufo', now: 1700002005000 },
];
rooms.forEach((room, ri) => {
  states.forEach((state, si) => {
    if ((ri + si) % 3 && si > 1) return; // every room by day and late afternoon, and a share of the rest
    const z = [1, 2, 3][(ri + si) % 3];
    const extras = si % 2 ? [{ x0: 2, y0: 2, x1: 3, y1: 3, z0: 0, z1: 30, color: '#ff00ff' }, { x0: 0.5, y0: 4.2, x1: 1.5, y1: 5.2, z0: 64, z1: 90, color: '#00ffaa' }] : [];
    cases.push({ kind: 'room', room, state, perObj: si % 2 ? 'alt' : 'same', z, extras });
  });
});
const S1 = { hour: 12, frame: 0, active: false };
const S2 = { hour: 21, frame: 3, active: true, weather: 'snow', meeting: true };
const S3 = { frame: 6, active: true };
const Iso0 = freshIso();
for (const type of Object.keys(Iso0.OBJECTS)) {
  for (const flip of [false, true]) for (const state of [S1, S2, S3]) cases.push({ kind: 'object', type, flip, state });
  if (Iso0.OBJECTS[type].anim) for (const frame of [1, 2, 4, 5, 7, 9, 13]) cases.push({ kind: 'object', type, flip: frame % 2 === 0, state: { hour: 18 + (frame % 3), frame, active: true } });
}
for (const id of [...Object.keys(Iso0.BLOCKS), 'nope']) cases.push({ kind: 'block', id });
for (const id of ['aurora', 'fireflies', 'fireworks', 'fullmoon', 'bats', 'meteors', 'lanterns', 'milkyway', 'ufo']) cases.push({ kind: 'sky', id });
cases.push({ kind: 'misc' });

// ---- Run --------------------------------------------------------------------------------------
const objState = (c) => (i) => ({ ...c.state, active: c.perObj === 'alt' ? i % 2 === 0 && c.state.active : c.state.active, frame: c.state.frame + (i >= 0 ? i % 3 : 0) });
const spriteText = (sp) => `sprite ${sp.ax} ${sp.ay} ${sp.canvas.width}x${sp.canvas.height} ${sp.glows.map((g) => `${g.x},${g.y},${g.r},${g.c},${g.pool}`).join(' ')}`;
const all = [];
for (const c of cases) {
  lines = []; nextCanvas = 0; nextGrad = 0;
  const Iso = freshIso();
  const log = [];
  if (c.kind === 'room') {
    const room = buildRoom(Iso, c.room, log);
    roomData(Iso, room, log);
    const S = Iso.size(room);
    const cv = new OffscreenCanvas(S.w * c.z, S.h * c.z);
    const ctx = cv.getContext('2d');
    const extras = c.extras.map((e) => ({ ...e, draw: (g) => { g.fillStyle = e.color; g.fillRect(e.x0 * 10, e.y0 * 10, 5, 5); } }));
    Iso.drawRoom(ctx, room, c.z, objState(c), extras);
    for (let k = 0; k < 24; k++) {
      const fx = (k * 41 + 5) % S.w;
      const fy = (k * 29 + 13) % S.h;
      const p = Iso.pickAt(room, fx, fy, objState(c));
      log.push(`pickAt ${fx} ${fy} ${p ? (p.object !== undefined ? `object ${p.object}` : p.stair ? `stair ${p.stair.id}` : `block ${p.block.x} ${p.block.y} ${p.block.f} ${p.block.face}`) : 'null'} solid ${Iso.solidAt(room, fx, fy)}`);
    }
  } else if (c.kind === 'object') {
    const sp = Iso.objectSprite(c.type, c.flip, c.state);
    log.push(spriteText(sp));
    if (c.flip) log.push(spriteText(Iso.tinted(sp, c.state.active ? undefined : 'rgba(10,200,90,0.5)')));
  } else if (c.kind === 'block') {
    log.push(spriteText(Iso.blockSprite(c.id)));
  } else if (c.kind === 'sky') {
    const ic = Iso.skyIcon(c.id);
    log.push(`sky ${ic.width}x${ic.height}`);
  } else {
    log.push(`shelves ${Object.keys(Iso.OBJECTS).map((t) => `${t}:${Iso.shelfOf(t)}`).join(' ')} nope:${Iso.shelfOf('nope')}`);
    for (const ch of ['auto', 'clear', 'rain', 'snow', undefined]) for (let k = 0; k < 40; k++) { const now = 1700000000000 + k * 7777777777; log.push(`weather ${ch} ${now} ${Iso.weatherFor(ch, now)}`); }
    // With skies pulled from the machine: every hour of a few days, so the nights are in it.
    for (const own of [['aurora'], ['aurora', 'fireflies'], ['bats', 'fireworks', 'fullmoon']]) for (let k = 0; k < 120; k++) { const now = 1700000000000 + k * 3600000; log.push(`weather auto ${own} ${now} ${Iso.weatherFor('auto', now, own)}`); }
  }
  all.push(`# ${JSON.stringify(c)}`, ...lines, ...log);
}
fs.writeFileSync(path.join(out, 'cases.json'), JSON.stringify({ cases }));
fs.writeFileSync(path.join(out, 'iso-js.txt'), `${all.join('\n')}\n`);
console.log(`${cases.length} cases, ${all.length - cases.length} lines -> ${out}`);
