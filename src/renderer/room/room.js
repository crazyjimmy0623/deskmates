/* global desk, Sprites, Iso, Catalog, Common, Art, Words */
// The room: a little isometric street corner, drawn in the room window that comes out of the island
// (window.js draws the window round it). Every character walks (and climbs the stairs) to the
// furniture that matches what it is doing.
let DPR = window.devicePixelRatio || 1;
const TU = Iso.TU;
const SPEED = 2.5; // tiles per second
const BUG_SPEED = 4.5; // the ladybug's, running off
const SWAT_MS = 1100;
const M = Sprites.MINI;

// Station → acceptable furniture, best first.
const FALLBACK = {
  code: ['code', 'terminal'], terminal: ['terminal', 'code'], read: ['read', 'web'], web: ['web', 'read'],
  write: ['write', 'code', 'read'], art: ['art', 'code'], game: ['game', 'code'], music: ['music', 'rest'], chat: ['chat', 'meeting', 'code'],
  meeting: ['meeting', 'code'], wait: ['wait'], rest: ['rest', 'coffee'], coffee: ['coffee', 'rest'],
};

const canvas = document.getElementById('room');
const ctx = canvas.getContext('2d');
const viewport = document.getElementById('viewport');
const overlay = document.getElementById('overlay');

const clone = (o) => JSON.parse(JSON.stringify(o));
const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));

const state = {
  room: Iso.starterRoom(),
  settings: null,
  progress: null,
  editing: false,
  open: new Set(), // walkable cell ids
  everyone: [], // the whole cast as main last sent it, wherever each is (carry.js finds the ones in the air here)
  parcels: new Map(), // id -> whose: every parcel not opened yet, wherever its mate is (layParcels)
  arrivals: new Map(), // id -> { x, y } on the canvas: where one coming down from the air lands (syncActors)
  spots: [],
  claims: new Map(), // spot cell id -> actor id
  views: new Map(),
  fx: [],
  drag: null,
  onDrawTop: null, // editor ghost
  orbs: [],
};
// Device pixels per fine pixel; characters take device pixels per logical pixel (2 fine). The room
// window sizes the room in half steps (1, 1.5, 2 ... 4 screen pixels a fine pixel), so a screen that
// only holds two or three whole steps still has sizes in between. A half step is drawn at the whole
// step above and shown smaller (window.js geom). state.islandLimit: the space the window has for it.
function fitStep() {
  const lim = state.islandLimit;
  if (!lim) return 2;
  const S = Iso.size(state.room);
  const f = Math.min((lim.h * DPR) / S.h, (lim.w * DPR) / S.w);
  // (state.stepCap: no bigger than this, whatever the window holds; the showreel's.)
  return Math.min(state.stepCap || 4, halfStep(f));
}
// The step for `f` screen pixels a fine pixel of space: halves, from 1 to 4.
const halfStep = (f) => clamp(Math.floor(f * 2) / 2, 1, 4);
// The whole step that holds the half step.
const Z = () => Math.ceil(fitStep());
const spotKey = (s) => s.cell;
const cellOf = (id) => Iso.cells(state.room).list[id];

// ---- Layout ----------------------------------------------------------------------

function rebuildNav() {
  Iso.resetCells(state.room);
  state.open = Iso.walkable(state.room);
  state.spots = Iso.stationSpots(state.room);
  const valid = new Set(state.spots.map(spotKey));
  for (const [key, id] of [...state.claims]) {
    if (!valid.has(key)) {
      state.claims.delete(key);
      const v = state.views.get(id);
      if (v) { v.spot = null; v.atStation = false; }
    }
  }
  for (const v of state.views.values()) {
    // Cell ids move when an upgrade opens a layer, so check the cell is still where we stand.
    const c0 = cellOf(v.cell);
    if (!c0 || !walkable(v.cell) || c0.x !== Math.round(v.x) || c0.y !== Math.round(v.y) || Math.abs(c0.z - v.z) > 20) {
      const c = nearestWalkable(v.x, v.y, v.z);
      if (c) place(v, c);
    }
    v.path = [];
  }
}

// The picture at the size the zoom now says (the room window calls this alone when only the space
// for it changed: an edge dragged). Setting a canvas's size wipes it, even to the size it has, and
// each wipe showed as a blank frame: only when it changes, and then drawn again at once rather than
// at the next frame.
function fitCanvas() {
  const S = Iso.size(state.room);
  const z = Z();
  if (canvas.width === S.w * z && canvas.height === S.h * z) return false;
  canvas.width = S.w * z;
  canvas.height = S.h * z;
  ctx.imageSmoothingEnabled = false;
  try { draw(Date.now()); } catch { /* the next frame draws it */ }
  return true;
}

// The room window (window.js) places and sizes the picture itself, and the window.
function layout() {
  fitCanvas();
  ctx.imageSmoothingEnabled = false;
  rebuildNav();
  state.onLayout?.();
}

function setRoom(room, { save = false, relayout = true } = {}) {
  state.room = room;
  Iso.resetCells(room);
  if (relayout) layout(); else rebuildNav();
  if (save) {
    clearTimeout(setRoom.timer);
    // This room as it is now, not whatever is showing in 400 ms: a visit may have swapped in a friend's by
    // then, or a piece of it be in hand.
    setRoom.unsent = clone(room);
    setRoom.timer = setTimeout(sendRoom, 400);
  }
}

// The room last changed goes into the save now, if it isn't there yet (also asked for by index.js, before
// another computer's save comes in).
function sendRoom() {
  clearTimeout(setRoom.timer);
  const room = setRoom.unsent;
  setRoom.unsent = null;
  return room ? desk.invoke('room:set', room) : null;
}

// ---- Navigation -------------------------------------------------------------------

function walkable(id) {
  return state.open.has(id);
}

function place(v, c) {
  v.cell = c.id;
  v.x = c.x;
  v.y = c.y;
  v.z = c.z;
}

function nearestWalkable(x, y, z = 0) {
  let best = null;
  let bestD = Infinity;
  for (const c of Iso.cells(state.room).list) {
    if (!walkable(c.id) || c.kind === 'stair') continue;
    const d = Math.abs(c.x - x) + Math.abs(c.y - y) + Math.abs(c.z - z) / 20;
    if (d < bestD) { bestD = d; best = c; }
  }
  return best;
}

// Breadth-first over cells; neighbours connect when they are at most a stair step apart.
function findPath(from, to) {
  if (!walkable(to)) return null;
  const prev = new Map([[from, null]]);
  const queue = [cellOf(from)];
  while (queue.length) {
    const c = queue.shift();
    if (c.id === to) {
      const path = [];
      for (let k = to; k !== from; k = prev.get(k)) path.unshift(cellOf(k));
      return path;
    }
    for (const o of Iso.neighbours(state.room, c)) {
      if (!walkable(o.id) || prev.has(o.id)) continue;
      prev.set(o.id, c.id);
      queue.push(o);
    }
  }
  return null;
}

function route(v, to) {
  let from = v.cell;
  if (!cellOf(from) || !walkable(from)) from = nearestWalkable(v.x, v.y, v.z)?.id ?? from;
  const path = cellOf(from) ? findPath(from, to) : null;
  v.path = path || [];
  return !!path;
}

// Characters arrive at, and leave from, the street door.
function door() {
  const c = Iso.door(state.room);
  return c && walkable(c.id) ? c : nearestWalkable(c?.x ?? 0, c?.y ?? 0, 0);
}

function releaseSpot(v) {
  if (v.spot != null && state.claims.get(v.spot) === v.id) state.claims.delete(v.spot);
  v.spot = null;
  v.atStation = false;
}

function desiredStation(a) {
  if (a.state === 'leaving') return 'exit';
  if (a.state === 'think') return a.kind === 'user' ? null : 'code';
  if (a.state === 'work') return a.station || 'code';
  if (a.state === 'wait') return 'wait';
  if (a.state === 'sleep') return 'rest';
  return null;
}

// ---- A ladybug about (fx 'bug'; RoomEngine fight, bugTile, bugStep on the Mac) ----------------------
// It turns up a few tiles off and runs about the floor till fightUntil; they chase it, swat it when they
// catch up, and off it runs again.

function fight(v, until) {
  v.fightUntil = until;
  v.decideAt = 0;
  const c = cellOf(v.cell);
  const start = !v.bug && c && bugTile(c, v, 4);
  if (start) v.bug = { cell: start.id, x: start.x, y: start.y, z: start.z, path: [], facing: -1, swatUntil: 0 };
}

