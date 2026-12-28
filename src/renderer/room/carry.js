/* global desk, RoomApp, RoomWin, Common, Sprites */
// The ones in the air between the island and the room window (a copy of the Mac's CarryLayer.swift; who is
// where is main's, src/main/carry.js):
// - carried out of either: hanging under the pointer, swinging, at the room's size over the room window and
//   the island's elsewhere. Let go on the room window: down from the hand onto the nearest tile below
//   (room.js arrive); anywhere else: they fly to the island's edge and stand there.
// - the room opening: everyone takes off from where they stand by the island and, once the window has grown,
//   flies in and lands. Closing: they fly back from where they stand in it to the island's edge, half to each
//   side; the ones still on the way in turn back. With the card open, or as the ball, they come out of the
//   island growing and go into it shrinking.
// Whoever changes hands is drawn on both sides for a frame or two, alike, never on neither: the island's or
// the room's own picture goes only once ours is there ('drawn'), ours once theirs is ('stood', painted()).
// Drawn on this page, a see-through sheet over the room window's whole screen (windows.js carryTop lifts it
// over every window meanwhile), in a canvas of its own outside <body>, so the window fading as it closes
// doesn't take them along. Points are the sheet's own (CSS pixels from its corner).
(function () {
  const { state } = RoomApp;
  const geo = () => RoomWin.carry;
  const HAND = 3.5; // the hand holds them this many mini pixels down from the top of their box (isle.js HOLD)
  const LINGER_MAX = 600; // ms a landed one stays drawn at most, waiting to hear that the island or the room draws them
  const FRAME = 20; // ms: gone with the next frame
  const INSIDE = 0.3; // coming out of the island or going into it: this much of their size there
  const ARRIVE_MAX = 700; // ms the room has to take one in before the one in the air goes anyway
  const WAIT_MAX = 3000; // the window not grown by then: they fly in anyway
  const RIM = '#1C1C1C'; // the one-pixel dark rim, as the island draws its mates

  const cv = document.createElement('canvas');
  cv.className = 'carry';
  cv.style.cssText = 'position:fixed;left:0;top:0;width:100vw;height:100vh;pointer-events:none;z-index:2147483647';
  document.documentElement.append(cv);
  const ctx = cv.getContext('2d');
  const tmp = document.createElement('canvas');
  const sil = document.createElement('canvas');
  const pic = document.createElement('canvas');
  const fliers = new Map();
  let raf = 0;
  let last = 0;
  let opening = 0; // the room opened (they wait to fly in from then)
  let isle = null; // where the island's mates stand, on the sheet: { x, y, r } (main, 'isle'), while one is held
  let topped = false;

  const dpr = () => window.devicePixelRatio || 1;
  // isle.js unit(1): points a mini pixel of a mate on the island.
  const isleK = () => Math.max(1, Math.floor(2 * dpr() + 1e-6)) / dpr();
  const actorOf = (id) => state.everyone.find((a) => a.id === id) || state.views.get(id)?.actor || null;
  // Where the hand is over feet standing at `feet`, k points a mini pixel.
  const handOver = (feet, k) => ({ x: feet.x, y: feet.y - (Sprites.MINI.H - HAND) * k });

  function flier(id, o) {
    return {
      id, actor: actorOf(id), dir: o.dir < 0 ? -1 : 1, k: o.k > 0 ? o.k : isleK(), hand: { x: o.x, y: o.y }, deg: 0, sw: null,
      held: false, fromIsle: false, waiting: false, toRoom: false, intoRoom: false, flight: null, until: 0,
      a: 1, pose: 'dangle', inside: false, frames: -1,
    };
  }
  // Swinging on from where it was (the island's or the room's pendulum, Common.swing), the hand here.
  function swingOn(f, sw) {
    f.sw = { x: f.hand.x, v: 0, a: +sw?.a || 0, w: +sw?.w || 0, acc: 0 };
    f.deg = (f.sw.a * 180) / Math.PI;
  }

  function add(f) {
    const old = fliers.get(f.id);
    if (old) fliers.delete(old.id);
    fliers.set(f.id, f);
    if (!topped) { topped = true; desk.send('carry', { op: 'top', on: true }); }
    if (!raf) { last = Date.now(); raf = requestAnimationFrame(tick); }
  }
  const remove = (f) => { if (fliers.get(f.id) === f) fliers.delete(f.id); };
  const alive = (f) => fliers.get(f.id) === f;

  // ---- In the hand ----

  // Carried out of the room window (window.js): gone from the room at once, in the hand here.
  function lift(v, p) {
    for (const f of fliers.values()) if (f.held) letGo(f);
    const f = flier(v.id, { x: p.x, y: p.y, dir: v.facing, k: geo().charK() });
    f.actor = v.actor;
    f.held = true;
    swingOn(f, v.sw);
    add(f);
    RoomApp.lift(v.id);
    desk.send('carry', { op: 'lift', id: v.id });
  }
  // Carried off the island (main hands it over; the island's pointer moves it from then: 'move', 'up').
  function hold(m) {
    for (const f of fliers.values()) if (f.held) letGo(f);
    const f = flier(m.id, m);
    f.held = true;
    f.fromIsle = true;
    swingOn(f, m.sw);
    add(f);
  }
  function move(id, p) {
    const f = fliers.get(id);
    if (f?.held && p) f.hand = { x: p.x, y: p.y };
  }
  function up(id, p) {
    const f = fliers.get(id);
    if (!f?.held) return;
    if (p) f.hand = { x: p.x, y: p.y };
    letGo(f);
  }

  async function letGo(f) {
    f.held = false;
    const g = geo();
    const c = g.open() && g.inside(f.hand) ? g.toCanvas(f.hand) : null;
    if (c) {
      intoRoom(f, c);
      desk.send('carry', { op: 'place', id: f.id, room: true });
      return;
    }
    const s = await desk.invoke('carry:spot', { id: f.id, x: f.hand.x, y: f.hand.y }).catch(() => null);
    if (!alive(f)) return;
    if (!s) { remove(f); desk.send('carry', { op: 'place', id: f.id, room: false }); return; }
    toIsle(f, s, 0, { op: 'place', id: f.id, room: false });
  }
  // Down by the island (or into it): then `word` tells main.
  function toIsle(f, s, delay, word) {
    const k = s.in ? s.k * INSIDE : s.k;
    const to = s.in ? middleAt(s.hx, s.hy, k) : { x: s.hx, y: s.hy };
    const dir = !s.in && Number.isFinite(s.x) ? (to.x < f.hand.x ? -1 : 1) : f.dir;
    fly(f, to, k, delay, () => {
      desk.send('carry', { ...word, isleX: s.x, dir });
      if (s.in) remove(f);
      else f.pose = 'rest'; // standing, as the island is about to draw them
    });
    f.dir = dir;
    f.flight.into = !!s.in;
  }
  // The hand of one whose middle is at x, y, k points a mini pixel.
  const middleAt = (x, y, k) => ({ x, y: y - (Sprites.MINI.H / 2 - HAND) * k });

  // Coming down in the room at c (canvas device pixels): the room takes them in once main says they're in
  // it (room.js syncActors -> arrive), and this one goes a moment after (arrived).
  function intoRoom(f, c) {
    f.toRoom = false;
    f.intoRoom = true;
    f.until = Date.now() + ARRIVE_MAX;
    state.arrivals.set(f.id, c);
  }
  function arrived(id) {
    const f = fliers.get(id);
    if (f?.intoRoom) f.inRoom = true;
  }
  // The room has drawn itself (room.js tick): whoever is in it now is on its picture.
  function painted() {
    for (const f of fliers.values()) if (f.intoRoom && f.inRoom) f.until = Math.min(f.until, Date.now() + FRAME);
  }
  // The island has drawn the one who landed there.
  function stood(id) {
    const f = fliers.get(id);
    if (f && !f.held && !f.flight && f.until) f.until = Math.min(f.until, Date.now() + FRAME);
  }

  // ---- The room opening and closing ----

  // Taken off the island where they stood: they wait there, standing, till the window has grown. (Out of the
  // island: not to be seen till they fly.)
  function wait(spots) {
    for (const s of spots || []) {
      if (!s?.id || !Number.isFinite(s.x) || !Number.isFinite(s.y)) continue;
      const f = flier(s.id, s);
      f.waiting = true;
      f.pose = 'rest';
      f.inside = !!s.in;
      if (f.inside) { f.k *= INSIDE; f.hand = middleAt(s.x, s.y, f.k); } else f.frames = 0;
      add(f);
    }
    opening = Date.now();
  }

  function launch() {
    const g = geo();
    // Left to right as they stand, so their ways don't cross; in rows of seven with many.
    const list = [...fliers.values()].filter((f) => f.waiting).sort((a, b) => a.hand.x - b.hand.x);
    const rows = Math.ceil(list.length / 7), late = Math.min(0.07, 0.5 / list.length);
    const W = RoomApp.canvas.width, H = RoomApp.canvas.height;
    list.forEach((f, i) => {
      f.waiting = false;
      if (!g.open() || !(W > 0 && H > 0)) { remove(f); desk.send('carry', { op: 'land', id: f.id }); return; }
      f.pose = 'dangle';
      const row = i % rows, inRow = Math.ceil((list.length - row) / rows);
      const fx = 0.5 + (Math.floor(i / rows) - (inRow - 1) / 2) * 0.09, fy = 0.62 - row * 0.1;
      const c = { x: fx * W, y: fy * H };
      f.toRoom = true;
      fly(f, g.fromCanvas(c.x, c.y), g.charK(), i * late, () => {
        intoRoom(f, c);
        desk.send('carry', { op: 'land', id: f.id });
      });
      f.flight.out = f.inside;
    });
  }

  // The room closing (main, before the window fades): the ones in it fly home from where they stand.
  function closing(ids) {
    const g = geo();
    const want = new Set(ids || []);
    opening = 0;
    const k0 = g.charK();
    const middle = g.fromCanvas(RoomApp.canvas.width / 2, RoomApp.canvas.height * 0.6);
    const back = [];
    // Still waiting, on the way in, or just down in it: they turn back.
    for (const f of [...fliers.values()]) {
      if (!(f.waiting || f.toRoom || (f.intoRoom && want.has(f.id)))) continue;
      // (Not out of the island yet: they just stay in it.)
      if (f.waiting && f.inside) { remove(f); desk.send('carry', { op: 'land', id: f.id }); continue; }
      f.waiting = f.toRoom = f.intoRoom = f.inRoom = false;
      f.until = 0;
      f.flight = null;
      f.pose = 'dangle';
      state.arrivals.delete(f.id);
      RoomApp.lift(f.id);
      back.push(f);
    }
    for (const id of want) {
      if (fliers.has(id)) continue;
      const v = state.views.get(id);
      const feet = v?.pos ? g.fromRoom(v.pos.x, v.pos.bottom) : middle;
      RoomApp.lift(id); // out of the room at once (no fade)
      const f = flier(id, { ...handOver(feet, k0), dir: v?.facing ?? 1, k: k0 });
      if (v) f.actor = v.actor;
      add(f);
      back.push(f);
    }
    // The left half of them to the island's left, the others to its right, the ones farthest out farthest off.
    back.sort((a, b) => a.hand.x - b.hand.x);
    const left = Math.floor(back.length / 2), late = Math.min(0.05, 0.35 / back.length);
    back.forEach((f, n) => home(f, n < left ? 2 * (left - 1 - n) + 1 : 2 * (n - left), n * late));
  }

  // Back to the island's edge, the i-th: sides in turn, the later ones farther out (isle.js landingSpot).
  async function home(f, i, delay) {
    const s = await desk.invoke('carry:spot', { id: f.id, i }).catch(() => null);
    if (!alive(f)) return;
    if (!s) { remove(f); desk.send('carry', { op: 'land', id: f.id }); return; }
    toIsle(f, s, delay, { op: 'land', id: f.id });
  }

  // ---- Flying and drawing ----

  // Held: the room's size on the room window, the island's by the time they are at the island's edge, and in
  // between by how far they are from each (not all at once at the window's edge; CarryLayer heldK). The island
  // not about: all of it over 240 points off the window.
  function heldK(p, g) {
    const room = g.charK(), mini = isleK();
    const dr = g.open() ? g.away(p) : Infinity;
    if (!Number.isFinite(dr)) return mini;
    if (dr <= 0) return room;
    const t = isle ? dr / (dr + Math.max(0, Math.hypot(p.x - isle.x, p.y - isle.y) - isle.r)) : Math.min(1, dr / 240);
    return room + (mini - room) * t;
  }

  function fly(f, to, k1, delay, land) {
    const d = Math.hypot(to.x - f.hand.x, to.y - f.hand.y);
    f.flight = { from: { ...f.hand }, to, k0: f.k, k1, deg0: f.deg, t0: Date.now() + delay * 1000, ms: (0.42 + Math.min(0.3, d / 2400)) * 1000, arc: Math.min(56, d * 0.14), land };
  }

  function tick() {
    raf = 0;
    const now = Date.now();
    const dt = Math.min(0.05, Math.max(0.001, (now - last) / 1000));
    last = now;
    const g = geo();
    if (opening && [...fliers.values()].some((f) => f.waiting) && (g.settled() || now - opening > WAIT_MAX)) {
      opening = 0;
      launch();
    }
    const W = Math.round(window.innerWidth * dpr()), H = Math.round(window.innerHeight * dpr());
    if (cv.width !== W || cv.height !== H) { cv.width = W; cv.height = H; }
    ctx.clearRect(0, 0, cv.width, cv.height);
    const up1 = []; // taken off the island, on the screen here now
    for (const f of [...fliers.values()]) {
      if (f.held) {
        f.k += (heldK(f.hand, g) - f.k) * Math.min(1, dt * 14);
        f.deg = Common.swing(f.sw, f.hand.x, dt, true);
      } else if (f.flight) {
        const fl = f.flight;
        const u = Math.min(1, Math.max(0, (now - fl.t0) / fl.ms));
        const e = 1 - Math.pow(1 - u, 3);
        f.hand = { x: fl.from.x + (fl.to.x - fl.from.x) * e, y: fl.from.y + (fl.to.y - fl.from.y) * e - fl.arc * Math.sin(Math.PI * e) };
        f.k = fl.k0 + (fl.k1 - fl.k0) * e;
        f.deg = fl.deg0 * (1 - e);
        f.a = Math.min(fl.out ? u / 0.18 : 1, fl.into ? (1 - u) / 0.3 : 1);
        if (u >= 1) {
          f.flight = null;
          f.a = 1;
          f.until = now + LINGER_MAX;
          fl.land();
          if (!alive(f)) continue;
        }
      } else if (f.until && now > f.until) {
        remove(f);
        continue;
      }
      if (f.waiting && f.inside) continue;
      draw(f, f.pose, now);
      // Third frame: the first has been on the screen for sure.
      if (f.frames >= 0 && ++f.frames === 3) { f.frames = -1; up1.push(f.id); }
    }
    if (up1.length) desk.send('carry', { op: 'drawn', ids: up1 });
    if (fliers.size) { raf = requestAnimationFrame(tick); return; }
    ctx.clearRect(0, 0, cv.width, cv.height);
    if (topped) { topped = false; desk.send('carry', { op: 'top', on: false }); }
  }

  // Hanging from the hand: the top of the head HAND mini pixels over it (as the island holds them), turned
  // `deg` about it (clockwise), k points a mini pixel, with the island's dark rim. Drawn a whole number of
  // device pixels a mini pixel and, between two sizes, shrunk smoothly from the bigger: standing they are
  // crisp, and growing on the way they don't jump from size to size.
  function draw(f, pose, now) {
    const a = (f.actor ||= actorOf(f.id));
    if (!a) return;
    const D = dpr();
    const want = Math.max(0.2, f.k * D);
    const u = Math.max(1, Math.ceil(want - 0.02));
    const q = Math.abs(want / u - 1) < 0.02 ? 1 : want / u;
    const bw = Sprites.MINI.W * u, bh = Sprites.MINI.H * u;
    const R = Math.ceil(Math.hypot(bw, bh)) + 6 * u; // room all round for any turn (and a hat)
    const S = 2 * R;
    if (tmp.width !== S) for (const c of [tmp, sil, pic]) { c.width = S; c.height = S; }
    const t = tmp.getContext('2d');
    t.clearRect(0, 0, S, S);
    t.imageSmoothingEnabled = false;
    const bx = Math.round(R - bw / 2), by = Math.round(R - HAND * u);
    // (Standing, as the island draws them: asleep when they are.)
    const as = Common.poseFor({ ...a, state: a.state === 'sleep' ? 'sleep' : 'idle' }, { moving: false, dragging: pose === 'dangle', now, atStation: false });
    const frame = as.frame;
    pose = as.pose;
    if (Math.abs(f.deg) >= 3) Common.drawMiniTilted(t, u, bx, by, a, pose, frame, f.dir, now, f.deg, Sprites.MINI.W, HAND * 2);
    else Common.drawMiniAt(t, u, bx, by, a, pose, frame, f.dir, now);
    const s = sil.getContext('2d');
    s.globalCompositeOperation = 'source-over';
    s.clearRect(0, 0, S, S);
    s.drawImage(tmp, 0, 0);
    s.globalCompositeOperation = 'source-in';
    s.fillStyle = RIM;
    s.fillRect(0, 0, S, S);
    const o = Math.max(1, Math.round(D / q));
    const p = pic.getContext('2d');
    p.clearRect(0, 0, S, S);
    for (const [dx, dy] of [[o, 0], [-o, 0], [0, o], [0, -o]]) p.drawImage(sil, dx, dy);
    p.drawImage(tmp, 0, 0);
    ctx.globalAlpha = Math.max(0, Math.min(1, f.a));
    if (q === 1) ctx.drawImage(pic, Math.round(f.hand.x * D - bw / 2) - bx, Math.round(f.hand.y * D - HAND * u) - by); // their box on whole pixels
    else {
      ctx.imageSmoothingEnabled = true;
      ctx.imageSmoothingQuality = 'high';
      ctx.drawImage(pic, f.hand.x * D - R * q, f.hand.y * D - R * q, S * q, S * q);
    }
    ctx.globalAlpha = 1;
  }

  desk.on('carry', (m) => {
    if (!m || typeof m !== 'object') return;
    const held = () => [...fliers.values()].find((f) => f.held && f.fromIsle);
    if (m.op === 'hold' && m.id) hold(m);
    else if (m.op === 'move') { const f = held(); if (f) move(f.id, m); }
    else if (m.op === 'up') { const f = held(); if (f) up(f.id, m); }
    else if (m.op === 'wait') wait(m.spots);
    else if (m.op === 'closing') closing(m.ids);
    else if (m.op === 'stood') stood(m.id);
    else if (m.op === 'isle') isle = Number.isFinite(m.x) && Number.isFinite(m.y) ? { x: m.x, y: m.y, r: Math.max(0, +m.r || 0) } : null;
  });

  // holds: one in the air here (room.js syncActors leaves them out); not the ones coming down into the room.
  window.RoomCarry = { lift, move, up, arrived, painted, holds: (id) => { const f = fliers.get(id); return !!f && !f.intoRoom; } };
})();
