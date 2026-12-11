/* global desk, Sprites, Iso, Catalog, Common */
// Room mode: a little isometric street corner floating above the taskbar. Every character walks (and climbs
// the stairs) to the furniture that matches what it is doing.
let DPR = window.devicePixelRatio || 1;
const TU = Iso.TU;
const SPEED = 2.5; // tiles per second
const M = Sprites.MINI;
const DRAWER_H = 340;
const TOOLBAR_H = 34;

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
const toastEl = document.getElementById('toast');
const coinsEl = document.getElementById('coins');
const levelEl = document.getElementById('level');
const toolbar = document.getElementById('toolbar');
const editorEl = document.getElementById('editor');
// Editor, guild book and settings open in a drawer beside the room, along the taskbar.
const drawer = Drawer.create({
  editor: editorEl,
  onChange: (pane) => {
    if (pane === 'edit' && state.visiting) goHome();
    window.RoomEditor?.setEditing(pane === 'edit');
    layout();
  },
});
document.getElementById('frame').prepend(drawer.el);

const clone = (o) => JSON.parse(JSON.stringify(o));
const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));

const state = {
  room: Iso.starterRoom(),
  zoom: 2,
  settings: null,
  progress: null,
  editing: false,
  open: new Set(), // walkable cell ids
  spots: [],
  claims: new Map(), // spot cell id -> actor id
  views: new Map(),
  fx: [],
  drag: null,
  onDrawTop: null, // editor ghost
  orbs: [],
};
// Device pixels per fine pixel; characters take device pixels per logical pixel (2 fine).
// Never bigger than the screen can hold: a room taller than the screen would hang under the
// taskbar and sit over everything behind it.
function maxZoom() {
  const S = Iso.size(state.room);
  // Inside the island's card: as big as the card can hold, not the screen.
  const lim = state.islandLimit;
  const fitH = Math.floor(((lim ? lim.h : window.screen.availHeight || 800) - TOOLBAR_H - (lim ? 0 : 12)) * DPR / S.h);
  const fitW = Math.floor(((lim ? lim.w : (window.screen.availWidth || 1280) * 0.6)) * DPR / S.w);
  return clamp(Math.min(fitH, fitW), 1, 4);
}
// In the island's card the room is as big as the card holds (the card sets the size, not the zoom buttons).
const Z = () => (state.islandLimit ? maxZoom() : clamp(Math.round(state.zoom) || 2, 1, maxZoom()));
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

function layout() {
  const S = Iso.size(state.room);
  const z = Z();
  // Setting a canvas's size wipes it, even to the size it has: dragging the room window's edge asks
  // for a layout many times a second, and each wipe showed as a blank frame. Only when it changes,
  // and then drawn again at once rather than at the next frame.
  if (canvas.width !== S.w * z || canvas.height !== S.h * z) {
    canvas.width = S.w * z;
    canvas.height = S.h * z;
    ctx.imageSmoothingEnabled = false;
    try { draw(Date.now()); } catch { /* the next frame draws it */ }
  }
  ctx.imageSmoothingEnabled = false;
  // Our own island's room window (window.js) places and sizes the picture itself, and the window.
  if (state.roomwin) {
    rebuildNav();
    state.onLayout?.();
    return;
  }
  const w = canvas.width / DPR;
  const h = canvas.height / DPR;
  canvas.style.width = `${w}px`;
  canvas.style.height = `${h}px`;
  viewport.style.width = `${w}px`;
  viewport.style.height = `${h}px`;
  ctx.imageSmoothingEnabled = false;
  const lim = state.islandLimit;
  const dw = drawer.current ? (lim ? Math.max(0, Math.min(1040, lim.w - w - 6)) : Drawer.widthBeside(w)) : 0;
  drawer.el.style.width = `${dw}px`;
  drawer.el.style.height = `${DRAWER_H}px`;
  desk.invoke('room:resize', { width: w + (dw ? dw + 6 : 0), height: h + TOOLBAR_H, drawerH: dw ? DRAWER_H : 0 })
    .then((gap) => { document.getElementById('roomcol').style.marginBottom = `${gap || 0}px`; });
  rebuildNav();
}