// Where the bug runs to: the open floor tile within `steps` furthest from them (Manhattan, a hidden one
// counting 3 less, then the first found), not theirs nor anyone's; null when there is none.
function bugTile(c, v, steps) {
  const seen = new Map([[c.id, 0]]);
  const queue = [c];
  let best = null;
  let far = -Infinity;
  for (let i = 0; i < queue.length; i++) {
    const k = queue[i];
    const d = seen.get(k.id);
    const raw = Math.abs(k.x - v.x) + Math.abs(k.y - v.y);
    const gap = raw - (Iso.hiddenTile(state.room, state.open, k) ? 3 : 0);
    if (k.kind === 'floor' && raw >= 2 && gap > far && ![...state.views.values()].some((o) => o.cell === k.id)) { best = k; far = gap; }
    if (d < steps) for (const o of Iso.neighbours(state.room, k)) if (!seen.has(o.id) && walkable(o.id)) { seen.set(o.id, d + 1); queue.push(o); }
  }
  return best;
}

// The bug this frame: runs its path, sits still being swatted, and once swatted runs off again.
function bugStep(v, b, dt, now) {
  if (b.path.length) {
    const next = b.path[0];
    const dx = next.x - b.x, dy = next.y - b.y, dz = (next.z - b.z) / TU;
    const dist = Math.hypot(dx, dy, dz), step = BUG_SPEED * dt;
    if (dist <= step) { b.cell = next.id; b.x = next.x; b.y = next.y; b.z = next.z; b.path.shift(); } else {
      b.x += (dx / dist) * step; b.y += (dy / dist) * step; b.z += ((next.z - b.z) / dist) * step;
    }
    const sx = dx - dy;
    if (Math.abs(sx) > 0.01) b.facing = Math.sign(sx);
    return;
  }
  // Still: looking at them; caught up with (next to it), swatted a moment, then away it runs.
  b.facing = Math.sign((v.x - v.y) - (b.x - b.y)) || b.facing;
  const near = Math.abs(v.x - b.x) + Math.abs(v.y - b.y) <= 1.6 && Math.abs(v.z - b.z) < 4 && !v.path.length && !v.dragging;
  if (!b.swatUntil && near) b.swatUntil = now + SWAT_MS;
  // (Its tile taken away meanwhile, building: it stays put till fightUntil.)
  const from = b.swatUntil && now >= b.swatUntil && cellOf(b.cell);
  if (from) {
    b.swatUntil = 0;
    const to = bugTile(from, v, 4);
    if (to) b.path = findPath(b.cell, to.id) || [];
  }
}

// The bug, to sort in with the furniture (Iso 'ladybug', head to the left unless turned).
function bugItem(v, b, z, now) {
  return { x0: b.x + 0.3, y0: b.y + 0.3, x1: b.x + 0.7, y1: b.y + 0.7, z0: b.z + 0.01, z1: b.z + 6, draw: () => {
    const sp = Iso.objectSprite('ladybug', b.facing > 0, { frame: Math.floor(now / (b.path.length ? 70 : 260)) % 8, active: false, meeting: false });
    const p = Iso.project(state.room, b.x * TU, b.y * TU, b.z);
    ctx.drawImage(sp.canvas, Math.round((p.x - sp.ax) * z), Math.round((p.y - sp.ay) * z), sp.canvas.width * z, sp.canvas.height * z);
  } };
}

function decide(v, now) {
  // A bug about: after it, to a tile beside where it's going (not while it's being swatted).
  const b = v.bug;
  if (b) {
    releaseSpot(v);
    v.talking = false;
    const gc = cellOf(b.path.length ? b.path[b.path.length - 1].id : b.cell);
    if (!gc) return;
    const end = v.path.length ? v.path[v.path.length - 1].id : v.cell;
    const beside = Iso.neighbours(state.room, gc).some((o) => o.id === end);
    if (!beside && (b.path.length || !b.swatUntil)) {
      const cost = (o) => Math.abs(o.x - v.x) + Math.abs(o.y - v.y);
      const near = Iso.neighbours(state.room, gc).filter((o) => walkable(o.id)).sort((p, q) => cost(p) - cost(q));
      for (const o of near) if (route(v, o.id)) break;
    }
    return;
  }
  const talkTo = now < (v.talkUntil || 0) ? state.views.get(v.talkTarget) : null;
  if (talkTo) {
    releaseSpot(v);
    const tc = cellOf(talkTo.cell);
    const here = tc && Iso.neighbours(state.room, tc).some((o) => o.id === v.cell);
    if (!here && !v.path.length && tc) {
      for (const o of Iso.neighbours(state.room, tc)) if (walkable(o.id) && route(v, o.id)) break;
    }
    v.talking = !v.path.length;
    return;
  }
  v.talking = false;
  const want = desiredStation(v.actor);
  if (want === 'exit') {
    releaseSpot(v);
    const d = door();
    if (d && !v.path.length && v.cell !== d.id) route(v, d.id);
    return;
  }
  if (want) {
    const prefs = FALLBACK[want] || [want];
    const current = v.spot != null && state.spots.find((s) => spotKey(s) === v.spot);
    if (current && prefs.includes(current.type)) {
      if (v.cell !== current.cell && !v.path.length) route(v, current.cell);
      return;
    }
    releaseSpot(v);
    for (const type of prefs) {
      const free = state.spots.filter((s) => s.type === type && !state.claims.has(spotKey(s)));
      if (!free.length) continue;
      const cost = (s) => Math.abs(s.x - v.x) + Math.abs(s.y - v.y) + Math.abs(Iso.floorZ(state.room, s.f) - v.z) / 10;
      free.sort((a, b) => cost(a) - cost(b));
      for (const s of free) {
        if (route(v, s.cell)) {
          v.spot = spotKey(s);
          state.claims.set(v.spot, v.id);
          return;
        }
      }
    }
  } else {
    releaseSpot(v);
  }
  // Idle: amble around, now and then up or down a floor.
  if (!v.path.length && now > v.nextWander && ['idle', 'done', 'think'].includes(v.actor.state)) {
    v.nextWander = now + 5000 + Math.random() * 9000;
    const here = cellOf(v.cell);
    const options = Iso.cells(state.room).list.filter((c) => c.kind === 'floor' && walkable(c.id) && !state.claims.has(c.id)
      && (Math.random() < 0.2 || c.f === here?.f));
    for (let i = 0; i < 10 && options.length; i++) {
      const c = options[Math.floor(Math.random() * options.length)];
      const crowded = [...state.views.values()].some((o) => o !== v && (o.path.at(-1)?.id ?? o.cell) === c.id);
      if (!crowded && route(v, c.id)) break;
    }
  }
}

// ---- Actors ------------------------------------------------------------------------

function createView(actor) {
  const start = door() || Iso.cells(state.room).list[0];
  // Nowhere to stand (every tile taken away, or a room all water): they come in once there is.
  if (!start) return null;
  const plate = document.createElement('div');
  plate.className = 'tag nameplate';
  plate.style.visibility = 'hidden'; // till it has been put under their feet (placeTags), not in the corner for a frame
  const bubble = document.createElement('div');
  bubble.className = 'tag bubble hidden';
  overlay.append(plate, bubble);
  const v = {
    id: actor.id, actor, cell: start.id, x: start.x, y: start.y, z: start.z, path: [], spot: null, atStation: false, facing: 1,
    drop: 30, vy: 0, nextWander: Date.now() + 2000, plate, bubble, fightUntil: 0, bug: null,
    born: Date.now(), leftAt: null, line: null,
  };
  plate.style.setProperty('--c', Common.colorOf(actor).main);
  state.views.set(actor.id, v);
  return v;
}

function removeView(v) {
  releaseSpot(v);
  v.plate.remove();
  v.bubble.remove();
  state.views.delete(v.id);
}

// Taken up into the air (carry.js: carried out of the window, or the room closing): gone at once, no fade.
function lift(id) {
  const v = state.views.get(id);
  if (v) removeView(v);
}
// Just come in from the air: seen at once (no fade in), dropped from the hand at x, y (canvas device pixels).
function arrive(v, x, y) {
  v.born = Date.now() - FADE_IN;
  grab(v, true);
  carry(v, x, y);
  dropAt(v, x, y);
}

function syncActors(list) {
  // Only the ones in the room (main carry.js `place`; none given: everyone), not the ones in the air
  // between it and the island (carry.js here draws those).
  state.everyone = list;
  const here = list.filter((a) => (a.place ?? 'room') === 'room' && !window.RoomCarry?.holds(a.id));
  const seen = new Set();
  for (const actor of here) {
    seen.add(actor.id);
    let v = state.views.get(actor.id);
    if (!v) {
      v = createView(actor);
      // Come down from the air (let go over the room, or flown in): where the hand was, not at the door.
      const at = v && state.arrivals.get(actor.id);
      if (at) {
        state.arrivals.delete(actor.id);
        arrive(v, at.x, at.y);
        window.RoomCarry?.arrived(actor.id);
      }
    }
    if (!v) continue;
    v.actor = actor;
    // Yours has a star in front (star.fill, as the Mac's name tag).
    const mine = actor.kind === 'user';
    if (v.plate.dataset.name !== actor.name || v.plate.classList.contains('user') !== mine) {
      v.plate.dataset.name = actor.name;
      v.plate.textContent = actor.name;
      if (mine) v.plate.insertAdjacentHTML('afterbegin', window.Symbols?.ic('star') || '');
      v.plate.classList.toggle('user', mine);
    }
    v.decideAt = 0;
    v.leftAt = null; // back before they had faded out
  }
  for (const v of [...state.views.values()]) {
    if (seen.has(v.id)) continue;
    // Gone from the list: with fades (the room window turns them on, like the Mac) they stay where they
    // are, fading out, and are dropped after (dropFaded).
    if (!state.fades) removeView(v);
    else if (v.leftAt === null) { v.leftAt = Date.now(); v.path = []; releaseSpot(v); }
  }
  layParcels();
}

// Characters fade in when they arrive and out once they have left the list (RoomEngine.swift fade).
const FADE_IN = 450;
const FADE_OUT = 380;
function fadeOf(v, now) {
  if (!state.fades) return 1;
  const t = clamp((now - v.born) / FADE_IN, 0, 1);
  let a = t * t * (3 - 2 * t);
  if (v.leftAt !== null) { const o = clamp((now - v.leftAt) / FADE_OUT, 0, 1); a *= 1 - o * o; }
  return Math.round(a * 20) / 20;
}
function dropFaded(now) {
  for (const v of [...state.views.values()]) if (v.leftAt !== null && now - v.leftAt >= FADE_OUT) removeView(v);
}
// Everyone still here is moved along; those fading out stand still.
function updateViews(dt, now) {
  dropFaded(now);
  for (const v of state.views.values()) if (v.leftAt === null) updateView(v, dt, now);
}

// ---- Bubbles ----------------------------------------------------------------------
// A bubble over a head, the way Monster Meal Time's dialogue comes up (the Mac's BubbleLine): it pops
// out of the head, its letters one after another, each from small to a little too big and back. A new
// line keeps the letters it shares with the old one and pops only the rest, the frame stretching to the
// new width (and colour); closing, the letters shrink away from the last one back, the frame narrows
// and the whole thing fades. Times in ms.
// (Common.setBubble: shared with the island's bubbles.)
const setBubble = (v, b, cls, now) => Common.setBubble(v, b, cls, now);

// Where a character's feet are, in fine pixels on the room canvas.
function feetOf(v) {
  const spot = v.atStation && state.spots.find((s) => spotKey(s) === v.spot);
  const sit = spot?.sit || [0, 0, 0];
  return Iso.project(state.room, (v.x + 0.5) * TU + sit[0], (v.y + 0.5) * TU + sit[1], v.z + sit[2]);
}

function updateView(v, dt, now) {
  if (v.drop > 0 && !v.dragging) {
    v.vy += GRAVITY * dt;
    v.drop = Math.max(0, v.drop - v.vy * dt);
    // Thrown hard: leaning over the way they fly, so the landing tips them straight on over.
    if (v.knock) v.knock.a += (v.knock.side * 25 - v.knock.a) * Math.min(1, dt * 8);
    if (v.drop === 0) {
      // Let go of from the pointer: the word and a puff of dust on the first touch; down hard, a little
      // bounce (two at most) before they stay down. Knocked over, they tip instead.
      if (v.fall0 > 0 && !v.hops) landed(v, now);
      if (v.fall0 > 0 && !v.knock && v.vy > 170 && (v.hops || 0) < 2) {
        v.hops = (v.hops || 0) + 1;
        v.vy = -v.vy * 0.32;
        v.drop = 0.01;
      } else {
        v.vy = 0;
        v.hops = 0;
        if (v.fall0 > 0) v.decideAt = now + 400; // landed from the pointer: a moment before heading off
        if (v.knock && !v.knock.v) v.knock.v = v.knock.side * 120;
        v.fall0 = 0;
      }
    }
  }
  // Flung down: knocked over once landed, about the foot on the way they were going, faster and faster,
  // a bump on the floor, lying there a moment, then up again (drawView turns them in whole pixels).
  if (v.knock && !v.dragging && !(v.drop > 0)) {
    const k = v.knock, side = k.side;
    if (!k.until) k.until = now + 1500;
    const down = now < k.until;
    ({ a: k.a, w: k.v } = Common.topple(k.a, k.v, side, dt, down));
    if (!down && !k.a) { v.knock = null; v.decideAt = now + 300; }
    if (v.knock) v.decideAt = Math.max(v.decideAt || 0, now + 400);
  }
  // Flying on with the throw or sliding once down: what they fly into bounces them back (slideStep).
  if (v.slide && !v.dragging) slideStep(v, dt, now);
  if (v.bug) {
    if (now >= v.fightUntil) { v.bug = null; v.decideAt = 0; } else bugStep(v, v.bug, dt, now);
  }
  if (!v.dragging && !(v.fall0 > 0) && now >= (v.decideAt || 0)) { // (not while falling from the pointer)
    decide(v, now);
    v.decideAt = now + (v.bug ? 200 : 400);
  }
  let moving = false;
  if (!v.dragging && v.path.length) {
    const next = v.path[0];
    const dx = next.x - v.x;
    const dy = next.y - v.y;
    const dz = (next.z - v.z) / TU;
    const dist = Math.hypot(dx, dy, dz);
    const step = SPEED * dt * (Math.abs(dz) > 0.01 ? 0.8 : 1);
    if (dist <= step) {
      place(v, next);
      v.path.shift();
    } else {
      v.x += (dx / dist) * step;
      v.y += (dy / dist) * step;
      v.z += ((next.z - v.z) / dist) * step;
    }
    // Screen direction: +x walks down-right, +y walks down-left.
    const sx = dx - dy;
    if (Math.abs(sx) > 0.01) v.facing = Math.sign(sx);
    moving = true;
  }
  const spot = v.spot != null && state.spots.find((s) => spotKey(s) === v.spot);
  v.atStation = !!spot && !v.path.length && v.cell === spot.cell;
  if (v.atStation) v.facing = spot.facing;
  if (v.talking) {
    const t = state.views.get(v.talkTarget);
    if (t) v.facing = Math.sign((t.x - t.y) - (v.x - v.y)) || v.facing;
  }
  if (v.bug && !moving) v.facing = Math.sign((v.bug.x - v.bug.y) - (v.x - v.y)) || v.facing;
  if (v.actor.state === 'leaving' && !v.path.length) {
    const d = door();
    if (d && v.cell === d.id) v.gone = true;
  }
  v.moving = moving;
}

// Let go of from the pointer, the first touch of the floor: what they say, and dust when it was hard.
const LANDED = () => Common.L(['唉唷！', '咚！', '頭好暈…'], ['Oof!', 'Bonk!', 'So dizzy…']);
function landed(v, now) {
  const words = LANDED();
  say(v, words[Math.floor(Math.random() * words.length)], 1600);
  if (v.vy > 170 || v.knock) v.dustAt = now;
}

// A character takes up BODY tiles each way from where they stand (their box in draw: x + 0.15 to x + 0.85),
// and all of it has to be on floor they can stand on: off the centre of a tile (slid, or let go of off its
// middle), no wall or furniture overlaps them, so none is drawn over them either.
const BODY = 0.35;
function openAt(v, x, y) {
  const c = Iso.cellAt(state.room, Math.round(x), Math.round(y), cellOf(v.cell)?.f || 0);
  return c && walkable(c.id) && Math.abs(c.z - v.z) <= 4 ? c : null;
}
function fits(v, x, y) {
  return !!(openAt(v, x - BODY, y - BODY) && openAt(v, x + BODY, y - BODY) && openAt(v, x - BODY, y + BODY) && openAt(v, x + BODY, y + BODY));
}
// Not all on the floor: in toward the middle of their tile on one axis, or both.
function fitIn(v) {
  if (fits(v, v.x, v.y)) return;
  const cx = Math.round(v.x), cy = Math.round(v.y), lim = 0.5 - BODY - 1e-6;
  const x2 = cx + clamp(v.x - cx, -lim, lim), y2 = cy + clamp(v.y - cy, -lim, lim);
  if (fits(v, x2, v.y)) v.x = x2;
  else if (fits(v, v.x, y2)) v.y = y2;
  else { v.x = x2; v.y = y2; }
}