function setRoom(room, { save = false, relayout = true } = {}) {
  state.room = room;
  Iso.resetCells(room);
  if (relayout) layout(); else rebuildNav();
  if (save) {
    clearTimeout(setRoom.timer);
    // This room, not whatever is showing in 400 ms: a visit may have swapped in a friend's by then.
    setRoom.timer = setTimeout(() => desk.invoke('room:set', room), 400);
  }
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

function decide(v, now) {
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
  const bubble = document.createElement('div');
  bubble.className = 'tag bubble hidden';
  overlay.append(plate, bubble);
  const v = {
    id: actor.id, actor, cell: start.id, x: start.x, y: start.y, z: start.z, path: [], spot: null, atStation: false, facing: 1,
    drop: 30, vy: 0, nextWander: Date.now() + 2000, plate, bubble, card: null, fightUntil: 0,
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
  v.card?.remove();
  state.views.delete(v.id);
}

function syncActors(list) {
  const seen = new Set();
  for (const actor of list) {
    seen.add(actor.id);
    const v = state.views.get(actor.id) || createView(actor);
    if (!v) continue;
    v.actor = actor;
    v.plate.textContent = actor.kind === 'user' ? `⭐ ${actor.name}` : actor.name;
    v.plate.classList.toggle('user', actor.kind === 'user');
    v.decideAt = 0;
    v.leftAt = null; // back before they had faded out
  }
  for (const v of [...state.views.values()]) {
    if (seen.has(v.id)) continue;
    // Gone from the list: with fades (the room window turns them on, like the Mac) they stay where they
    // are, fading out, and are dropped after (dropFaded).
    if (!state.fades) removeView(v);
    else if (v.leftAt === null) { v.leftAt = Date.now(); v.path = []; releaseSpot(v); closeCard(v); }
  }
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
const BUBBLE = { charTime: 250, stagger: 25, popTime: 200, lead: 60, sizeTime: 300, outTime: 300, charOut: 120 };
const graphemes = (text) => (typeof Intl !== 'undefined' && Intl.Segmenter
  ? [...new Intl.Segmenter(undefined, { granularity: 'grapheme' }).segment(text)].map((s) => s.segment) : Array.from(text));
// From `from` times its size quickly up to `peak`, then slowly back to 1 (the game's EaseOutElasticScale).
function bounce(t, from, peak) {
  const k = clamp(t, 0, 1);
  if (k < 0.4) return from + (peak - from) * (1 - (1 - k / 0.4) ** 3);
  return peak + (1 - peak) * (1 - (1 - (k - 0.4) / 0.6) ** 2);
}
// Many letters come closer together: a whole line is out within half a second.
const bubbleStep = (n) => (n > 1 ? Math.min(BUBBLE.stagger, 500 / n) : 0);
// How wide the frame leaves room for the words right now: there fast, a touch too far, and back.
function bubbleWide(l, now) {
  const u = clamp((now - l.sized) / BUBBLE.sizeTime, 0, 1) - 1;
  return Math.max(0, l.widthFrom + (l.width - l.widthFrom) * (1 + 2.2 * u * u * u + 1.2 * u * u));
}
function bubbleSpans(v, l, from, now) {
  const step = bubbleStep(l.chars.length - from);
  while (l.words.children.length > from) l.words.lastChild.remove();
  l.born.length = from;
  for (let i = from; i < l.chars.length; i++) {
    const s = document.createElement('span');
    s.textContent = l.chars[i];
    l.words.append(s);
    l.born.push(now + (l.fresh ? BUBBLE.lead : 0) + (i - from) * step);
  }
  l.fresh = false;
  l.width = l.words.offsetWidth;
}
// b: { text, cls } to say, or null. Called every frame; true while the bubble is on screen.
function setBubble(v, b, cls, now) {
  let l = v.line;
  if (b && (!l || l.gone !== null)) {
    // A new one: from a small round to the whole line.
    v.bubble.textContent = '';
    const frame = document.createElement('i');
    const words = document.createElement('b');
    frame.append(words);
    v.bubble.append(frame);
    l = v.line = { text: b.text, chars: graphemes(b.text), born: [], frame, words, width: 0, widthFrom: 0, sized: now, shown: now, gone: null, still: false, fresh: true };
    v.bubble.className = cls;
    bubbleSpans(v, l, 0, now);
  } else if (b && l.text !== b.text) {
    // Another line: the letters it starts with stay put, the rest pop (a dot more pops only the dot).
    const next = graphemes(b.text);
    let same = 0;
    while (same < Math.min(l.chars.length, next.length) && l.chars[same] === next[same]) same += 1;
    l.widthFrom = l.still ? l.width : bubbleWide(l, now);
    l.sized = now;
    l.text = b.text;
    l.chars = next;
    l.still = false;
    bubbleSpans(v, l, same, now);
  } else if (!b && l && l.gone === null) {
    l.gone = now;
    l.widthFrom = l.still ? l.width : bubbleWide(l, now);
    l.width = 0;
    l.sized = now;
    l.still = false;
  }
  if (!l) return false;
  if (b && v.bubble.className !== cls) v.bubble.className = cls; // the colour changes over 0.3 s (room.css)
  if (l.still) return true;
  if (l.gone !== null && now - l.gone >= BUBBLE.outTime) {
    v.line = null;
    v.bubble.textContent = '';
    return false;
  }
  const n = l.chars.length;
  const settled = l.gone === null && now >= Math.max(l.shown + BUBBLE.popTime, (l.born[n - 1] || 0) + BUBBLE.charTime, l.sized + BUBBLE.sizeTime);
  if (settled) {
    for (const s of l.words.children) { s.style.scale = ''; s.style.opacity = ''; }
    l.frame.style.width = '';
    v.bubble.style.scale = '';
    v.bubble.style.opacity = '';
    l.still = true;
    return true;
  }
  // Closing, the last letter goes first, all of them gone before the frame has closed.
  const outStep = n > 1 ? Math.min(BUBBLE.stagger, ((BUBBLE.outTime - BUBBLE.charOut) * 0.6) / (n - 1)) : 0;
  for (let i = 0; i < n; i++) {
    const t = (now - l.born[i]) / BUBBLE.charTime;
    let s = bounce(t, 0.5, 1.3);
    let a = clamp(t * 3, 0, 1);
    if (l.gone !== null) {
      const o = clamp((now - (l.gone + (n - 1 - i) * outStep)) / BUBBLE.charOut, 0, 1);
      s *= 1 - 0.5 * o * o;
      a *= 1 - o;
    }
    const el = l.words.children[i];
    el.style.scale = s.toFixed(3);
    el.style.opacity = a.toFixed(3);
  }
  // The frame: the words keep to the left while it changes width, what sticks out is cut off by it.
  l.frame.style.width = `${bubbleWide(l, now).toFixed(1)}px`;
  const t = (now - l.shown) / BUBBLE.popTime;
  let s = bounce(t, 0.6, 1.1);
  let a = clamp(t * 3, 0, 1);
  if (l.gone !== null) {
    // Still there while the frame narrows; over the second half it shrinks a little and fades.
    const o = clamp(((now - l.gone) / BUBBLE.outTime - 0.45) / 0.55, 0, 1);
    s *= 1 - 0.25 * o * o;
    a *= 1 - o * o;
  }
  v.bubble.style.scale = s.toFixed(3);
  v.bubble.style.opacity = a.toFixed(3);
  return true;
}

// Where a character's feet are, in fine pixels on the room canvas.
function feetOf(v) {
  const spot = v.atStation && state.spots.find((s) => spotKey(s) === v.spot);
  const sit = spot?.sit || [0, 0, 0];
  return Iso.project(state.room, (v.x + 0.5) * TU + sit[0], (v.y + 0.5) * TU + sit[1], v.z + sit[2]);
}

function updateView(v, dt, now) {
  if (v.drop > 0 && !v.dragging) {
    v.vy += 300 * dt;
    v.drop = Math.max(0, v.drop - v.vy * dt);
    if (v.drop === 0) {
      v.vy = 0;
      if (v.fall0 > 0) v.decideAt = now + 400; // landed from the pointer: a moment before heading off
      if (v.flung) { v.slide = v.flung; v.flung = null; } // and on they slide (slideStep)
      v.fall0 = 0;
    }
  }
  // Flung down: knocked over once landed, about the foot on the way they were going, faster and faster,
  // a bump on the floor, lying there a moment, then up again (drawView turns them in whole pixels).
  if (v.knock && !v.dragging && !(v.drop > 0)) {
    const k = v.knock, side = k.side;
    if (!k.until) k.until = now + 1500;
    if (now < k.until) {
      k.v += side * (160 + 1500 * Math.sin((Math.abs(k.a) * Math.PI) / 180)) * dt;
      k.a += k.v * dt;
      if (Math.abs(k.a) >= 90) { k.a = side * 90; k.v = Math.abs(k.v) > 60 ? -k.v * 0.28 : 0; }
    } else {
      k.a -= side * Math.min(Math.abs(k.a), 260 * dt);
      if (!k.a) { v.knock = null; v.decideAt = now + 300; }
    }
    if (v.knock) v.decideAt = Math.max(v.decideAt || 0, now + 400);
  }
  if (v.slide && !v.dragging && !(v.drop > 0)) slideStep(v, dt, now);
  if (!v.dragging && !(v.fall0 > 0) && now >= (v.decideAt || 0)) { // (not while falling from the pointer)
    decide(v, now);
    v.decideAt = now + 400;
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
  if (v.actor.state === 'leaving' && !v.path.length) {
    const d = door();
    if (d && v.cell === d.id) v.gone = true;
  }
  v.moving = moving;
}

// Flung: once down they slide on over the floor (tiles a second, `v.slide`), friction slowing them,
// more of it lying down. What they can't go onto (a wall, furniture, a drop, the edge) bounces them
// back; another character in the way is knocked along like a ball of the same weight, and over if hit
// hard.
function slideStep(v, dt, now) {
  const s = v.slide;
  let sp = Math.hypot(s.a, s.b);
  const fr = (v.knock ? 8 : 6) * dt;
  if (sp <= fr) { v.slide = null; return; }
  s.a *= (sp - fr) / sp; s.b *= (sp - fr) / sp;
  sp -= fr;
  v.path = [];
  v.decideAt = Math.max(v.decideAt || 0, now + 400);
  const f = cellOf(v.cell)?.f || 0;
  const open = (x, y) => { const c = Iso.cellAt(state.room, Math.round(x), Math.round(y), f); return c && walkable(c.id) && Math.abs(c.z - v.z) <= 4 ? c : null; };
  let nx = v.x + s.a * dt, ny = v.y + s.b * dt;
  if (!open(nx, ny)) {
    // Off whichever way is shut: bounce on that axis (both, into a corner).
    const hitX = !open(nx, v.y), hitY = !open(v.x, ny);
    if (hitX || !hitY) { s.a = -s.a * 0.45; nx = v.x; }
    if (hitY || !hitX) { s.b = -s.b * 0.45; ny = v.y; }
    if (sp > 3 && now - (v.bumpAt || 0) > 800) { v.bumpAt = now; say(v, '咚！'); }
  }
  const c = open(nx, ny);
  if (c) { v.x = nx; v.y = ny; v.cell = c.id; v.z = c.z; }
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
      say(o, '哎呀！');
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
function say(v, text) {
  if (state.roomwin) { v.shout = text; v.shoutUntil = Date.now() + 1200; } else floatAt(v, text, 'float-text');
}

// Drawn over everything: carried, or still falling from the pointer.
function onTop(v) {
  return v.dragging || (v.fall0 > 0 && v.drop > 0);
}

// Let go of in the air: how far they still are from the landing on the way down (fine pixels).
function fallOffset(v) {
  if (v.dragging || !(v.fall0 > 0) || !(v.drop > 0)) return { x: 0, y: 0 };
  const k = v.drop / v.fall0; // 1 where they were let go, 0 on the ground
  return { x: v.fallDX * k, y: v.fallDY * k };
}

function drawView(v, now) {
  const a = v.actor;
  const z = Z();
  const u = 2 * z;
  const fighting = now < v.fightUntil;
  let { pose, frame } = Common.poseFor(a, { moving: v.moving, dragging: v.dragging, now, atStation: v.atStation });
  if (v.talking && !v.moving && !v.dragging) {
    pose = 'rest';
    frame = Math.floor(now / 300) % 2;
  }
  if (fighting && !v.moving) {
    pose = 'command';
    frame = Math.floor(now / 200) % 2;
  }
  const g = v.dragging ? { x: v.dragX / z, y: v.dragY / z + M.feet * 2 - 10 } : feetOf(v);
  const o = fallOffset(v);
  const f = { x: g.x + o.x, y: g.y + o.y };
  const anchor = (v.facing > 0 ? M.anchor : M.W - M.anchor) * 2;
  const x = Math.round(f.x - anchor) * z;
  const y = Math.round(f.y - M.feet * 2 - v.drop) * z;
  const shown = fadeOf(v, now) * (v.gone ? 0.4 : 1);
  if (shown < 1) ctx.globalAlpha = shown;
  if (!onTop(v)) {
    // A soft contact shadow (not in the air: carried, or falling from the pointer).
    ctx.fillStyle = 'rgba(20,10,30,0.28)';
    ctx.beginPath();
    ctx.ellipse(g.x * z, g.y * z, 9 * z, 4 * z, 0, 0, Math.PI * 2); // where they stand, or land when falling
    ctx.fill();
  }
  // Helpers stand beside their owner, typing away.
  for (let i = 0; i < Math.min(a.helpers, 3); i++) {
    const side = i % 2 ? 1 : -1;
    const off = (18 + Math.floor(i / 2) * 14) * z * side;
    Common.drawMiniAt(ctx, u, x + off, y + 2 * z, a, 'command', (Math.floor(now / 240) + i) % 2, side > 0 ? -1 : 1, now);
  }
  // Carried or falling fast: afterimages in their colour behind them (drawTrail).
  trailOf(v, x, y, pose, frame, now);
  drawTrail(v, u, now, shown);
  const fall = v.knock?.a || 0;
  if (fall) Common.drawMiniTilted(ctx, u, x, y, a, pose, frame, v.facing, now, fall, 14 + Math.sign(fall) * 7, M.H * 2);
  else Common.drawMiniAt(ctx, u, x, y, a, pose, frame, v.facing, now);
  ctx.globalAlpha = 1;
  if (fighting) {
    const gx = v.facing > 0 ? x + 24 * z : x - 28 * z;
    Sprites.drawFxAt(ctx, u, gx, y + 10 * z, 'bug', Math.floor(now / 200) % 2, v.facing > 0 ? -1 : 1);
  }
  const top = (y + (M.H * 2 - 40) * z) / DPR;
  // The name plate goes with their feet (also on the way down).
  return { x: f.x * z / DPR, top, bottom: (f.y - v.drop) * z / DPR };
}

function placeTags(v, pos, now) {
  // Nothing to say while building, under a card, or on the way out.
  let b = state.editing || v.card || v.leftAt !== null ? null : Common.bubbleFor(v.actor, now);
  // What they said when dropped (the room window shows it as a bubble, like the Mac).
  if (v.shout && now < v.shoutUntil && v.leftAt === null) b = { text: v.shout, cls: '' };
  // The name tag fades with its character.
  const alpha = fadeOf(v, now);
  const op = alpha < 1 ? String(alpha) : '';
  if (v.plate.style.opacity !== op) v.plate.style.opacity = op;
  if (state.placeTag) {
    v.pos = pos;
    state.placeTag(v, pos, b, now);
    return;
  }
  v.plate.style.left = `${pos.x}px`;
  v.plate.style.top = `${pos.bottom + 2}px`;
  if (setBubble(v, b, `tag bubble ${b ? b.cls : ''}`.trim(), now)) {
    v.bubble.style.left = `${pos.x}px`;
    v.bubble.style.top = `${pos.top}px`;
  } else if (!v.bubble.classList.contains('hidden')) v.bubble.classList.add('hidden');
  if (v.card) {
    v.card.style.left = `${clamp(pos.x, 110, viewport.clientWidth - 110)}px`;
    v.card.style.top = `${Math.max(pos.top, 124)}px`;
    if (now >= v.cardUntil) closeCard(v);
    else if (Math.floor(now / 1000) !== v.cardSecond) fillCard(v, now);
  }
  v.pos = pos;
}

// ---- Info card ---------------------------------------------------------------------

function fillCard(v, now) {
  v.cardSecond = Math.floor(now / 1000);
  v.card.replaceChildren();
  const h = document.createElement('h3');
  h.textContent = `${{ user: '⭐', resident: '🏡' }[v.actor.kind] || '🤖'} ${v.actor.name}`;
  v.card.append(h);
  for (const [label, value] of Common.infoRows(v.actor, now)) {
    const row = document.createElement('div');
    row.className = 'row';
    const b = document.createElement('b');
    b.textContent = label;
    const s = document.createElement('span');
    s.textContent = value;
    row.append(b, s);
    v.card.append(row);
  }
}

function openCard(v) {
  for (const o of state.views.values()) closeCard(o);
  v.card = document.createElement('div');
  v.card.className = 'card';
  v.card.addEventListener('mousedown', () => closeCard(v));
  overlay.append(v.card);
  v.cardUntil = Date.now() + 10000;
  fillCard(v, Date.now());
}

function closeCard(v) {
  v.card?.remove();
  v.card = null;
}

// ---- Effects -----------------------------------------------------------------------

function floatAt(v, text, cls) {
  if (!v?.pos) return;
  floatText(v.pos.x, v.pos.top, text, cls);
}

function floatText(x, y, text, cls) {
  const el = document.createElement('div');
  el.className = cls;
  el.textContent = text;
  el.style.position = 'absolute';
  el.style.left = `${x}px`;
  el.style.top = `${y}px`;
  overlay.append(el);
  setTimeout(() => el.remove(), 1600);
}

function showToast(text) {
  toastEl.textContent = text;
  toastEl.classList.remove('hidden');
  clearTimeout(showToast.timer);
  showToast.timer = setTimeout(() => toastEl.classList.add('hidden'), 4500);
}

function tileScreen(c) {
  return Iso.project(state.room, (c.x + 0.5) * TU, (c.y + 0.5) * TU, c.z);
}

function onFx(f) {
  const v = f.actorId ? state.views.get(f.actorId) : null;
  switch (f.type) {
    case 'coins': floatAt(v, `+${f.amount} 🪙`, 'float-coin'); break;
    case 'heart': floatAt(v, '❤️', 'float-text'); break;
    case 'toast': showToast(f.text); break;
    case 'talk':
      if (v) {
        v.talkTarget = f.targetId;
        v.talkUntil = Date.now() + f.duration;
        v.decideAt = 0;
      }
      break;
    case 'bug': if (v) v.fightUntil = Date.now() + f.duration; break;
    case 'chest': {
      if (!v) break;
      const here = cellOf(v.cell);
      const tile = (here && Iso.neighbours(state.room, here).find((o) => walkable(o.id) && o.kind !== 'stair')) || here;
      if (!tile) break;
      const hit = document.createElement('div');
      hit.className = 'chest-hit';
      hit.title = '打開包裹';
      hit.addEventListener('click', () => desk.invoke('chest:open', f.id));
      overlay.append(hit);
      state.fx.push({ type: 'chest', id: f.id, x: tile.x, y: tile.y, z: tile.z, open: false, hit });
      break;
    }
    case 'chest-open': {
      const c = state.fx.find((e) => e.id === f.id);
      if (!c) break;
      c.open = true;
      c.hit.remove();
      const p = tileScreen(c);
      floatText((p.x * Z()) / DPR, ((p.y - 30) * Z()) / DPR, `+${f.coins} 🪙`, 'float-coin');
      setTimeout(() => { state.fx = state.fx.filter((e) => e !== c); }, 1600);
      break;
    }
    case 'chest-gone': {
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
  const weather = Iso.weatherFor(state.settings?.weather, now);
  const frame = Math.floor(now / 250);
  const objState = (i) => ({ frame, active: active.has(i), now, hour, meeting, weather });

  const extra = [];
  for (const v of state.views.values()) {
    if (onTop(v)) continue;
    // Sitting characters keep the box of the tile in front, so the sofa or bed stays behind them.
    extra.push({ x0: v.x + 0.15, y0: v.y + 0.15, x1: v.x + 0.85, y1: v.y + 0.85, z0: v.z + 0.02, z1: v.z + 40, draw: () => placeTags(v, drawView(v, now), now) });
  }
  for (const c of state.fx) {
    if (c.type !== 'chest') continue;
    extra.push({ x0: c.x + 0.2, y0: c.y + 0.2, x1: c.x + 0.8, y1: c.y + 0.8, z0: c.z + 0.02, z1: c.z + 20, draw: () => {
      const p = tileScreen(c);
      Sprites.drawFxAt(ctx, 2 * z, Math.round(p.x - 16) * z, Math.round(p.y - 26) * z, 'chest', c.open ? 1 : 0);
      Object.assign(c.hit.style, { left: `${((p.x - 16) * z) / DPR}px`, top: `${((p.y - 26) * z) / DPR}px`, width: `${(32 * z) / DPR}px`, height: `${(28 * z) / DPR}px` });
    } });
  }
  Iso.drawRoom(ctx, room, z, objState, extra);
  drawOrbs(now, z);
  for (const v of state.views.values()) if (onTop(v)) placeTags(v, drawView(v, now), now);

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

// Glowing orbs drifting around the diorama, like dust in neon light.
// The hour the room shows: the settings can hold it at day, dusk or night, or follow the clock.
function hourOf(now) {
  return { day: 13, dusk: 18, night: 22 }[state.settings?.timeOfDay] ?? new Date(now).getHours();
}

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
  const night = hour >= 18 || hour < 6;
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

function tileAt(e) {
  const p = finePoint(e);
  return Iso.tileAt(state.room, p.x, p.y);
}

function actorAt(e) {
  const p = finePoint(e);
  let hit = null;
  for (const v of state.views.values()) {
    if (v.leftAt !== null) continue; // on the way out: not to be picked up
    const g = feetOf(v);
    const o = fallOffset(v);
    const f = { x: g.x + o.x, y: g.y + o.y };
    if (Math.abs(p.x - f.x) <= 12 && p.y >= f.y - 40 - v.drop && p.y <= f.y - v.drop + 3) {
      if (!hit || v.x + v.y > hit.x + hit.y) hit = v;
    }
  }
  return hit;
}

// A friend's character card dropped (or pasted) onto the room: they join the friends' book and
// move straight in. Any other picture goes to the photo corner to become a character.
async function pictureArrived(bytes) {
  const img = await Pixels.imageOf(bytes);
  const roomCard = await Pixels.readRoomCard(bytes, img);
  if (roomCard) { visit(roomCard); return; }
  const card = await Pixels.readCard(bytes, img);
  if (!card) {
    drawer.open('guild', 'studio');
    const f = [...drawer.el.querySelectorAll('iframe')].find((x) => x.src.includes('/guild/'));
    const send = () => f.contentWindow.postMessage({ photo: bytes }, '*');
    if (f.contentDocument?.readyState === 'complete' && f.contentWindow.location.href.includes('/guild/')) send();
    else f.addEventListener('load', send, { once: true });
    return;
  }
  const name = card.name || '新朋友';
  const saved = await desk.invoke('drawing:save', { name, art: card.art, recipe: card.recipe, friend: true });
  if (saved?.error) { showToast(saved.error); return; }
  const moved = await desk.invoke('resident:add', { name, skin: `draw:${saved.id}` });
  showToast(moved?.error ? `${name} 進了朋友圖鑑（${moved.error}）` : `${name} 搬進來了！`);
}
document.addEventListener('dragover', (e) => {
  if (!e.dataTransfer?.types?.includes('Files')) return;
  e.preventDefault();
  setIgnore(false);
});
document.addEventListener('drop', async (e) => {
  e.preventDefault();
  const file = [...(e.dataTransfer?.files || [])].find((x) => x.type.startsWith('image/'));
  if (file) pictureArrived(new Uint8Array(await file.arrayBuffer()));
});
document.addEventListener('paste', async (e) => {
  if (e.target.tagName === 'INPUT') return;
  const file = [...(e.clipboardData?.files || [])].find((x) => x.type.startsWith('image/'));
  if (file) pictureArrived(new Uint8Array(await file.arrayBuffer()));
});

// Clicks fall through to the desktop wherever the window is empty.
let ignoring = null;
function setIgnore(ignore) {
  if (ignoring === ignore) return;
  ignoring = ignore;
  desk.send('mouse:ignore', ignore);
}
// The drawer's pages say when the mouse is over them (their moves never reach this page), and
// the friends page asks for a room card or hands over one to visit.
window.addEventListener('message', async (e) => {
  if (e.data?.dmHover) setIgnore(false);
  if (e.data?.visitRoom) visit(e.data.visitRoom);
  if (e.data?.makeRoomCard) {
    const card = await roomCard();
    e.source?.postMessage({ roomCard: card }, '*');
  }
});

// ---- Room cards: share your room, visit a friend's -------------------------------------

// A picture of the room as it is (home, never a room being visited) plus the room itself.
async function roomCard() {
  if (state.visiting) return { error: '先回家，才能分享自己的房間' };
  const d = ctx.getImageData(0, 0, canvas.width, canvas.height).data;
  let x0 = canvas.width; let y0 = canvas.height; let x1 = -1; let y1 = -1;
  for (let y = 0; y < canvas.height; y += 2) {
    for (let x = 0; x < canvas.width; x += 2) {
      if (d[(y * canvas.width + x) * 4 + 3] < 16) continue;
      if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y;
    }
  }
  const pic = document.createElement('canvas');
  pic.width = Math.max(1, x1 - x0 + 2);
  pic.height = Math.max(1, y1 - y0 + 2);
  pic.getContext('2d').drawImage(canvas, -x0, -y0);
  const name = state.settings?.userName || '我';
  const card = await Pixels.makeRoomCard({ name, picture: pic, room: clone(state.room) });
  return { name, dataUrl: card.toDataURL('image/png') };
}

// Whatever a card says, only known pieces in sensible amounts get in. The room is rebuilt from the
// fields the engine reads, each one checked, so a broken or crafted card can't hang the drawing,
// spread past the plot, or pass for something cheaper than it is.
function cleanRoom(r) {
  if (!r || r.iso !== 5 || !Array.isArray(r.zones) || !Array.isArray(r.tiles)) return null;
  const known = (table, k) => typeof k === 'string' && Object.hasOwn(table, k);
  const int = (v, lo, hi) => Number.isInteger(v) && v >= lo && v <= hi;
  const biggest = Iso.LAND_MAX;
  const zones = r.zones.slice(0, 64).map((zn) => {
    const z = zn && typeof zn === 'object' ? zn : {};
    const kind = ['street', 'outdoor', 'room', 'water'].includes(z.kind) ? z.kind : 'outdoor';
    const out = {
      name: typeof z.name === 'string' ? z.name.slice(0, 20) : '',
      z: kind === 'water' ? 0 : Math.max(0, Math.min(8 * Iso.STEP_Z, Math.round(Number(z.z)) || 0)),
      kind,
      floor: known(Iso.FLOORS, z.floor) ? z.floor : 'stone',
    };
    if (z.wall !== undefined) out.wall = known(Iso.WALLS, z.wall) ? z.wall : 'brick';
    if (['earth', 'stilts'].includes(z.base)) out.base = z.base;
    for (const k of ['thin', 'rails', 'lights']) if (z[k] === true) out[k] = true;
    if (kind === 'water' && int(z.depth, 8, 64)) out.depth = z.depth;
    // What a layer costs follows what it is drawn as, never a label the card gives it - except a
    // glass house, which looks like a room painted glass but is a dearer block of its own.
    if (z.block === 'glass' && kind === 'room' && !out.thin) out.block = 'glass';
    return out;
  });
  const inPlot = (x, y, n) => int(x, 0, n - 1) && int(y, 0, n - 1);
  const zone = (f) => int(f, 0, zones.length - 1);
  let tiles = [];
  const seen = new Set();
  for (const t of r.tiles.slice(0, 6000)) {
    if (!Array.isArray(t) || !inPlot(t[0], t[1], biggest) || !zone(t[2]) || seen.has(`${t[0]},${t[1]},${t[2]}`)) continue;
    seen.add(`${t[0]},${t[1]},${t[2]}`);
    tiles.push([t[0], t[1], t[2]]);
  }
  const n = biggest;
  const cell = (c) => Array.isArray(c) && inPlot(c[0], c[1], n);
  const flights = (Array.isArray(r.flights) ? r.flights : []).slice(0, 64).filter((fl) => fl && zone(fl.from) && zone(fl.to)
    && ['open', 'solid', 'spiral'].includes(fl.style) && Array.isArray(fl.cells) && fl.cells.length >= 1 && fl.cells.length <= 12
    && fl.cells.every(cell) && cell(fl.bottom) && cell(fl.top))
    .map((fl) => ({ from: fl.from, to: fl.to, style: fl.style, cells: fl.cells.map(([x, y]) => [x, y]), bottom: [fl.bottom[0], fl.bottom[1]], top: [fl.top[0], fl.top[1]] }));
  const objects = (Array.isArray(r.objects) ? r.objects : []).slice(0, 400)
    .filter((o) => o && known(Iso.OBJECTS, o.type) && inPlot(o.x, o.y, n) && (o.f === undefined || zone(o.f)))
    .map((o) => ({ type: o.type, x: o.x, y: o.y, flip: o.flip === true, f: o.f || 0 }));
  // Walls: only on edges of the plot, standing on a known layer, in a known pattern. A card from
  // before walls were built by hand has none listed and keeps the walls it was drawn with.
  const walls = Array.isArray(r.walls) ? r.walls.slice(0, 2000).filter((w) => Array.isArray(w) && ['x', 'y'].includes(w[0])
    && int(w[1], 0, n) && int(w[2], 0, n - 1) && zone(w[3]) && known(Iso.WALLS, w[4])).map((w) => [w[0], w[1], w[2], w[3], w[4]]) : null;
  // Railings: on edges of the plot, standing on a known layer. A card from before they were put up
  // by hand has none listed and keeps the ones it was drawn with.
  const rails = Array.isArray(r.rails) ? r.rails.slice(0, 2000).filter((w) => Array.isArray(w) && ['x', 'y'].includes(w[0])
    && int(w[1], 0, n) && int(w[2], 0, n - 1) && zone(w[3])).map((w) => [w[0], w[1], w[2], w[3]]) : null;
  // Tiles painted on their own: "x,y,f" of a tile that is there, to a known floor.
  const have = new Set(tiles.map((t) => t.join(',')));
  const paint = r.paint && typeof r.paint === 'object'
    ? Object.fromEntries(Object.entries(r.paint).slice(0, 6000).filter(([k, id]) => have.has(k) && known(Iso.FLOORS, id))) : {};
  const room = {
    iso: 5, blueprint: null, zones, tiles, flights, objects, ...(walls ? { walls } : {}), ...(rails ? { rails } : {}), ...(Object.keys(paint).length ? { paint } : {}),
    door: cell(r.door) ? [r.door[0], r.door[1]] : [0, 0],
  };
  // The same checks the editor makes: stairs that lead nowhere and furniture that doesn't fit go.
  Iso.tidy(room);
  return room;
}

let banner = null;
function visit(card) {
  const room = cleanRoom(card.room);
  if (!room) { showToast('這張房間卡讀不出來，請朋友再傳一次'); return; }
  if (drawer.current === 'edit') drawer.close();
  if (!state.visiting) state.visiting = { home: state.room };
  Object.assign(state.visiting, { name: card.name, room });
  try { setRoom(clone(room)); } catch (err) { console.error(err); goHome(); showToast('這個房間蓋不出來，請朋友再傳一次'); return; }
  showBanner();
}

function goHome() {
  if (!state.visiting) return;
  const { home } = state.visiting;
  state.visiting = null;
  banner?.remove();
  banner = null;
  setRoom(home);
}

// Build the same room at home: every piece must be unlocked, and you pay for all of it (what is
// there now is taken down and gives half back), like a blueprint.
// Putting a whole room up in place of yours (a blueprint, a friend's room) is billed one way:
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
const missingText = (missing, n) => `還缺：${missing.slice(0, n).map((id) => Catalog.nameOf(id)).join('、')}${missing.length > n ? ` 等 ${missing.length} 樣` : ''}`;
// Pays a replaceBill and puts the room up, saved.
function putUpRoom(next, bill) {
  if (bill.pay) {
    state.progress.coins -= bill.pay;
    desk.invoke('coins:spend', bill.pay);
  }
  setRoom(next, { save: true });
}

// Build the same room at home, like a blueprint.
function buildLike() {
  const v = state.visiting;
  if (!v) return;
  const bill = replaceBill(v.home, v.room);
  if (bill.missing.length) { showToast(`${missingText(bill.missing, 5)}，抽到才能照著蓋`); return; }
  const coins = state.progress?.coins ?? 0;
  if (bill.short) { showToast(`照著蓋要 ${bill.pay} 🪙（拆掉現在的房子已經退你 ${bill.back} 🪙），手上只有 ${coins} 🪙`); return; }
  if (!window.confirm(`照「${v.name}」的房間蓋要 ${bill.total} 🪙。拆掉你現在的房子會退 ${bill.back} 🪙，所以要付 ${bill.pay} 🪙。要蓋嗎？`)) return;
  const built = clone(v.room);
  state.visiting = null;
  banner?.remove();
  banner = null;
  putUpRoom(built, bill);
  showToast(`照「${v.name}」的房間蓋好了！`);
}

function showBanner() {
  banner?.remove();
  banner = document.createElement('div');
  banner.id = 'visit';
  const v = state.visiting;
  const label = document.createElement('span');
  label.textContent = `參觀「${v.name}」的房間`;
  const copy = document.createElement('button');
  copy.className = 'btn';
  copy.textContent = `照著蓋（${Iso.roomCost(v.room, Catalog.priceOf)} 金幣）`;
  copy.title = '零件都解鎖的話，付錢請人照這樣蓋一間（現在的房子拆掉退一半）';
  copy.addEventListener('click', buildLike);
  const home = document.createElement('button');
  home.className = 'btn primary';
  home.dataset.icon = 'house';
  home.textContent = '回家';
  home.addEventListener('click', goHome);
  banner.append(label, copy, home);
  Icons.fill(banner);
  viewport.append(banner);
}
window.addEventListener('mousemove', (e) => {
  if (state.roomwin) return; // the room window says where clicks go (window.js)
  if (state.drag || winDrag) return setIgnore(false);
  const el = document.elementFromPoint(e.clientX, e.clientY);
  const onRoom = el === canvas || el === viewport || el === overlay;
  if (el && !onRoom && !el.matches?.('#frame, #roomcol, body, html')) return setIgnore(false);
  if (onRoom && state.editing) return setIgnore(false);
  const p = finePoint(e);
  setIgnore(!(Iso.solidAt(state.room, p.x, p.y) || actorAt(e)));
});
// Moving into one of the drawer's frames also counts as leaving this document.
document.addEventListener('mouseleave', (e) => { if (!state.roomwin && !state.drag && !winDrag && !drawer.contains(e.clientX, e.clientY)) setIgnore(true); });

// Picking a character up, carrying them (device pixels on the canvas) and letting go.
function grab(v) {
  v.dragging = true;
  v.path = [];
  v.drop = 0; v.vy = 0; v.fall0 = 0; // caught mid-fall: they hang right at the pointer
  v.knock = null; v.hand = []; v.slide = null; v.flung = null;
  releaseSpot(v);
  closeCard(v);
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
const TRAIL_MS = 260;
function trailOf(v, x, y, pose, frame, now) {
  const tr = (v.trail = v.trail || []);
  const last = tr[tr.length - 1];
  if ((onTop(v) || v.slide) && (!last || (now - last.t >= 30 && Math.hypot(x - last.x, y - last.y) > 3 * Z()))) {
    tr.push({ x, y, t: now, pose, frame, facing: v.facing });
    if (tr.length > 12) tr.shift();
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
    Common.drawMiniTinted(ctx, u, s.x, s.y, v.actor, s.pose, s.frame, s.facing, now, tint);
  }
  ctx.globalAlpha = shown;
}
// Let go of: they fall at least this far (fine pixels), so it always reads as a fall.
const MIN_FALL = 6;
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
  if (spot) place(v, spot);
  v.path = [];
  v.dragging = false;
  // The fall starts where they hung: as high as they were over the landing (a little at least, and
  // longer the farther they have to go), and any sideways (or upward) difference closes up on the way down.
  const land = feetOf(v);
  const gap = land.y - hy;
  v.drop = Math.max(MIN_FALL, gap, Math.hypot(hx - land.x, gap) / 2);
  v.vy = 0;
  v.fall0 = v.drop;
  v.fallDX = hx - land.x;
  v.fallDY = v.drop - gap;
  v.nextWander = Date.now() + 6000;
  // Flung (the hand still going fast when it let go, in fine pixels a second): knocked over on landing.
  const h = v.hand || [], h0 = h[0], h1 = h[h.length - 1];
  const dt = h0 && h1 ? (h1.t - h0.t) / 1000 : 0;
  const vx = dt > 0.02 ? (h1.x - h0.x) / Z() / dt : 0, vy = dt > 0.02 ? (h1.y - h0.y) / Z() / dt : 0;
  v.hand = [];
  const fresh = h1 && Date.now() - h1.t < 120;
  if (Math.hypot(vx, vy) > 380 && fresh) v.knock = { side: Math.sign(vx) || v.facing || 1, a: 0, v: 0, until: 0 };
  // Going fast enough when let go: they slide on once down (a fifth of the throw, at most 7 tiles a
  // second: about 4 tiles at most before friction stops them).
  const fl = fresh ? floorSpeed(vx * 0.2, vy * 0.2) : { a: 0, b: 0 };
  const fs = Math.hypot(fl.a, fl.b), cap = Math.min(1, 7 / (fs || 1));
  v.flung = fs > 1 ? { a: fl.a * cap, b: fl.b * cap } : null;
  const said = ['唉唷！', '咚！', '頭好暈…'][Math.floor(Math.random() * 3)];
  if (state.roomwin) { v.shout = said; v.shoutUntil = Date.now() + 1600; } else floatAt(v, said, 'float-text');
}

canvas.addEventListener('mousedown', (e) => {
  if (state.roomwin || state.editing || e.button !== 0) return;
  const v = actorAt(e);
  if (v) state.drag = { v, sx: e.clientX, sy: e.clientY, moved: false };
});

window.addEventListener('mousemove', (e) => {
  if (state.editing) return;
  const d = state.drag;
  if (d) {
    if (!d.moved && Math.hypot(e.clientX - d.sx, e.clientY - d.sy) > 4) {
      d.moved = true;
      grab(d.v);
    }
    if (d.moved) {
      const p = canvasPoint(e);
      carry(d.v, p.x, p.y);
    }
    return;
  }
  canvas.style.cursor = actorAt(e) ? 'grab' : 'default';
});

window.addEventListener('mouseup', (e) => {
  const d = state.drag;
  if (!d) return;
  state.drag = null;
  if (d.moved) {
    const p = canvasPoint(e);
    dropAt(d.v, p.x, p.y);
  } else if (d.v.card) {
    closeCard(d.v);
  } else {
    openCard(d.v);
  }
});

canvas.addEventListener('dblclick', (e) => {
  if (state.roomwin || state.editing) return;
  const v = actorAt(e);
  if (v) desk.send('actor:pat', v.id);
});

canvas.addEventListener('contextmenu', (e) => {
  if (state.editing) return;
  e.preventDefault();
  const v = actorAt(e);
  if (v) desk.send('actor:menu', v.id);
});

// ---- Moving the window ----------------------------------------------------------------

let winDrag = false;
document.getElementById('grip').addEventListener('mousedown', (e) => {
  if (e.button !== 0) return;
  winDrag = true;
  setIgnore(false);
  desk.send('room:drag', true);
});
window.addEventListener('mouseup', () => {
  if (!winDrag) return;
  winDrag = false;
  desk.send('room:drag', false);
});

// ---- Toolbar & wiring ---------------------------------------------------------------

function setZoom(z) {
  const top = maxZoom();
  if (z > top) showToast('再大螢幕就放不下了');
  desk.invoke('settings:set', { roomZoom: clamp(z, 1, top) });
}

document.getElementById('btn-zoom-in').addEventListener('click', () => setZoom(state.zoom + 1));
document.getElementById('btn-zoom-out').addEventListener('click', () => setZoom(state.zoom - 1));
document.getElementById('btn-focus').addEventListener('click', () => desk.invoke('focus:toggle'));
document.getElementById('btn-guild').addEventListener('click', () => drawer.toggle('guild'));
document.getElementById('btn-settings').addEventListener('click', () => drawer.toggle('settings'));
desk.on('dock:open', ({ pane, tab }) => drawer.open(pane, tab));
document.getElementById('btn-strip').addEventListener('click', () => desk.send('room:hide'));
document.getElementById('btn-quit').addEventListener('click', () => desk.invoke('app:quit'));

// macOS island mode: the room lives in the notch app's card, which places it and puts it away, so no
// dragging it around. Our own island (Windows) leaves the room free in its corner.
const inNotchApp = (s) => s.mode === 'island' && navigator.platform.startsWith('Mac');

function applySettings(s) {
  state.settings = s;
  document.getElementById('grip').hidden = inNotchApp(s);
  document.getElementById('btn-strip').hidden = inNotchApp(s);
  Sprites.useCustoms(s.characters?.customs); Sprites.useDrawings(s.characters?.drawings);
  if (s.roomZoom !== state.zoom) {
    state.zoom = s.roomZoom;
    layout();
  }
}

function applyProgress(p) {
  state.progress = p;
  Common.showPurse(levelEl, coinsEl, p);
  window.RoomEditor?.refresh();
}

desk.on('actors', syncActors);
desk.on('island', ({ limit, win }) => {
  // { win }: our own island's room window (windows.js tellRoom), for window.js.
  if (win) return window.RoomWin?.message(win);
  if (state.roomwin) return; // the room window sizes the room itself
  state.islandLimit = limit || null;
  layout();
});
desk.on('settings', applySettings);
desk.on('progress', applyProgress);
desk.on('fx', onFx);
desk.on('room', (room) => {
  const r = Iso.migrate(room);
  if (state.visiting) { if (r) state.visiting.home = r; return; }
  if (r && JSON.stringify(r) !== JSON.stringify(state.room)) setRoom(r);
});
desk.on('assets', (assets) => {
  Common.loadSheets(assets);
  state.assets = assets;
});

Common.onDprChange((dpr) => { DPR = dpr; layout(); });

window.RoomApp = { state, setRoom, replaceBill, missingText, putUpRoom, layout, tileAt, finePoint, Z, clone, rebuildNav, toolbar, editorEl, drawer,
  canvas, viewport, setIgnore, grab, carry, dropAt, setBubble, dpr: () => DPR };

desk.invoke('init').then((init) => {
  state.settings = init.settings;
  document.getElementById('grip').hidden = inNotchApp(init.settings);
  document.getElementById('btn-strip').hidden = inNotchApp(init.settings);
  if (!state.roomwin) state.islandLimit = init.island?.limit || null;
  Sprites.useCustoms(init.settings.characters?.customs); Sprites.useDrawings(init.settings.characters?.drawings);
  state.zoom = init.settings.roomZoom;
  state.assets = init.assets;
  Common.loadSheets(init.assets);
  applyProgress(init.progress);
  // Older saved rooms are carried over to the grid, keeping their furniture.
  const saved = Iso.migrate(init.room && clone(init.room));
  if (saved) state.room = saved;
  if (saved?.iso !== init.room?.iso || !saved) desk.invoke('room:set', state.room);
  layout();
  syncActors(init.actors);
  window.RoomEditor?.refresh();
});

// ---- Island mode (macOS): the room is hidden; the island app reads characters and a picture of it.
const ISLAND_POSES = [['rest', 8], ['walk', 4], ['sleep', 2], ['done', 2], ['wait', 2]];
const ISLAND_SPEED = { rest: 160, walk: 110, sleep: 1400, done: 200, wait: 250 };
// One actor as a sprite sheet: a row per pose, frames left to right, facing right, 1 fine pixel = 1 px.
window.__islandSprite = (id) => {
  const actor = state.views.get(id)?.actor;
  if (!actor) return null;
  const unit = 2;
  const w = Sprites.W * unit;
  const h = Sprites.H * unit;
  const sheet = document.createElement('canvas');
  sheet.width = w * Math.max(...ISLAND_POSES.map(([, n]) => n));
  sheet.height = h * ISLAND_POSES.length;
  const c = sheet.getContext('2d');
  const poses = {};
  ISLAND_POSES.forEach(([pose, frames], row) => {
    poses[pose] = { row, frames, ms: ISLAND_SPEED[pose] };
    for (let f = 0; f < frames; f++) Common.drawActorAt(c, unit, f * w, row * h, actor, pose, f, 1, { prop: false }, f * ISLAND_SPEED[pose]);
  });
  return { w, h, poses, png: sheet.toDataURL('image/png').split(',')[1] };
};
// Any collectable as a picture, 1 fine pixel = 1 px (the island draws 1 px = 1 point).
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
  } else if (type === 'block' && (key === 'stairs' || key === 'spiral')) {
    // Little pixel pictures: a flight of wooden steps, or steps winding round a post.
    size(32, 32);
    if (key === 'stairs') {
      for (let i = 0; i < 4; i++) {
        x.fillStyle = '#6e4a2c'; x.fillRect(4 + i * 6, 26 - i * 6, 24 - i * 6, 6);
        x.fillStyle = '#b07c4a'; x.fillRect(4 + i * 6, 26 - i * 6, 24 - i * 6, 2);
      }
    } else {
      x.fillStyle = '#5a3c24'; x.fillRect(15, 3, 3, 27);
      const pts = [[18, 27], [21, 22], [17, 17], [9, 13], [12, 8], [17, 4]];
      pts.forEach(([px, py], i) => {
        x.fillStyle = '#6e4a2c'; x.fillRect(px - 5, py, 11, 4);
        x.fillStyle = i % 2 ? '#c08a56' : '#b07c4a'; x.fillRect(px - 5, py, 11, 2);
      });
    }
  } else if (type === 'block' && Iso.BLOCKS[key]) {
    const sp = Iso.blockSprite(key);
    size(sp.canvas.width, sp.canvas.height);
    x.drawImage(sp.canvas, 0, 0);
  } else if (type === 'wall' && key === 'rail') {
    size(32, 32);
    x.fillStyle = '#6e4a2c';
    for (let u = 4; u < 30; u += 6) x.fillRect(u, 10, 3, 16);
    x.fillStyle = '#c08a56';
    x.fillRect(2, 9, 28, 3);
    x.fillRect(2, 17, 28, 2);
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
// Any character as a 32x44 drawing (standing still), for the island's drawing board to start from.
// The drawing box sits over the body box like the guild book's: centred on it, feet on its bottom row.
window.__islandArt = (skin) => {
  const { W: AW, H: AH } = Sprites.ART;
  const c = document.createElement('canvas');
  c.width = Sprites.W * Sprites.RES;
  c.height = Sprites.H * Sprites.RES;
  const x = c.getContext('2d');
  Sprites.drawCharacterAt(x, Sprites.RES, 0, 0, skin, 'rest', 0, Sprites.colorsFor(210), 1, { prop: false });
  const d = x.getImageData(13, 10, AW, AH).data;
  const hex = (i) => `#${[d[i], d[i + 1], d[i + 2]].map((v) => v.toString(16).padStart(2, '0')).join('')}`;
  return Array.from({ length: AW * AH }, (_, i) => (d[i * 4 + 3] > 128 ? hex(i * 4) : null));
};
// A dress-up recipe as it would look, for the island's character studio.
window.__islandRecipe = (recipe) => {
  Sprites.SKINS['mix:__island'] = Sprites.skinFor(recipe || {});
  return window.__islandIcon('mix:__island');
};

// The room as it looks right now (drawn fresh, so a hidden window still gives a current picture).
let lastTick = 0; // when the window's own frame loop last ran (it stops while the window is hidden)
window.__islandRoom = () => {
  const now = Date.now();
  try {
    // Hidden, the room's frame loop sleeps: move everyone along here so the picture is alive.
    if (now - lastTick > 100) {
      const dt = Math.min(0.25, (now - (window.__islandRoom.at || now)) / 1000);
      updateViews(dt, now);
    }
    window.__islandRoom.at = now;
    draw(now);
  } catch { /* the last frame stays */ }
  return canvas.toDataURL('image/png').split(',')[1];
};

let last = performance.now();
let tickError = '';
function tick(t) {
  // The next frame is booked first: one bad frame must not leave the room blank for good.
  requestAnimationFrame(tick);
  const dt = Math.min(0.05, (t - last) / 1000);
  last = t;
  const now = Date.now();
  lastTick = now;
  try {
    state.onFrame?.(dt, now); // the room window's camera, before the name tags are placed
    updateViews(dt, now);
    draw(now);
  } catch (err) {
    // Said once, not sixty times a second.
    if (String(err) !== tickError) console.error(err);
    tickError = String(err);
  }
}
requestAnimationFrame(tick);