// Flung: once down they slide on over the floor (tiles a second, `v.slide`), friction slowing them,
// more of it lying down. What they can't go onto (a wall, furniture, a drop, the edge) bounces them
// back; another character in the way is knocked along like a ball of the same weight, and over if hit
// hard.
function slideStep(v, dt, now) {
  const s = v.slide;
  let sp = Math.hypot(s.a, s.b);
  const fr = (v.drop > 0 ? 1 : v.knock ? 8 : 6) * dt; // hardly any in the air
  if (sp <= fr) { v.slide = null; return; }
  s.a *= (sp - fr) / sp; s.b *= (sp - fr) / sp;
  sp -= fr;
  v.path = [];
  v.decideAt = Math.max(v.decideAt || 0, now + 400);
  if (!fits(v, v.x, v.y)) fitIn(v);
  let nx = v.x + s.a * dt, ny = v.y + s.b * dt;
  if (!fits(v, nx, ny)) {
    // Off whichever way is shut: bounce on that axis (both, into a corner).
    const hitX = !fits(v, nx, v.y), hitY = !fits(v, v.x, ny);
    if (hitX || !hitY) { s.a = -s.a * 0.45; nx = v.x; }
    if (hitY || !hitX) { s.b = -s.b * 0.45; ny = v.y; }
    if (sp > 3 && now - (v.bumpAt || 0) > 800) { v.bumpAt = now; say(v, Common.L('咚！', 'Bonk!')); }
  }
  const c = fits(v, nx, ny) && openAt(v, nx, ny);
  if (c) { v.x = nx; v.y = ny; v.cell = c.id; v.z = c.z; }
  const f = cellOf(v.cell)?.f || 0;
  // Into someone: equal weights, some of it lost; hard, they go over.
  for (const o of state.views.values()) {
    if (o === v || o.dragging || o.drop > 0 || o.gone || (cellOf(o.cell)?.f || 0) !== f) continue;
    const dx = o.x - v.x, dy = o.y - v.y, d = Math.hypot(dx, dy);
    if (d >= 0.6 || d < 1e-6) continue;
    const nx1 = dx / d, ny1 = dy / d;
    const os = o.slide || { a: 0, b: 0 };
    const rel = (s.a - os.a) * nx1 + (s.b - os.b) * ny1;
    if (rel <= 0) continue;
    const j = rel * (1 + 0.6) / 2;
    s.a -= j * nx1; s.b -= j * ny1;
    o.slide = { a: os.a + j * nx1, b: os.b + j * ny1 };
    o.path = [];
    o.decideAt = Math.max(o.decideAt || 0, now + 400);
    if (rel > 2.5 && !o.knock) {
      const side = Math.sign(screenX(nx1, ny1)) || 1;
      o.knock = { side, a: 0, v: side * 150, until: 0 };
      say(o, Common.L('哎呀！', 'Ow!'));
    }
  }
}
// Which way a tile step goes across the screen (fine pixels): + is right.
function screenX(a, b) {
  const p0 = Iso.project(state.room, 0, 0, 0), p1 = Iso.project(state.room, a * TU, b * TU, 0);
  return p1.x - p0.x;
}
// A screen speed (fine pixels a second) as tiles a second on the floor.
function floorSpeed(sx, sy) {
  const p0 = Iso.project(state.room, 0, 0, 0), pa = Iso.project(state.room, TU, 0, 0), pb = Iso.project(state.room, 0, TU, 0);
  const ax = pa.x - p0.x, ay = pa.y - p0.y, bx = pb.x - p0.x, by = pb.y - p0.y;
  const det = ax * by - bx * ay;
  if (!det) return { a: 0, b: 0 };
  return { a: (sx * by - bx * sy) / det, b: (ax * sy - sx * ay) / det };
}
// A word as a bubble over them (the room window draws it, like the Mac's).
function say(v, text, ms = 1200) {
  v.shout = text;
  v.shoutUntil = Date.now() + ms;
}

// Drawn over everything: carried, or still falling from the pointer.
function onTop(v) {
  return v.dragging || (v.fall0 > 0 && v.drop > 0);
}

// Let go of in the air: how far they still are from the landing on the way down (fine pixels).
function fallOffset(v) {
  if (v.dragging || !(v.fall0 > 0) || !(v.drop > 0)) return { x: 0, y: 0 };
  const k = Math.min(1, v.drop / v.fall0); // 1 where they were let go (or higher, thrown up), 0 on the ground
  return { x: v.fallDX * k, y: v.fallDY * k };
}

function drawView(v, now) {
  const a = v.actor;
  const z = Z();
  const u = 2 * z;
  let { pose, frame } = Common.poseFor(a, { moving: v.moving, dragging: v.dragging, now, atStation: v.atStation });
  // Yours at work: a frame a press of yours (a key, a click; Common.input), still between them.
  if (a.kind === 'user' && Common.input.count && Common.WORK_POSES.has(pose) && !v.moving && !v.dragging) frame = Common.input.count % 2;
  if (v.talking && !v.moving && !v.dragging) {
    pose = 'rest';
    frame = Math.floor(now / 300) % 2;
  }
  if (v.bug && v.bug.swatUntil > now && !v.moving && !v.dragging) {
    pose = 'command';
    frame = Math.floor(now / 160) % 2;
  }
  const special = v.dragging ? 'dangle' : v.fall0 > 0 && v.drop > 0 ? 'throw'
    : v.knock ? (now < v.knock.until ? 'fall' : 'rise') : null;
  const authored = special && Sprites.hasMotion(a.skin, special);
  if (authored) pose = special;
  // Thrown, or knocked over and getting up, with no move of their own for it: standing as they were, and
  // turned (a pose that is already lying down, asleep, would be turned the wrong way, onto its end).
  else if (special && special !== 'dangle') ({ pose, frame } = Common.poseFor({ state: 'idle' }, { moving: false, dragging: false, now }));
  const g = v.dragging ? { x: v.dragX / z, y: v.dragY / z + M.feet * 2 - 10 } : feetOf(v);
  const o = fallOffset(v);
  const f = { x: g.x + o.x, y: g.y + o.y };
  const anchor = (v.facing > 0 ? M.anchor : M.W - M.anchor) * 2;
  const x = Math.round(f.x - anchor) * z;
  const y = Math.round(f.y - M.feet * 2 - v.drop) * z;
  const shown = fadeOf(v, now) * (v.gone ? 0.4 : 1);
  if (shown < 1) ctx.globalAlpha = shown;
  if (!v.dragging) {
    // A soft contact shadow where they stand, or where they will land: falling, it grows and darkens
    // as they near the floor (none while carried).
    const near = onTop(v) ? 1 - Math.min(1, v.drop / 80) : 1;
    ctx.fillStyle = `rgba(20,10,30,${(0.1 + 0.18 * near).toFixed(3)})`;
    ctx.beginPath();
    ctx.ellipse(g.x * z, g.y * z, (5 + 4 * near) * z, (2 + 2 * near) * z, 0, 0, Math.PI * 2);
    ctx.fill();
  }
  // Down hard: two little puffs of dust out to either side of the feet, gone in a third of a second.
  const dust = v.dustAt ? (now - v.dustAt) / 320 : 1;
  if (dust < 1) {
    ctx.fillStyle = `rgba(232,224,210,${(0.7 * (1 - dust)).toFixed(3)})`;
    for (const side of [-1, 1]) {
      ctx.fillRect(Math.round(g.x + side * (6 + 7 * dust) - 1) * z, Math.round(g.y - 2 - 3 * dust) * z, 2 * z, 2 * z);
      ctx.fillRect(Math.round(g.x + side * (3 + 5 * dust)) * z, Math.round(g.y - 4 - 4 * dust) * z, z, z);
    }
  }
  // Helpers stand beside their owner, typing away.
  for (let i = 0; i < Math.min(a.helpers, 3); i++) {
    const side = i % 2 ? 1 : -1;
    const off = (18 + Math.floor(i / 2) * 14) * z * side;
    Common.drawMiniAt(ctx, u, x + off, y + 2 * z, { ...a, id: 'helper:' + a.id }, 'command', (Math.floor(now / 240) + i) % 2, side > 0 ? -1 : 1, now);
  }
  // Carried or falling fast: afterimages in their colour behind them (drawTrail).
  // Carried: hung from the head under the pointer, swinging like a pendulum (Common.swing) as the hand
  // goes and stops; let go, it settles upright in a moment. Turned in whole pixels, never the picture.
  let sway = 0;
  if (v.dragging || v.sw) {
    const dt = v.swT ? (now - v.swT) / 1000 : 1 / 60;
    v.swT = now;
    sway = Common.swing((v.sw = v.sw || {}), f.x, dt, !!v.dragging);
    // Shaken about, they say so (not again for a moment); swung right round, that too.
    if (v.dragging && now - (v.swSaid || 0) > 1600) {
      const round = Math.abs(v.sw.a) > 2.6, hard = Math.abs(v.sw.w) > 7;
      if (round || hard) {
        v.swSaid = now;
        const lines = round ? Common.L(['轉圈圈～！', '世界在轉…', '哇——！'], ['Wheeee!', 'The world is spinning…', 'Whoaaa!'])
          : Common.L(['哇啊啊！', '不要搖啦！', '好暈～', '慢一點！'], ['Whoa!', 'Stop shaking me!', 'So dizzy~', 'Slow down!']);
        say(v, lines[Math.floor(Math.random() * lines.length)]);
      }
    }
    if (!v.dragging && Math.abs(v.sw.a) < 0.02 && Math.abs(v.sw.w) < 0.1) { v.sw = null; v.swT = 0; sway = 0; }
  }
  const fall = v.knock?.a || 0;
  // Turned: knocked over about a foot, or swinging from the head; the afterimages turned as they were.
  const tilt = authored ? null : fall ? { deg: fall, px: 14 + Math.sign(fall) * 7, py: M.H * 2 } : Math.abs(sway) >= 3 ? { deg: sway, px: 14, py: 10 } : null;
  // Carried or falling fast (or swinging fast under a still hand): afterimages in their colour behind them.
  trailOf(v, x, y, pose, frame, now, tilt);
  drawTrail(v, u, now, shown);
  if (tilt) Common.drawMiniTilted(ctx, u, x, y, a, pose, frame, v.facing, now, tilt.deg, tilt.px, tilt.py);
  else Common.drawMiniAt(ctx, u, x, y, a, pose, frame, v.facing, now);
  ctx.globalAlpha = 1;
  const top = (y + (M.H * 2 - 40) * z) / DPR;
  // The name plate goes with their feet (also on the way down).
  return { x: f.x * z / DPR, top, bottom: (f.y - v.drop) * z / DPR };
}

function placeTags(v, pos, now) {
  // Nothing to say while building, or on the way out.
  let b = state.editing || v.leftAt !== null ? null : Common.bubbleFor(v.actor, now);
  // What they said when dropped (the room window shows it as a bubble, like the Mac).
  if (v.shout && now < v.shoutUntil && v.leftAt === null) b = { text: v.shout, cls: '' };
  // The name tag fades with its character.
  const alpha = fadeOf(v, now);
  const op = alpha < 1 ? String(alpha) : '';
  if (v.plate.style.opacity !== op) v.plate.style.opacity = op;
  v.pos = pos;
  state.placeTag?.(v, pos, b, now);
  if (v.plate.style.visibility) v.plate.style.visibility = '';
}

// ---- Effects -----------------------------------------------------------------------

function tileScreen(c) {
  return Iso.project(state.room, (c.x + 0.5) * TU, (c.y + 0.5) * TU, c.z);
}

// A parcel waiting to be opened is where its mate is, in one place at a time: on the floor near them while
// they are in the room, else by the island (isle.js parcelAway). So one that dropped before they came in is
// put down here as they do, and taken up again when they leave.
function layParcels() {
  const mateOf = (id) => { const v = state.views.get(state.parcels.get(id)); return v && v.leftAt === null ? v : null; };
  for (const c of state.fx.filter((o) => o.type === 'chest' && !o.open && !mateOf(o.id))) {
    c.hit.remove();
    state.fx = state.fx.filter((o) => o !== c);
  }
  for (const id of state.parcels.keys()) {
    const v = mateOf(id);
    if (!v || state.fx.some((o) => o.id === id)) continue;
    const here = cellOf(v.cell);
    // A free tile near them that nothing stands in front of (Iso.parcelSpot), not where a mate or another parcel is.
    const taken = new Set([...[...state.views.values()].map((o) => o.cell), ...state.fx.filter((o) => o.type === 'chest').map((o) => o.cell)]);
    const tile = here && Iso.parcelSpot(state.room, state.open, here, taken);
    if (!tile) continue;
    const hit = document.createElement('div');
    hit.className = 'chest-hit';
    hit.title = Common.L('打開包裹', 'Open the parcel');
    const c = { type: 'chest', id, cell: tile.id, x: tile.x, y: tile.y, z: tile.z, open: false, hit, at: Date.now(), hover: false };
    hit.addEventListener('click', () => desk.invoke('chest:open', id));
    hit.addEventListener('pointerenter', () => { c.hover = true; });
    hit.addEventListener('pointerleave', () => { c.hover = false; });
    overlay.append(hit);
    state.fx.push(c);
  }
}

function onFx(f) {
  const v = f.actorId ? state.views.get(f.actorId) : null;
  switch (f.type) {
    case 'input': Common.pressed(); break;
    case 'talk':
      if (v) {
        v.talkTarget = f.targetId;
        v.talkUntil = Date.now() + f.duration;
        v.decideAt = 0;
      }
      break;
    case 'bug': if (v) fight(v, Date.now() + f.duration); break;
    case 'chest':
      state.parcels.set(f.id, f.actorId);
      layParcels();
      break;
    case 'chest-open': {
      state.parcels.delete(f.id);
      const c = state.fx.find((e) => e.id === f.id);
      if (!c || c.open) break;
      Object.assign(c, { open: true, openAt: Date.now(), hover: false });
      c.hit.remove();
      // The room's own sparks (editor.js burst): cardboard and gold flying out of it, a flash on its tile.
      if (!still()) window.RoomSparks?.burst(c.x + 0.5, c.y + 0.5, c.z, PARCEL.bits, { n: 16, sparkle: 4, dust: 5 });
      setTimeout(() => { state.fx = state.fx.filter((e) => e !== c); }, PARCEL.gone);
      break;
    }
    case 'chest-gone': {
      state.parcels.delete(f.id);
      const c = state.fx.find((e) => e.id === f.id);
      c?.hit.remove();
      state.fx = state.fx.filter((e) => e !== c);
      break;
    }
    case 'ufo':
      state.fx.push({ type: 'ufo', start: Date.now() });
      break;
  }
}

// ---- Drawing -----------------------------------------------------------------------

function draw(now) {
  const { room } = state;
  const z = Z();
  ctx.setTransform(1, 0, 0, 1, 0, 0);
  ctx.clearRect(0, 0, canvas.width, canvas.height);

  const active = new Set();
  let meeting = false;
  for (const v of state.views.values()) {
    if (!v.atStation) continue;
    const s = state.spots.find((sp) => spotKey(sp) === v.spot);
    if (s && (v.actor.state === 'work' || v.actor.state === 'wait')) active.add(s.objIndex);
    if (s?.type === 'meeting') meeting = true;
  }
  // The room's light and weather: the clock, or whatever the settings pin them to.
  const hour = hourOf(now);
  const weather = weatherOf(now);
  const frame = Math.floor(now / 250);
  const objState = (i) => ({ frame, active: active.has(i), now, hour, meeting, weather });

  const extra = [];
  for (const v of state.views.values()) {
    if (v.dragging) continue;
    // Sitting characters keep the box of the tile in front, so the sofa or bed stays behind them. Falling,
    // as high up as they are: over what they are higher than, behind what stands in front of them still.
    const up = v.drop > 0 ? v.drop : 0;
    extra.push({ x0: v.x + 0.15, y0: v.y + 0.15, x1: v.x + 0.85, y1: v.y + 0.85, z0: v.z + 0.02 + up, z1: v.z + 40 + up, draw: () => placeTags(v, drawView(v, now), now) });
  }
  for (const v of state.views.values()) if (v.bug) extra.push(bugItem(v, v.bug, z, now));
  for (const c of state.fx) {
    if (c.type !== 'chest') continue;
    extra.push({ x0: c.x + 0.2, y0: c.y + 0.2, x1: c.x + 0.8, y1: c.y + 0.8, z0: c.z + 0.02, z1: c.z + 20, draw: () => {
      const p = tileScreen(c);
      drawParcel(c, p, z, now);
      // (Our own island's room window: where it is on the screen is the window's to say.)
      if (state.placeHit) state.placeHit(c.hit, ((p.x - 16) * z) / DPR, ((p.y - 26) * z) / DPR, (32 * z) / DPR, (28 * z) / DPR);
      else Object.assign(c.hit.style, { left: `${((p.x - 16) * z) / DPR}px`, top: `${((p.y - 26) * z) / DPR}px`, width: `${(32 * z) / DPR}px`, height: `${(28 * z) / DPR}px` });
    } });
  }
  Iso.drawRoom(ctx, room, z, objState, extra);
  drawOrbs(now, z);
  for (const v of state.views.values()) if (v.dragging) placeTags(v, drawView(v, now), now);

  state.fx = state.fx.filter((f) => {
    if (f.type !== 'ufo') return true;
    const t = (now - f.start) / 6000;
    if (t >= 1) return false;
    const x = Math.round((canvas.width / z) * (1 - t) - 32 * t) * z;
    Sprites.drawFxAt(ctx, 2 * z, x, Math.round(4 + Math.sin(t * 12) * 4) * z, 'ufo', Math.floor(now / 200) % 2, -1);
    return true;
  });

  state.onDrawTop?.(ctx, z, now);
}

// ---- A parcel (fx.js chest): it drops in, glows under the pointer, and pops open ----
// The island's parcel (isle.css .critter.chest) in the room's pixels: down from 9 px up with a little
// bounce in 0.45 s; under the pointer brighter with a gold glow; clicked, the lid flies open with a
// swell, the sparks fly, and a moment later it grows a little and fades (RoomStage ParcelLayer).
const PARCEL = {
  bits: ['#d9a670', '#c8925a', '#ffd23f', '#fff6c8'], // cardboard, its shade, the gold inside, a glint
  drop: 450, // ms
  pop: 240,
  hold: 900, // opened: when it starts to go
  out: 350,
  gone: 1300, // gone from the list (hold + out, and a little)
};
// Motion turned down in the system: no drop, no swell, no sparks.
const REDUCED = window.matchMedia?.('(prefers-reduced-motion: reduce)');
const still = () => !!REDUCED?.matches;
// tokens.css --press, cubic-bezier(0.3, 1.5, 0.5, 1): past the end a little, then back.
function pressEase(t) {
  const b = (s, p1, p2) => 3 * (1 - s) * (1 - s) * s * p1 + 3 * (1 - s) * s * s * p2 + s * s * s;
  let lo = 0;
  let hi = 1;
  for (let i = 0; i < 20; i++) { const m = (lo + hi) / 2; if (b(m, 0.3, 0.5) < t) lo = m; else hi = m; }
  return b((lo + hi) / 2, 1.5, 1);
}
// Where the parcel is in its life: how far up (fine px), how big, how strong.
function parcelLook(c, now) {
  if (still()) return { dy: 0, s: 1, a: c.open && now - c.openAt > PARCEL.hold ? 0 : 1 };
  if (!c.open) {
    const t = Math.min(1, (now - c.at) / PARCEL.drop);
    return { dy: -9 * (1 - pressEase(t)), s: 1, a: Math.min(1, t * 3) };
  }
  const age = now - c.openAt;
  if (age < PARCEL.pop) return { dy: 0, s: 1 + 0.18 * Math.sin(Math.PI * (age / PARCEL.pop)), a: 1 };
  if (age < PARCEL.hold) return { dy: 0, s: 1, a: 1 };
  const k = Math.min(1, (age - PARCEL.hold) / PARCEL.out);
  return { dy: 0, s: 1 + 0.3 * (1 - (1 - k) * (1 - k)), a: 1 - k };
}
// The box at its tile (p: the tile's middle on the floor), drawn like the furniture (Iso 'parcel', open:
// active), scaled from where it stands.
function drawParcel(c, p, z, now) {
  const L = parcelLook(c, now);
  if (L.a <= 0) return;
  const sp = Iso.objectSprite('parcel', false, { frame: 0, active: c.open, meeting: false });
  ctx.save();
  ctx.translate(Math.round(p.x) * z, (Math.round(p.y) + Math.round(L.dy)) * z);
  if (L.s !== 1) ctx.scale(L.s, L.s);
  ctx.globalAlpha = L.a;
  // Waiting to be opened: now and then a little hop and a gold glow (Common.beckon), to say "click me".
  const g = c.open || c.hover ? 0 : Common.beckon(now - c.at - PARCEL.drop - 800);
  if (c.hover && !c.open) ctx.filter = `brightness(1.18) drop-shadow(0 0 ${2 * z}px rgba(255,210,63,0.7))`;
  else if (g > 0.01) ctx.filter = `brightness(${1 + 0.25 * g}) drop-shadow(0 0 ${3 * z * g}px rgba(255,210,63,${0.85 * g}))`;
  const hop = g > 0 && !still() ? Math.round(2 * g) : 0;
  ctx.drawImage(sp.canvas, -sp.ax * z, (-8 - sp.ay - hop) * z, sp.canvas.width * z, sp.canvas.height * z);
  ctx.restore();
}

// Glowing orbs drifting around the diorama, like dust in neon light.
// The hour the room shows: the settings can hold it at day, dusk or night, or follow the clock.
function hourOf(now) {
  return { day: 13, dusk: 18, night: 22 }[state.settings?.timeOfDay] ?? new Date(now).getHours();
}
// The weather it shows: the settings' choice, or the seasons' (with the skies pulled from the machine).
function weatherOf(now) {
  const own = (state.progress?.owned || []).filter((id) => id.startsWith('sky:')).map((id) => id.slice(4)).sort();
  return Iso.weatherFor(state.settings?.weather, now, own);
}
// The skies from the machine darken the room as an evening would (Iso.lightFor).
const NIGHT_SKIES = new Set(['aurora', 'fireflies', 'fireworks', 'fullmoon', 'bats', 'meteors', 'lanterns', 'milkyway', 'ufo']);

function drawOrbs(now, z) {
  const S = Iso.size(state.room);
  if (!state.orbs.length) {
    const cols = ['54,249,255', '194,123,255', '255,62,165', '255,200,120'];
    for (let i = 0; i < 9; i++) {
      state.orbs.push({ x: Math.random() * S.w, y: 20 + Math.random() * (S.h - 60), r: 1.5 + Math.random() * 2.5, c: cols[i % cols.length], p: Math.random() * 6.28, sp: 0.3 + Math.random() * 0.5 });
    }
  }
  // After dark they are fireflies, warm and blinking; by day the neon colours dim to drifting motes.
  const hour = hourOf(now);
  const night = hour >= 18 || hour < 6 || NIGHT_SKIES.has(weatherOf(now));
  ctx.save();
  ctx.globalCompositeOperation = 'lighter';
  for (const [i, o] of state.orbs.entries()) {
    const t = now / 1000 * o.sp + o.p;
    const x = (o.x + Math.sin(t) * 10) * z;
    const y = (o.y + Math.cos(t * 0.7) * 8) * z;
    const c = night ? ['255,226,120', '196,255,140'][i % 2] : o.c;
    const k = night ? Math.max(0, Math.sin(t * 2.3 + i)) : 0.6;
    if (k < 0.05) continue;
    const g = ctx.createRadialGradient(x, y, 0, x, y, o.r * 4 * z);
    g.addColorStop(0, `rgba(${c},${0.55 * k})`);
    g.addColorStop(0.35, `rgba(${c},${0.18 * k})`);
    g.addColorStop(1, `rgba(${c},0)`);
    ctx.fillStyle = g;
    ctx.fillRect(x - o.r * 4 * z, y - o.r * 4 * z, o.r * 8 * z, o.r * 8 * z);
    ctx.fillStyle = `rgba(${c},${0.9 * k})`;
    ctx.fillRect(Math.round(x - z), Math.round(y - z), 2 * z, 2 * z);
  }
  ctx.restore();
}

// ---- Mouse --------------------------------------------------------------------------

function canvasPoint(e) {
  // The room window shows the canvas bigger or smaller than its pixels (zoomed in, or whole steps up).
  const r = canvas.getBoundingClientRect();
  const kx = r.width ? canvas.width / r.width : DPR;
  const ky = r.height ? canvas.height / r.height : DPR;
  return { x: (e.clientX - r.left) * kx, y: (e.clientY - r.top) * ky };
}

// Fine-pixel point on the room canvas.
function finePoint(e) {
  const p = canvasPoint(e);
  return { x: p.x / Z(), y: p.y / Z() };
}

// Clicks fall through to the desktop wherever the window is empty.
let ignoring = null;
function setIgnore(ignore) {
  if (ignoring === ignore) return;
  ignoring = ignore;
  desk.send('mouse:ignore', ignore);
}

// Putting a whole room up in place of yours (a blueprint) is billed one way:
// every piece in it must be unlocked, it is paid in full, and what stands now comes down for half
// back. `missing` lists what isn't unlocked yet; `pay` can be negative (money back).
function replaceBill(now, next) {
  const owned = new Set(state.progress?.owned || []);
  const missing = Iso.needsOf(next).filter((k) => Catalog.ITEMS.some((i) => i.id === k) && !owned.has(k));
  // The ground is kept, not taken down: only squares past what you have (and past the free ones) are paid for.
  const had = Math.max(Iso.landCount(now), Iso.landFree([...owned]));
  const total = Iso.roomCost(next, Catalog.priceOf, Infinity) + Math.max(0, Iso.landCount(next) - had) * Catalog.priceOf('land');
  const back = Math.floor(Iso.roomCost(now, Catalog.priceOf, Infinity) / 2);
  return { missing, total, back, pay: total - back, short: total - back > (state.progress?.coins ?? 0) };
}
function missingText(missing, n) {
  const names = missing.slice(0, n).map((id) => Catalog.nameOf(id));
  const more = missing.length > n;
  return Common.L(`還缺：${names.join('、')}${more ? ` 等 ${missing.length} 樣` : ''}`,
    `Missing: ${names.map(Words.english).join(', ')}${more ? ` and more (${missing.length} in all)` : ''}`);
}
// Pays a replaceBill and puts the room up, saved.
function putUpRoom(next, bill) {
  if (bill.pay) {
    state.progress.coins -= bill.pay;
    desk.invoke('coins:spend', bill.pay);
  }
  setRoom(next, { save: true });
}

// Picking a character up, carrying them (device pixels on the canvas) and letting go.
function grab(v, quiet = false) {
  v.dragging = true;
  v.path = [];
  v.drop = 0; v.vy = 0; v.fall0 = 0; v.hops = 0; // caught mid-fall: they hang right at the pointer
  v.knock = null; v.hand = []; v.slide = null; v.flung = null; v.sw = null; v.swT = 0;
  // Picked up: a word as they go up (then shaking them gets more: drawView). (Not coming in from the air.)
  v.swSaid = Date.now();
  if (!quiet) {
    const up = Common.L(['咦？', '要去哪？', '哇，好高！', '放我下來～'], ['Huh?', 'Where to?', 'So high!', 'Put me down~']);
    say(v, up[Math.floor(Math.random() * up.length)]);
  }
  releaseSpot(v);
}
function carry(v, x, y) {
  v.dragX = x;
  v.dragY = y;
  // The last tenth of a second of the hand: how fast it was going when let go (dropAt).
  const now = Date.now();
  (v.hand = v.hand || []).push({ x, y, t: now });
  while (v.hand.length > 2 && now - v.hand[0].t > 100) v.hand.shift();
}

// Afterimages: where they were drawn (device pixels) every 30 ms while carried or falling and moving,
// each fading out over a quarter of a second, flat in their colour, under them.
const TRAIL_MS = Common.TRAIL.ms;
function trailOf(v, x, y, pose, frame, now, tilt = null) {
  const tr = (v.trail = v.trail || []);
  const last = tr[tr.length - 1];
  const turning = tilt && last && Math.abs(tilt.deg - (last.tilt?.deg || 0)) > 8;
  if ((onTop(v) || v.slide || v.knock) && (!last || (now - last.t >= Common.TRAIL.every && (Math.hypot(x - last.x, y - last.y) > 3 * Z() || turning)))) {
    tr.push({ x, y, t: now, pose, frame, facing: v.facing, tilt });
    if (tr.length > Common.TRAIL.keep) tr.shift();
  }
  while (tr.length && now - tr[0].t > TRAIL_MS) tr.shift();
}
function drawTrail(v, u, now, shown) {
  const tr = v.trail;
  if (!tr?.length) return;
  const tint = Common.colorOf(v.actor).main;
  for (const s of tr) {
    const k = 1 - (now - s.t) / TRAIL_MS;
    if (k <= 0) continue;
    ctx.globalAlpha = 0.5 * k * k * shown;
    const t = s.tilt;
    Common.drawMiniTinted(ctx, u, s.x, s.y, v.actor, s.pose, s.frame, s.facing, now, tint, t?.deg || 0, t?.px || 0, t?.py || 0);
  }
  ctx.globalAlpha = shown;
}
// Let go of: they fall at least this far (fine pixels), so it always reads as a fall.
const MIN_FALL = 6;
const GRAVITY = 900; // fine pixels a second, a second
// Where someone let go of with their feet at (hx, hy) (fine pixels) comes down: straight down onto the
// first floor under their feet they can stand on (the middle or either side; past furniture in the way),
// next to the first furniture when there is only furniture below, or, with no floor below at all, the
// floor nearest to their feet on screen.
function landing(hx, hy) {
  const cells = Iso.cells(state.room).list;
  // Only look where there is floor on screen (let go of outside the room: no scan at all).
  let x0 = Infinity, x1 = -Infinity, y0 = Infinity, y1 = -Infinity;
  for (const c of cells) {
    const p = Iso.project(state.room, (c.x + 0.5) * TU, (c.y + 0.5) * TU, c.z);
    x0 = Math.min(x0, p.x - TU - 2); x1 = Math.max(x1, p.x + TU + 2); y0 = Math.min(y0, p.y - TU / 2 - 2); y1 = Math.max(y1, p.y + TU / 2 + 2);
  }
  let blocked = null;
  if (hx + 3 >= x0 && hx - 3 <= x1) {
    const end = Math.min(y1, canvas.height / Z());
    for (let y = Math.max(hy, y0); y <= end; y += 1) {
      // Under the middle of their feet and either side (a thin floor corner is not stepped over).
      const hits = [hx, hx - 3, hx + 3].map((x) => Iso.tileAt(state.room, x, y)).filter(Boolean);
      for (const h of hits) {
        const c = Iso.cellAt(state.room, h.x, h.y, h.f);
        if (c && walkable(c.id)) return c;
      }
      if (!blocked && hits.length) blocked = hits[0];
    }
  }
  if (blocked) return nearestWalkable(blocked.x, blocked.y, Iso.floorZ(state.room, blocked.f));
  let best = null;
  let bestD = Infinity;
  for (const c of cells) {
    if (!walkable(c.id) || c.kind === 'stair') continue;
    const p = Iso.project(state.room, (c.x + 0.5) * TU, (c.y + 0.5) * TU, c.z);
    const d = (p.x - hx) * (p.x - hx) + (p.y - hy) * (p.y - hy);
    if (d < bestD) { bestD = d; best = c; }
  }
  return best;
}
function dropAt(v, x, y) {
  const hx = x / Z();
  const hy = y / Z() + M.feet * 2 - 10; // their feet (drawView's dragging point)
  const spot = landing(hx, hy);
  if (spot) {
    place(v, spot);
    // Straight down: on the tile, slid to right under the hand (as far as the tile goes).
    const o = floorSpeed(hx - feetOf(v).x, 0), m = Math.max(Math.abs(o.a), Math.abs(o.b));
    const k = m > 0.45 ? 0.45 / m : 1;
    v.x += o.a * k; v.y += o.b * k;
    fitIn(v);
  }
  v.path = [];
  v.dragging = false;
  // The fall starts where they hung: as high as they were over the landing (a little at least, and
  // longer the farther they have to go), and any sideways (or upward) difference closes up on the way down.
  const land = feetOf(v);
  const gap = land.y - hy;
  v.drop = Math.max(MIN_FALL, gap, Math.hypot(hx - land.x, gap) / 2);
  v.fall0 = v.drop;
  v.fallDX = hx - land.x;
  v.fallDY = v.drop - gap;
  v.nextWander = Date.now() + 6000;
  // The hand's speed when it let go (fine pixels a second): they keep going with most of it, so on screen
  // they leave the hand as fast as it moved and gravity bends them down from there. Sideways is over the
  // floor; up the screen is half up into the air, half on into the room; down the screen is mostly out
  // toward you, a little faster down. Over the floor at most 14 tiles a second (slideStep in the air:
  // furniture and walls bounce them back). The word comes on landing (landed).
  const h = v.hand || [], h0 = h[0], h1 = h[h.length - 1];
  const dt = h0 && h1 ? (h1.t - h0.t) / 1000 : 0;
  const vx = dt > 0.02 ? (h1.x - h0.x) / Z() / dt : 0, vy = dt > 0.02 ? (h1.y - h0.y) / Z() / dt : 0;
  v.hand = [];
  const fresh = h1 && Date.now() - h1.t < 120;
  const speed = Math.hypot(vx, vy);
  const sx = vx * 0.8, sy = vy * 0.8;
  v.vy = fresh ? clamp(sy < 0 ? sy * 0.5 : sy * 0.3, -360, 300) : 0;
  v.hops = 0;
  // Flung: knocked over on landing.
  if (speed > 380 && fresh) v.knock = { side: Math.sign(vx) || v.facing || 1, a: 0, v: 0, until: 0 };
  const fl = fresh ? floorSpeed(sx, sy < 0 ? sy * 0.5 : sy * 0.7) : { a: 0, b: 0 };
  const fs = Math.hypot(fl.a, fl.b), cap = Math.min(1, 14 / (fs || 1));
  v.slide = fs > 1 ? { a: fl.a * cap, b: fl.b * cap } : null;
  v.flung = null;
}

function applySettings(s) {
  state.settings = s;
  // 卡片背景 (the island's settings card): the room window's sheet darkens along with the card.
  document.body.classList.toggle('card-frost', s.island?.cardBack === 'frost');
  document.body.classList.toggle('card-dark', s.island?.cardBack === 'dark');
  Sprites.useCustoms(s.characters?.customs); Sprites.useDrawings(s.characters?.drawings); Sprites.useFits(s.characters?.fits);
}

function applyProgress(p) {
  state.progress = p;
  window.RoomEditor?.refresh();
  window.RoomWin?.progress(); // the room window's level and route
}

desk.on('actors', syncActors);
// { win }: the room window's frame, open or not, and so on (windows.js tellRoom), for window.js.
desk.on('island', ({ win }) => { if (win) window.RoomWin?.message(win); });
desk.on('settings', applySettings);
desk.on('progress', applyProgress);
desk.on('fx', onFx);
desk.on('room', (room) => {
  const r = Iso.migrate(room);
  if (r && JSON.stringify(r) !== JSON.stringify(state.room)) setRoom(r);
});

Common.onDprChange((dpr) => { DPR = dpr; layout(); });

window.RoomApp = { state, setRoom, sendRoom, replaceBill, missingText, putUpRoom, layout, finePoint, Z,
  canvas, viewport, setIgnore, grab, carry, dropAt, lift, paint, setBubble, fitCanvas, step: fitStep, halfStep, dpr: () => DPR };

desk.invoke('init').then((init) => {
  applySettings(init.settings);
  Common.loadSheets(init.assets);
  applyProgress(init.progress);
  // Older saved rooms are carried over to the grid, keeping their furniture.
  const saved = Iso.migrate(init.room && clone(init.room));
  if (saved) state.room = saved;
  if (saved?.iso !== init.room?.iso || !saved) desk.invoke('room:set', state.room, 'auto');
  layout();
  syncActors(init.actors);
  window.RoomEditor?.refresh();
});

// Any collectable as a picture, 1 fine pixel = 1 px, for the room window's build shelves.
window.__islandIcon = (id) => {
  const [type, key] = String(id).split(/:(.*)/s);
  if (type === 'land' || type === 'bp') return window.__islandThumb?.(type, key) || null;
  const col = Sprites.colorsFor(210);
  const c = document.createElement('canvas');
  const x = c.getContext('2d');
  const size = (w, h) => { c.width = w; c.height = h; x.imageSmoothingEnabled = false; };
  const character = (skin, opts) => { size(Sprites.W * 2, Sprites.H * 2); Sprites.drawCharacterAt(x, 2, 0, 0, skin, 'rest', 0, col, 1, opts); };
  if (type === 'skin') character(key, {});
  else if (type === 'acc' || type === 'accessory') character('office', { accessory: key });
  else if (type === 'mix' || type === 'draw' || type === 'custom') character(id, { prop: false });
  else if (type === 'obj') {
    const sp = Iso.objectSprite(key, false, { frame: 0, active: true, now: Date.now(), hour: 12, meeting: true });
    size(sp.canvas.width, sp.canvas.height);
    x.drawImage(sp.canvas, 0, 0);
  } else if ((type === 'block' && (key === 'stairs' || key === 'spiral')) || (type === 'wall' && key === 'rail')) {
    // Little pictures (src/art/ui): a flight of wooden steps, steps winding round a post, a railing.
    const pic = Art.ui(key);
    size(pic.w, pic.h);
    const img = x.createImageData(pic.w, pic.h);
    img.data.set(pic.data);
    x.putImageData(img, 0, 0);
  } else if (type === 'sky') {
    const ic = Iso.skyIcon(key);
    size(ic.width, ic.height);
    x.drawImage(ic, 0, 0);
  } else if (type === 'block' && Iso.BLOCKS[key]) {
    const sp = Iso.blockSprite(key);
    size(sp.canvas.width, sp.canvas.height);
    x.drawImage(sp.canvas, 0, 0);
  } else if (type === 'floor' || type === 'wall') {
    const f = (type === 'floor' ? Iso.FLOORS : Iso.WALLS)[key];
    size(32, 32);
    x.fillStyle = f?.base || '#888';
    if (type === 'floor') {
      x.beginPath(); x.moveTo(16, 6); x.lineTo(31, 14); x.lineTo(16, 22); x.lineTo(1, 14); x.fill();
    } else {
      x.fillRect(4, 3, 24, 24);
      x.fillStyle = f?.trim || '#444';
      x.fillRect(4, 23, 24, 4);
    }
  } else return null;
  return c.toDataURL('image/png').split(',')[1];
};
let last = performance.now();
let drawn = 0; // when the room was last drawn; 0: not since it was put away
let tickError = '';
// Frames a second, the settings' 效能 (the Mac's RoomPlayer.rate is the same): usually 60 (or 30, or the
// screen's own pace: Infinity here). On battery, with an app full screen and after 5 minutes away
// (windows.js) each has its own, 30, 60 and 30 unless chosen (0: paused; 60 with an app full screen,
// since a full-screen terminal is common and should not slow the room), the lowest when more than one
// applies. The screen's pace while a mate is carried or the room is being built, to keep up with the
// hand (not after 5 minutes away: building, walked off halfway). Paused, it moves at 30 with the
// pointer on it.
const following = () => state.editing || [...state.views.values()].some((v) => v.dragging);
const FPS = { 0: 0, 30: 30, 60: 60, max: Infinity };
function fps() {
  const isl = state.settings?.island || {};
  const pick = (v, usual) => FPS[v ?? usual] ?? FPS[usual];
  const limits = [];
  if (state.battery) limits.push(pick(isl.roomFpsBattery, '30'));
  if (state.fullApp) limits.push(pick(isl.roomFpsFull, '60'));
  if (state.away) limits.push(pick(isl.roomFpsAway, '30'));
  else if (following()) return Infinity;
  const r = limits.length ? Math.min(...limits) : pick(isl.roomFps, '60');
  return r === 0 && state.hovering ? 30 : r;
}
function tick(t) {
  // The next frame is booked first: one bad frame must not leave the room blank for good. With the
  // window closed or minimized (state.hidden, window.js), or wholly under other windows (state.covered),
  // the characters still walk, a step every 40 ms, and nothing is drawn.
  const unseen = state.hidden || state.covered;
  if (unseen) setTimeout(() => tick(performance.now()), 40);
  else requestAnimationFrame(tick);
  // (4 ms short of a frame: 60 on a 60 Hz screen is every beat, 30 on a 120 Hz one every fourth. Paused,
  // only the first picture after it comes out.)
  if (unseen) drawn = 0;
  else if (drawn && t - drawn < 1000 / fps() - 4) return;
  else drawn = t;
  const dt = Math.min(0.05, (t - last) / 1000);
  last = t;
  const now = Date.now();
  try {
    state.onFrame?.(dt, now); // the room window's camera, before the name tags are placed
    updateViews(dt, now);
    if (!unseen) { draw(now); window.RoomCarry?.painted(); }
  } catch (err) {
    // Said once, not sixty times a second.
    if (String(err) !== tickError) console.error(err);
    tickError = String(err);
  }
}
requestAnimationFrame(tick);
// One picture now, whatever the clock says (window.js: the room closing, drawn once more without the ones
// who just took off, before it shrinks into the island).
function paint() {
  try { draw(Date.now()); } catch (err) { console.error(err); }
}
