/* global desk, Iso, Catalog, Common, RoomApp, Words */
// Room editor: build on your plot - furniture, plants, blocks and stairs, floors and walls - and
// take things away again. Building costs coins; taking something away gives half back.
(function () {
  const { state } = RoomApp;
  let DPR = window.devicePixelRatio || 1;
  const TU = Iso.TU;
  const canvas = document.getElementById('room');
  // Two modes: building (furniture, blocks, floors, walls, scenery, blueprints by category) and
  // deleting, where whatever is under the mouse turns see-through red and a click takes it away.
  let mode = 'build';
  let doomed = null; // erase mode: { object: i } | { stair: cell } | { block: hit } under the mouse
  let tab = 'furniture';
  let tool = null; // { type, flip, moving?, orig? }
  let hover = null; // { x, y, f, flip } — a floor tile, or a wall spot for wall items
  let storey = 0; // which floor the floor/wall tabs paint
  // Terrain: the layer being built on, the tool, and the first end of a stair being laid.
  // Building: the block in hand (or the stairs tool) and the face under the mouse.
  const build = { block: 'brick', tool: 'block', hover: null };

  // The tabs that are shelves of pieces to put in the room (Iso.shelfOf says which one each is on).
  const SHELVES = new Set(['furniture', 'lights', 'hang', 'yard', 'plants']);
  // In the page's language: a sentence written in place, a name from the data tables, and a refusal of the
  // building rules (Iso answers in Chinese). The English is the Mac's (RoomBuild.swift, IsoModel.swift).
  const { L } = Common;
  const named = (zh) => L(zh, Words.english(zh));
  const why = (zh) => L(zh, Words.refusal(zh));
  const itemName = (id) => named(Catalog.nameOf(id));
  const owned = (type) => (state.progress?.owned || []).filter((id) => id.startsWith(`${type}:`)).map((id) => id.split(':')[1]);
  const owns = (id) => (state.progress?.owned || []).includes(id);
  const price = (id) => Catalog.priceOf(id);
  const coins = () => state.progress?.coins ?? 0;
  const worth = (r) => Iso.roomCost(r, price, Iso.landFree(state.progress?.owned || []));
  const room = () => state.room;
  // A blueprint going up piece by piece (assemble): only its finished house is ever saved or built on.
  let assembling = null;
  const save = () => { assembling?.finish(); RoomApp.setRoom(room(), { save: true, relayout: false }); };
  const still = { frame: 0, active: false, now: Date.now(), hour: 14, meeting: false };

  // ---- Coins ------------------------------------------------------------------------

  // Every change that builds or takes away goes through here. `change(room)` edits the room and
  // returns an error message or nothing. What was added costs its price; what was taken away gives
  // half back (`bill` can say otherwise); `free` for moving furniture about. Without the coins the
  // room goes back as it was.
  function charged(change, { free = false, relayout = true, ok = '', bill = null } = {}) {
    const r = room();
    const before = worth(r);
    // Cached layout and cells are not enumerable, so they stay out of the copy.
    const snapshot = JSON.stringify(r);
    // A change that fails can still have done something first (a new empty layer), so it is undone too.
    const undo = (refused) => {
      for (const k of Object.keys(r)) delete r[k];
      Object.assign(r, JSON.parse(snapshot));
      RoomApp.setRoom(r, { relayout });
      islandNote = refused;
      return false;
    };
    const err = change(r);
    if (err) return undo(why(err));
    const after = worth(r);
    const amount = free ? 0 : bill ? bill(before, after) : after > before ? after - before : -Math.floor((before - after) / 2);
    if (amount > coins()) return undo(tooFew(amount));
    if (amount) {
      state.progress.coins -= amount;
      desk.invoke('coins:spend', amount);
    }
    RoomApp.setRoom(r, { save: true, relayout });
    refresh();
    const note = paid(amount);
    if (ok || note) islandNote = `${ok}${note}`;
    return true;
  }
  const tooFew = (n) => L(`金幣不夠：要 ${n}，手上只有 ${coins()}`, `Not enough coins: it costs ${n} and you have ${coins()}`);
  const paid = (n) => (n > 0 ? L(`（花了 ${n} 金幣）`, ` (spent ${n} coins)`) : n < 0 ? L(`（退回 ${-n} 金幣）`, ` (${-n} coins back)`) : '');
  const locked = (id) => L(`還沒解鎖「${itemName(id)}」，到招募機抽抽看`, `Not unlocked yet: ${itemName(id)}. Try your luck at Recruit`);
  // Ground past what the team's level allows is refused (a plot already wider stays as it is).
  // Without a level (an old engine) there is no cap but the room's own.
  function landRefusal(r, t) {
    const max = state.progress?.landMax;
    if (!t || !max || !Iso.growsPast(r, t.x, t.y, max)) return null;
    const next = Catalog.STAGES.find((s) => s.land > max);
    return next ? L(`地現在最大 ${max}×${max}，團隊 Lv.${next.level} 可以擴到 ${next.land}×${next.land}`, `The plot is ${max}×${max} at most for now. At team Lv.${next.level} it can grow to ${next.land}×${next.land}`)
      : L(`地最大 ${max}×${max}，這邊鋪不出去了`, `The ground can be ${max}×${max} at most: it can't go further this way`);
  }

  // The room window draws its own build bar (window.js, the Mac's) from islandState().
  function refresh() {
    window.RoomWin?.changed();
  }

  // A plot of n x n as a small lawn diamond, bigger for bigger plots.
  function landThumb(n) {
    const c = document.createElement('canvas');
    const W = 60;
    const H = 40;
    c.width = W * DPR;
    c.height = H * DPR;
    c.style.width = `${W}px`;
    c.style.height = `${H}px`;
    const x = c.getContext('2d');
    x.scale(DPR, DPR);
    const s = 2.1 * n;
    const cx = W / 2;
    const cy = H / 2 - 2;
    const top = [[cx, cy - s / 2], [cx + s, cy], [cx, cy + s / 2], [cx - s, cy]];
    x.fillStyle = '#5e3922';
    x.beginPath();
    x.moveTo(cx - s, cy); x.lineTo(cx, cy + s / 2); x.lineTo(cx + s, cy); x.lineTo(cx + s, cy + 4); x.lineTo(cx, cy + s / 2 + 4); x.lineTo(cx - s, cy + 4);
    x.fill();
    x.fillStyle = '#5f9a4a';
    x.beginPath();
    top.forEach(([px, py], i) => (i ? x.lineTo(px, py) : x.moveTo(px, py)));
    x.fill();
    x.strokeStyle = 'rgba(255,255,255,0.18)';
    x.lineWidth = 0.6;
    for (let i = 1; i < n; i++) {
      const t = i / n;
      x.beginPath(); x.moveTo(cx - s + s * t, cy - (s / 2) * t); x.lineTo(cx + s * t, cy + s / 2 - (s / 2) * t); x.stroke();
      x.beginPath(); x.moveTo(cx + s - s * t, cy - (s / 2) * t); x.lineTo(cx - s * t, cy + s / 2 - (s / 2) * t); x.stroke();
    }
    return c;
  }

  // A terrain edit, paid for: the room is re-laid (its size may change) and the result reported.
  const terrain = (edit, ok) => charged(edit, { ok });

  // ---- Sparks: what was just built puffs out dust, chips and a few twinkles -------------

  // Each bit lives in the room's own space (tiles across, pixels up), so it stays put when the
  // room is re-laid around a new block. `at`: when it starts (a wave starts some bits later).
  const bits = [];
  let bitsAt = 0;
  const rnd = (a, b) => a + Math.random() * (b - a);
  function burst(x, y, z, colors, { n = 14, at = 0, spread = 0.7, sparkle = 3, dust = 5, ring = true } = {}) {
    if (RoomApp.quiet) return; // the recorded tour (showreel.js): no sparks over its cuts
    const t0 = performance.now() + at;
    // `ring`: true, or how strong (0..1) for the many small ones of a house going up.
    if (ring) bits.push({ k: 'ring', t0, life: 420, x, y, z, vx: 0, vy: 0, vz: 0, a: ring === true ? 1 : ring });
    for (let i = 0; i < n; i++) {
      const a = rnd(0, Math.PI * 2);
      const v = rnd(0.8, 2.6);
      bits.push({ k: 'chip', t0, life: rnd(550, 950), x: x + rnd(-spread, spread) / 2, y: y + rnd(-spread, spread) / 2, z: z + 3,
        vx: Math.cos(a) * v, vy: Math.sin(a) * v, vz: rnd(70, 140), floor: z, c: colors[i % colors.length], s: Math.random() < 0.4 ? 3 : 2 });
    }
    for (let i = 0; i < dust; i++) {
      const a = (i / dust) * Math.PI * 2 + rnd(-0.3, 0.3);
      bits.push({ k: 'dust', t0, life: rnd(500, 750), x, y, z: z + 1, vx: Math.cos(a) * 1.3, vy: Math.sin(a) * 1.3, vz: 6, c: 'rgba(236,226,206,', s: 3 });
    }
    for (let i = 0; i < sparkle; i++) {
      bits.push({ k: 'star', t0: t0 + rnd(60, 300), life: rnd(600, 1000), x: x + rnd(-0.7, 0.7), y: y + rnd(-0.7, 0.7), z: z + rnd(8, 28),
        vx: 0, vy: 0, vz: rnd(10, 22), c: Math.random() < 0.5 ? '#fff6c8' : '#ffffff', s: 1 });
    }
  }
  // A whole patch at once: the bits roll across it, front tiles last, like it is going up piece by piece.
  function wave(tiles, z, colors, { step = 26, from = null, n = 5, flash = false } = {}) {
    if (!tiles.length) return;
    const o = from || tiles.reduce((m, t) => (t[0] + t[1] < m[0] + m[1] ? t : m), tiles[0]);
    for (const [x, y, tz] of tiles) {
      const d = Math.abs(x - o[0]) + Math.abs(y - o[1]);
      burst(x + 0.5, y + 0.5, tz ?? z, colors, { n, at: d * step, sparkle: Math.random() < 0.3 ? 1 : 0, dust: 2, spread: 0.9, ring: flash });
    }
  }
  // A few colours out of a sprite, for its chips.
  function colorsOf(canvas) {
    const x = canvas.getContext('2d');
    const px = x.getImageData(0, 0, canvas.width, canvas.height).data;
    const out = [];
    for (let i = 0; i < 400 && out.length < 6; i++) {
      const p = (Math.floor(Math.random() * canvas.width * canvas.height)) * 4;
      if (px[p + 3] > 200) out.push(`rgb(${px[p]},${px[p + 1]},${px[p + 2]})`);
    }
    return out.length ? out : ['#d8c7a8'];
  }
  const blockColors = (id) => {
    const b = Iso.BLOCKS[id] || {};
    return [Iso.FLOORS[b.floor]?.base, Iso.WALLS[b.wall]?.base, Iso.WALLS[b.wall]?.trim, b.kind === 'water' ? '#6fc3ff' : null].filter(Boolean);
  };
  function drawBits(ctx, z) {
    const now = performance.now();
    const dt = Math.min(0.05, (now - (bitsAt || now)) / 1000);
    bitsAt = now;
    if (!bits.length) return;
    const r = room();
    for (let i = bits.length - 1; i >= 0; i--) {
      const b = bits[i];
      const age = now - b.t0;
      if (age < 0) continue;
      if (age > b.life) { bits.splice(i, 1); continue; }
      b.x += b.vx * dt;
      b.y += b.vy * dt;
      b.z += b.vz * dt;
      if (b.k === 'chip') {
        b.vz -= 420 * dt;
        if (b.z < b.floor) { b.z = b.floor; b.vz = -b.vz * 0.35; b.vx *= 0.6; b.vy *= 0.6; }
      } else if (b.k === 'dust') { b.vx *= 0.92; b.vy *= 0.92; }
      const q = Iso.project(r, b.x * TU, b.y * TU, b.z);
      const t = age / b.life;
      const px = Math.round(q.x) * z;
      const py = Math.round(q.y) * z;
      if (b.k === 'ring') {
        // A white flash on the tile, then its outline spreading out and fading.
        const k = 0.5 + t * 0.9;
        const pts = [[-k, -k], [k, -k], [k, k], [-k, k]].map(([dx, dy]) => Iso.project(r, (b.x + dx) * TU, (b.y + dy) * TU, b.z));
        ctx.beginPath();
        pts.forEach((p, j) => (j ? ctx.lineTo(p.x * z, p.y * z) : ctx.moveTo(p.x * z, p.y * z)));
        ctx.closePath();
        if (t < 0.35) { ctx.fillStyle = `rgba(255,255,255,${(0.55 * b.a * (1 - t / 0.35)).toFixed(3)})`; ctx.fill(); }
        ctx.strokeStyle = `rgba(255,250,220,${(0.9 * b.a * (1 - t)).toFixed(3)})`;
        ctx.lineWidth = 2 * z;
        ctx.stroke();
        continue;
      }
      if (b.k === 'dust') {
        const s = Math.round(b.s + t * 5) * z;
        ctx.fillStyle = `${b.c}${(0.55 * (1 - t)).toFixed(3)})`;
        ctx.fillRect(px - s / 2, py - s / 2, s, s);
      } else if (b.k === 'star') {
        if (Math.floor(age / 70) % 3 === 2) continue;
        ctx.globalAlpha = 1 - t * t;
        ctx.fillStyle = b.c;
        ctx.fillRect(px, py - 2 * z, z, 5 * z);
        ctx.fillRect(px - 2 * z, py, 5 * z, z);
        ctx.globalAlpha = 1;
      } else {
        ctx.globalAlpha = t > 0.7 ? (1 - t) / 0.3 : 1;
        ctx.fillStyle = b.c;
        ctx.fillRect(px, py, b.s * z, b.s * z);
        ctx.globalAlpha = 1;
      }
    }
  }
  window.RoomSparks = { burst, wave };

  // Floors and walls: a style is painted onto a whole storey (a zone), like in the old editor.
  const zoneTiles = (f) => room().tiles.filter((t) => t[2] === f);
  function paintZone(key, f, id) {
    const zn = room().zones[f];
    if (!zn || zn[key] === id) return false;
    zn[key] = id;
    save();
    const z = Iso.floorZ(room(), f);
    const d = (key === 'floor' ? Iso.FLOORS : Iso.WALLS)[id] || {};
    const cols = [d.base, d.trim, d.base].filter(Boolean);
    const ts = zoneTiles(f);
    if (key === 'floor') wave(ts, z, cols, { n: 4, flash: true });
    else {
      // The walls stand along the back edges of the storey.
      const minX = Math.min(...ts.map((t) => t[0]));
      const minY = Math.min(...ts.map((t) => t[1]));
      const back = ts.filter((t) => t[0] === minX || t[1] === minY);
      wave(back.map(([x, y]) => [x, y, z + 28]), z + 28, cols, { n: 6, step: 34 });
    }
    return true;
  }
  const paint = { floor: null, wall: null }; // the style in hand on the floor / wall shelves
  const RAIL = 'rail'; // the railing, carried on the wall shelf
  // Walls go up one tile edge at a time: the edge pointed at gets a wall of the style in hand, or
  // loses the one standing there if it is the same.
  function wallDown(e) {
    const p = RoomApp.finePoint(e);
    const id = paint.wall;
    if (!id) { islandNote = L('先選一種牆', 'Pick a wall first'); return; }
    if (id === RAIL) {
      // Railings are free and need no unlocking: put one up, or take it down.
      const edge = Iso.edgeAt(room(), p.x, p.y);
      if (!edge) return;
      const had = Iso.railIndex(room(), edge) >= 0;
      if (charged((rr) => Iso.toggleRail(rr, edge), { free: true, ok: had ? L('拆掉欄杆', 'Railing taken down') : L('放了欄杆', 'Railing put up') })) {
        const [mx, my] = edge.plane === 'x' ? [edge.at, edge.u + 0.5] : [edge.u + 0.5, edge.at];
        burst(mx, my, Iso.floorZ(room(), edge.f) + (had ? 4 : 12), ['#8a5a3a', '#c08a56', '#e0b080'], { n: 8, sparkle: had ? 0 : 1, dust: 3 });
      }
      return;
    }
    if (!owns(`wall:${id}`)) { islandNote = locked(`wall:${id}`); return; }
    const edge = Iso.edgeAt(room(), p.x, p.y);
    if (!edge) return;
    const i = Iso.wallIndex(room(), edge);
    const was = i >= 0 ? room().walls[i][4] : null;
    const ok = was === id ? L('拆掉一面牆', 'One wall taken down') : was ? L(`換成「${itemName(`wall:${id}`)}」`, `Now ${itemName(`wall:${id}`)}`) : '';
    if (charged((rr) => Iso.toggleWall(rr, edge, id), { ok, bill: (b, a) => (a > b ? a - b : -Math.floor((b - a) / 2)) })) {
      const z = Iso.floorZ(room(), edge.f);
      const [mx, my] = edge.plane === 'x' ? [edge.at, edge.u + 0.5] : [edge.u + 0.5, edge.at];
      const d = Iso.WALLS[id] || {};
      burst(mx, my, z + (was === id ? 8 : 30), [d.base, d.trim, d.cap].filter(Boolean), { n: 12, sparkle: was === id ? 0 : 2, dust: 5 });
    }
  }
  function paintDown(e) {
    if (tab === 'wall') { wallDown(e); return; }
    const p = RoomApp.finePoint(e);
    const id = paint[tab];
    if (!id) { islandNote = L('先選一樣下面的樣式', 'Pick a style below first'); return; }
    const at = Iso.tileAt(room(), p.x, p.y);
    if (!at) return;
    const name = itemName(`floor:${id}`);
    if (e.shiftKey) {
      // The whole storey: its own style changes and every tile painted on its own there follows.
      const had = !!room().paint && Object.keys(room().paint).some((k) => Number(k.split(',')[2]) === at.f);
      Iso.clearPaint(room(), at.f);
      if (paintZone('floor', at.f, id) || had) {
        if (had) { save(); wave(zoneTiles(at.f), Iso.floorZ(room(), at.f), [Iso.FLOORS[id]?.base].filter(Boolean), { n: 4, flash: true }); }
        const storeyName = named(room().zones[at.f].name || '');
        islandNote = L(`${storeyName || '這層'}整層換成「${name}」了`, `${storeyName || 'This storey'} is now all ${name}`);
      }
    } else if (Iso.paintTile(room(), at.x, at.y, at.f, id)) {
      save();
      const d = Iso.FLOORS[id] || {};
      burst(at.x + 0.5, at.y + 0.5, Iso.floorZ(room(), at.f), [d.base, d.trim, d.base].filter(Boolean), { n: 8, sparkle: 1, dust: 3 });
      islandNote = L(`這格換成「${name}」了`, `This tile is now ${name}`);
    }
  }

  // ---- Canvas interaction -----------------------------------------------------------

  // Where the tool would go under the mouse.
  function target(e) {
    const p = RoomApp.finePoint(e);
    const def = tool && Iso.OBJECTS[tool.type];
    if (def?.wall) {
      const w = Iso.wallAt(room(), p.x, p.y);
      if (!w) return null;
      return { x: w.x, y: w.y, f: w.f, flip: w.flip };
    }
    const t = Iso.tileAt(room(), p.x, p.y, { water: !!def?.onWater });
    return t ? { x: t.x, y: t.y, f: t.f, flip: tool?.flip || false } : null;
  }

  function objectAt(e) {
    const p = RoomApp.finePoint(e);
    const w = Iso.wallAt(room(), p.x, p.y);
    const t = Iso.tileAt(room(), p.x, p.y, { water: true });
    let found = -1;
    room().objects.forEach((o, i) => {
      const def = Iso.OBJECTS[o.type];
      if (!def) return;
      if ((o.f || 0) !== (def.wall ? w?.f : t?.f)) return;
      if (def.wall) {
        if (w && !!o.flip === w.flip && (o.flip ? o.x === w.x : o.y === w.y)) {
          const along = o.flip ? o.y : o.x;
          const at = w.flip ? w.y : w.x;
          if (at >= along && at < along + def.w) found = i;
        }
        return;
      }
      const f = Iso.footprint(o);
      if (t && t.x >= f.x && t.x < f.x + f.w && t.y >= f.y && t.y < f.y + f.d && (found < 0 || !def.flat)) found = i;
    });
    return found;
  }

  // Building: the block face under the mouse, or bare ground when there is none.
  function buildHit(e) {
    const p = RoomApp.finePoint(e);
    const hit = Iso.pickBlock(room(), p.x, p.y);
    if (hit) return hit;
    const g = Iso.pick(room(), p.x, p.y, 0);
    return { ground: true, x: g.x, y: g.y, z: 0 };
  }
  // The stairs that would go in for this face: built on a copy, then the new steps picked out.
  function stairGhost(hit, kind) {
    const r = room();
    const copy = JSON.parse(JSON.stringify(r));
    const err = kind === 'spiral' ? Iso.placeSpiral(copy, hit) : Iso.placeStairs(copy, hit);
    if (err) return { err };
    const had = new Set(Iso.cells(r).list.filter((c) => c.kind === 'stair').map((c) => `${c.x},${c.y}`));
    return { room: copy, steps: Iso.cells(copy).list.filter((c) => c.kind === 'stair' && !had.has(`${c.x},${c.y}`)) };
  }
  // Every tile stairs of this kind could start from, worked out once per layout: a top no solid
  // block covers, with something higher beside it to climb to.
  let spots = { key: '', list: [] };
  function stairSpots(kind) {
    const r = room();
    const lay = Iso.derive(r);
    const key = `${lay.id}|${kind}`;
    if (spots.key === key) return spots.list;
    const busy = new Set(Iso.cells(r).list.filter((c) => c.kind === 'stair').map((c) => `${c.x},${c.y}`));
    const list = [];
    for (const [x, y, f] of r.tiles) {
      const zn = r.zones[f];
      if (!zn || zn.kind === 'water' || busy.has(`${x},${y}`) || lay.higher(x, y, zn.z)) continue;
      const hit = { x, y, f, z: zn.z, face: 'top' };
      const plan = kind === 'spiral' ? Iso.spiralPlan(r, hit) : Iso.stairPlan(r, hit);
      if (typeof plan !== 'string') list.push({ x, y, z: zn.z });
    }
    spots = { key, list };
    return list;
  }
  const targetOf = (hit) => (hit?.ground ? { x: hit.x, y: hit.y, z: 0 } : Iso.blockTarget(hit));

  function terrainDown(e) {
    const hit = buildHit(e);
    if (e.button !== 0) return;
    if (build.tool === 'stairs' || build.tool === 'spiral') {
      const steps = stairGhost(hit, build.tool).steps || [];
      const done = terrain((rr) => (build.tool === 'spiral' ? Iso.placeSpiral(rr, hit) : Iso.placeStairs(rr, hit)), build.tool === 'spiral' ? L('旋轉樓梯蓋好了', 'Spiral stairs built') : L('樓梯蓋好了', 'Stairs built'));
      if (done) steps.forEach((c, i) => burst(c.x + 0.5, c.y + 0.5, c.z, ['#b08a5e', '#8a6844', '#d9c3a0'], { n: 8, at: i * 55, sparkle: 1, dust: 3 }));
      return;
    }
    const t = targetOf(hit);
    if (terrain((rr) => landRefusal(rr, t) || Iso.placeBlock(rr, build.block, t), '') && t) {
      const tz = Iso.BLOCKS[build.block]?.kind === 'water' ? 0 : t.z;
      burst(t.x + 0.5, t.y + 0.5, tz, blockColors(build.block), { n: 16, sparkle: 3, dust: 6 });
    }
  }

  // Erase mode: what a click would take away, and taking it.
  function eraseHit(e) {
    const p = RoomApp.finePoint(e);
    return Iso.pickAt(room(), p.x, p.y, () => still);
  }
  let eraseMove = null;
  function eraseDown(e) {
    const d = eraseHit(e);
    if (!d) return;
    {
      const r = room();
      const o = d.object !== undefined ? r.objects[d.object] : null;
      const at = o ? { x: o.x + 0.5, y: o.y + 0.5, z: Iso.floorZ(r, o.f || 0) } : d.stair ? { x: d.stair.x + 0.5, y: d.stair.y + 0.5, z: d.stair.z } : { x: d.block.x + 0.5, y: d.block.y + 0.5, z: d.block.z };
      const cols = o && Iso.OBJECTS[o.type] ? colorsOf(Iso.objectSprite(o.type, o.flip, still).canvas) : ['#9a9184', '#bdb3a3', '#7a7266'];
      setTimeout(() => burst(at.x, at.y, at.z, cols, { n: 12, sparkle: 0, dust: 7 }), 0);
    }
    if (d.object !== undefined) {
      const name = itemName(`obj:${room().objects[d.object]?.type}`);
      charged((rr) => { rr.objects.splice(d.object, 1); }, { relayout: false, ok: L(`已刪除：${name}`, `Removed: ${name}`) });
    } else if (d.stair) {
      terrain((rr) => { Iso.removeFlightAt(rr, d.stair.x, d.stair.y); }, L('已刪除樓梯', 'Stairs removed'));
    } else {
      terrain((rr) => Iso.removeBlock(rr, d.block), L('已拆掉一格', 'One block removed'));
    }
    doomed = eraseHit(e);
  }

  canvas.addEventListener('mousemove', (e) => {
    if (!state.editing) return;
    if (mode === 'erase') {
      // Picking reads sprite pixels, so at most once a frame.
      const pending = !eraseMove;
      eraseMove = e;
      if (pending) {
        requestAnimationFrame(() => {
          if (eraseMove && mode === 'erase') {
            doomed = eraseHit(eraseMove);
          }
          canvas.style.cursor = doomed ? 'pointer' : '';
          eraseMove = null;
        });
      }
      return;
    }
    if (tab === 'terrain') {
      build.hover = buildHit(e);
      build.stairs = build.tool === 'stairs' || build.tool === 'spiral' ? stairGhost(build.hover, build.tool) : null;
      return;
    }
    if (tab === 'wall') {
      const p = RoomApp.finePoint(e);
      const edge = Iso.edgeAt(room(), p.x, p.y);
      hover = edge ? { edge } : null;
      canvas.style.cursor = edge && paint.wall ? 'pointer' : '';
      return;
    }
    if (tab === 'floor') {
      const p = RoomApp.finePoint(e);
      const at = Iso.tileAt(room(), p.x, p.y);
      hover = at ? (e.shiftKey ? { zone: at.f } : { tile: at }) : null;
      canvas.style.cursor = at && paint[tab] ? 'pointer' : '';
      return;
    }
    hover = tool ? target(e) : { pick: objectAt(e) };
  });
  canvas.addEventListener('mouseleave', () => { hover = null; build.hover = null; doomed = null; });

  // Whatever is being carried goes back where it was. Every way of letting go of a tool comes
  // through here, or the piece in hand would simply be gone.
  function cancelMove() {
    if (tool?.moving) {
      room().objects.push({ type: tool.type, ...tool.orig });
      RoomApp.setRoom(room(), { relayout: false });
    }
    tool = null;
  }

  canvas.addEventListener('mousedown', (e) => {
    if (!state.editing) return;
    assembling?.finish();
    if (mode === 'erase') { if (e.button === 0 || e.button === 2) eraseDown(e); return; }
    if (tab === 'terrain') { terrainDown(e); return; }
    if (tab === 'floor' || tab === 'wall') { if (e.button === 0) paintDown(e); return; }
    const r = room();
    if (e.button === 2) {
      if (tool) {
        cancelMove();
        save();
      } else {
        const i = objectAt(e);
        if (i >= 0) charged((rr) => { rr.objects.splice(i, 1); }, { relayout: false, ok: L('已刪除', 'Removed') });
      }
      refresh();
      return;
    }
    if (e.button !== 0) return;
    if (tool) {
      const t = target(e);
      if (t && Iso.canPlace(r, tool.type, t.x, t.y, t.flip, t.f)) {
        const moving = tool.moving;
        const placed = charged((rr) => { rr.objects.push({ type: tool.type, x: t.x, y: t.y, flip: t.flip, f: t.f }); }, { free: moving, relayout: false });
        if (placed) {
          const def = Iso.OBJECTS[tool.type];
          const fp = Iso.footprint({ type: tool.type, x: t.x, y: t.y, flip: t.flip });
          const h = Iso.floorZ(r, t.f) + (def?.wall ? 26 : 0);
          burst(fp.x + fp.w / 2, fp.y + fp.d / 2, h, colorsOf(Iso.objectSprite(tool.type, t.flip, still).canvas), { n: moving ? 6 : 12, sparkle: moving ? 1 : 3, dust: def?.wall ? 0 : 5 });
        }
        if (placed && moving) tool = null;
        refresh();
      }
      return;
    }
    const i = objectAt(e);
    if (i >= 0) {
      const [o] = r.objects.splice(i, 1);
      tool = { type: o.type, flip: !!o.flip, moving: true, orig: { x: o.x, y: o.y, flip: !!o.flip, f: o.f || 0 } };
      tab = Iso.shelfOf(o.type) || 'furniture';
      // Not saved while it is in hand: quitting halfway leaves it where it stood.
      RoomApp.setRoom(r, { relayout: false });
      refresh();
    }
  });

  canvas.addEventListener('contextmenu', (e) => { if (state.editing) e.preventDefault(); });
  window.addEventListener('keydown', (e) => {
    if (!state.editing || !tool) return;
    if (e.key === 'r' || e.key === 'R') tool.flip = !tool.flip;
    if (e.key === 'Escape') {
      cancelMove();
      save();
      refresh();
    }
  });

  // A see-through block from z0 down to z1 at tile (x, y), in device pixels.
  function ghost(ctx, z, x, y, z0, z1, color) {
    const P = (px, py, pz) => { const q = Iso.project(room(), px * TU, py * TU, pz); return [q.x * z, q.y * z]; };
    const faces = [
      [P(x, y, z0), P(x + 1, y, z0), P(x + 1, y + 1, z0), P(x, y + 1, z0)],
      [P(x, y + 1, z0), P(x + 1, y + 1, z0), P(x + 1, y + 1, z1), P(x, y + 1, z1)],
      [P(x + 1, y, z0), P(x + 1, y + 1, z0), P(x + 1, y + 1, z1), P(x + 1, y, z1)],
    ];
    ctx.fillStyle = color;
    ctx.strokeStyle = 'rgba(255,255,255,0.7)';
    ctx.lineWidth = Math.max(1, z / 2);
    for (const f of faces) {
      ctx.beginPath();
      f.forEach(([px, py], i) => (i ? ctx.lineTo(px, py) : ctx.moveTo(px, py)));
      ctx.closePath();
      ctx.fill();
      ctx.stroke();
    }
  }

  // A bright outline round the top of tile (x, y) at height h.
  function outline(ctx, z, x, y, h) {
    const P = (px, py) => { const q = Iso.project(room(), px * TU, py * TU, h); return [q.x * z, q.y * z]; };
    ctx.strokeStyle = '#ffffff';
    ctx.lineWidth = Math.max(1, z);
    ctx.beginPath();
    [P(x, y), P(x + 1, y), P(x + 1, y + 1), P(x, y + 1)].forEach(([px, py], i) => (i ? ctx.lineTo(px, py) : ctx.moveTo(px, py)));
    ctx.closePath();
    ctx.stroke();
  }

  // Diamond outline of a footprint, in device pixels.
  function diamond(ctx, z, f, h, color) {
    const pts = [[f.x, f.y], [f.x + f.w, f.y], [f.x + f.w, f.y + f.d], [f.x, f.y + f.d]].map(([x, y]) => Iso.project(room(), x * TU, y * TU, h));
    ctx.fillStyle = color;
    ctx.beginPath();
    pts.forEach((p, i) => (i ? ctx.lineTo(p.x * z, p.y * z) : ctx.moveTo(p.x * z, p.y * z)));
    ctx.closePath();
    ctx.fill();
  }

  // Ghost preview, drawn on top of the room.
  state.onDrawTop = (ctx, z) => {
    drawBits(ctx, z);
    if (!state.editing) return;
    if (mode === 'erase') {
      drawDoomed(ctx, z);
      return;
    }
    if (tab === 'terrain') {
      const h = build.hover;
      const r = room();
      if (build.tool === 'stairs' || build.tool === 'spiral') {
        // Where they can go at all, glowing, so there is no guessing.
        const glow = 0.22 + 0.1 * Math.sin(Date.now() / 220);
        for (const sp of stairSpots(build.tool)) diamond(ctx, z, { x: sp.x, y: sp.y, w: 1, d: 1 }, sp.z, `rgba(110,230,130,${glow.toFixed(3)})`);
      }
      if (!h) return;
      if (build.tool === 'stairs' || build.tool === 'spiral') {
        // The steps themselves, see-through, or the tile in red with why they can't go there.
        const g = build.stairs;
        if (g?.steps?.length) {
          ctx.save();
          ctx.globalAlpha = 0.65;
          for (const c of g.steps) Iso.blit(ctx, g.room, Iso.stairSprite(c, g.room), c.x * TU, c.y * TU, c.z, z);
          ctx.restore();
          for (const c of g.steps) outline(ctx, z, c.x, c.y, c.z);
        } else if (g?.err) {
          if (!h.ground && !h.stair) ghost(ctx, z, h.x, h.y, h.z, h.z - 2, 'rgba(235,60,80,0.45)');
        }
        return;
      }
      // The block in hand, see-through, exactly where it would land, with its tile outlined.
      const t = targetOf(h);
      if (!t) return;
      const b = Iso.BLOCKS[build.block];
      const tz = b.kind === 'water' ? 0 : t.z;
      // Up in the air it is hard to tell which square a block is over: a shadow on whatever lies
      // below it, lines down from its corners to that shadow, and which layer it lands on.
      if (tz > 0) {
        const below = Math.max(0, ...Iso.derive(r).tilesAt(t.x, t.y).map((q) => q.z).filter((q) => q < tz));
        const bottom = b.thin ? tz - Iso.SLAB : tz - Iso.STEP_Z;
        const P = (x, y, zz) => { const q = Iso.project(r, x * TU, y * TU, zz); return [q.x * z, q.y * z]; };
        diamond(ctx, z, { x: t.x, y: t.y, w: 1, d: 1 }, below, 'rgba(20,16,40,0.35)');
        if (bottom > below + 1) {
          ctx.save();
          ctx.strokeStyle = 'rgba(255,255,255,0.75)';
          ctx.lineWidth = Math.max(1, z / 2);
          ctx.setLineDash([3 * z, 3 * z]);
          ctx.beginPath();
          for (const [cx, cy] of [[t.x, t.y + 1], [t.x + 1, t.y + 1], [t.x + 1, t.y]]) {
            const [x0, y0] = P(cx, cy, bottom);
            const [x1, y1] = P(cx, cy, below);
            ctx.moveTo(x0, y0);
            ctx.lineTo(x1, y1);
          }
          ctx.stroke();
          ctx.restore();
        }
        outline(ctx, z, t.x, t.y, below);
        const [lx, ly] = P(t.x + 1, t.y, tz);
        const label = L(`第 ${Math.round(tz / Iso.STEP_Z)} 層`, `Level ${Math.round(tz / Iso.STEP_Z)}`);
        ctx.save();
        ctx.font = `bold ${Math.round(6 * z)}px sans-serif`;
        const w = ctx.measureText(label).width + 6 * z;
        ctx.fillStyle = 'rgba(20,16,40,0.8)';
        ctx.fillRect(lx + 4 * z, ly - 8 * z, w, 10 * z);
        ctx.fillStyle = '#ffe28a';
        ctx.textBaseline = 'middle';
        ctx.fillText(label, lx + 7 * z, ly - 3 * z);
        ctx.restore();
      }
      ctx.save();
      ctx.globalAlpha = 0.6;
      Iso.blit(ctx, r, Iso.blockSprite(build.block), t.x * TU, t.y * TU, tz, z);
      ctx.restore();
      outline(ctx, z, t.x, t.y, tz);
      return;
    }
    if (!hover) return;
    const r = room();
    if (hover.edge) {
      // The wall a click would put up (in its colours) or take down (red), standing on the edge.
      const e = hover.edge;
      const h0 = Iso.floorZ(r, e.f);
      const rail = paint.wall === RAIL;
      const i = Iso.wallIndex(r, e);
      const gone = rail ? Iso.railIndex(r, e) >= 0 : i >= 0 && r.walls[i][4] === paint.wall;
      const d = rail ? { base: '#c08a56' } : Iso.WALLS[paint.wall] || {};
      const tall = rail ? 16 : 64;
      const P = (x, y, zz) => { const q = Iso.project(r, x * TU, y * TU, zz); return [q.x * z, q.y * z]; };
      const [a, b] = e.plane === 'x' ? [[e.at, e.u], [e.at, e.u + 1]] : [[e.u, e.at], [e.u + 1, e.at]];
      const pts = [P(a[0], a[1], h0), P(b[0], b[1], h0), P(b[0], b[1], h0 + tall), P(a[0], a[1], h0 + tall)];
      ctx.save();
      ctx.globalAlpha = paint.wall ? 0.55 : 0.3;
      ctx.fillStyle = gone ? 'rgb(235,60,80)' : d.base || '#ffffff';
      ctx.beginPath();
      pts.forEach(([px, py], k) => (k ? ctx.lineTo(px, py) : ctx.moveTo(px, py)));
      ctx.closePath();
      ctx.fill();
      ctx.globalAlpha = 1;
      ctx.strokeStyle = '#ffffff';
      ctx.lineWidth = Math.max(1, z);
      ctx.stroke();
      ctx.restore();
      return;
    }
    if (hover.tile) {
      // The tile a click would repaint.
      const glow = 0.25 + 0.1 * Math.sin(Date.now() / 200);
      diamond(ctx, z, { x: hover.tile.x, y: hover.tile.y, w: 1, d: 1 }, Iso.floorZ(r, hover.tile.f), `rgba(255,236,150,${glow.toFixed(3)})`);
      return;
    }
    if (hover.zone !== undefined) {
      // The storey a click would repaint.
      const h = Iso.floorZ(r, hover.zone);
      const glow = 0.18 + 0.08 * Math.sin(Date.now() / 200);
      for (const [x, y] of zoneTiles(hover.zone)) diamond(ctx, z, { x, y, w: 1, d: 1 }, h, `rgba(255,236,150,${glow.toFixed(3)})`);
      return;
    }
    if (tool && hover.x !== undefined) {
      const def = Iso.OBJECTS[tool.type];
      const o = { type: tool.type, x: hover.x, y: hover.y, flip: hover.flip };
      const ok = Iso.canPlace(r, tool.type, o.x, o.y, o.flip, hover.f);
      const h = Iso.floorZ(r, hover.f);
      if (!def.wall) diamond(ctx, z, Iso.footprint(o), h, ok ? 'rgba(124,196,127,0.35)' : 'rgba(224,64,90,0.4)');
      ctx.globalAlpha = ok ? 0.75 : 0.4;
      Iso.blit(ctx, r, Iso.objectSprite(tool.type, o.flip, still), o.x * TU, o.y * TU, h, z);
      ctx.globalAlpha = 1;
    } else if (hover.pick >= 0) {
      const o = r.objects[hover.pick];
      const def = o && Iso.OBJECTS[o.type];
      if (def && !def.wall) diamond(ctx, z, Iso.footprint(o), Iso.floorZ(r, o.f || 0), 'rgba(255,224,102,0.35)');
    }
  };

  // Erase mode: the thing under the mouse, drawn again over itself in see-through red.
  function drawDoomed(ctx, z) {
    const d = doomed;
    if (!d) return;
    const r = room();
    const pulse = 0.75 + 0.2 * Math.sin(Date.now() / 160);
    ctx.save();
    ctx.globalAlpha = pulse;
    if (d.object !== undefined) {
      const o = r.objects[d.object];
      if (o && Iso.OBJECTS[o.type]) Iso.blit(ctx, r, Iso.tinted(Iso.objectSprite(o.type, o.flip, still)), o.x * TU, o.y * TU, Iso.floorZ(r, o.f || 0), z);
    } else if (d.stair) {
      // The whole flight goes, so all of it turns red.
      const fl = r.flights.find((f) => f.cells.some(([x, y]) => x === d.stair.x && y === d.stair.y));
      const mine = new Set((fl?.cells || [[d.stair.x, d.stair.y]]).map(([x, y]) => `${x},${y}`));
      for (const c of Iso.cells(r).list) {
        if (c.kind === 'stair' && mine.has(`${c.x},${c.y}`)) Iso.blit(ctx, r, Iso.tinted(Iso.stairSprite(c, r)), c.x * TU, c.y * TU, c.z, z);
      }
    } else {
      const h = d.block;
      const zn = r.zones[h.f];
      const low = zn.kind === 'water' ? h.z - (zn.depth || 40) : zn.thin ? h.z - Iso.SLAB : Math.max(h.z - Iso.STEP_Z, -Iso.SLAB);
      ghost(ctx, z, h.x, h.y, h.z, low, 'rgba(235,50,70,0.6)');
    }
    ctx.restore();
  }

  // ---- Toggle -------------------------------------------------------------------------

  // The build bar's 編輯 and 完成 (window.js).
  function setEditing(on) {
    if (state.editing === on) return;
    assembling?.finish();
    state.editing = on;
    if (!on) cancelMove();
    tool = null;
    build.hover = null;
    doomed = null;
    mode = 'build';
    canvas.style.cursor = '';
    if (!on) save();
    refresh();
  }

  Common.onDprChange((dpr) => { DPR = dpr; refresh(); });

  window.RoomEditor = { refresh, state: () => islandState(), op: (o) => window.__islandBuild(o) };

  // The room window's build bar (window.js) builds with its own buttons: points come as fractions of
  // the room picture (0..1) and become mouse events on the canvas.
  const SHELF_NAMES = { furniture: '家具', lights: '燈', hang: '掛飾', yard: '戶外', plants: '植物' };
  function islandPoint(fx, fy) {
    const r = canvas.getBoundingClientRect();
    return { clientX: r.left + fx * r.width, clientY: r.top + fy * r.height };
  }
  function islandMouse(type, fx, fy, button = 0, shiftKey = false) {
    canvas.dispatchEvent(new MouseEvent(type, { ...islandPoint(fx, fy), button, shiftKey, bubbles: true }));
  }
  function islandState() {
    const shelves = Object.keys(SHELF_NAMES).map((id) => ({
      id, name: named(SHELF_NAMES[id]),
      items: owned('obj').filter((t) => Iso.shelfOf(t) === id).map((t) => ({ type: t, name: itemName(`obj:${t}`), price: price(`obj:${t}`) })),
    }));
    const inCatalog = (id) => Catalog.ITEMS.some((i) => i.id === id);
    const blocks = [
      ...Object.keys(Iso.BLOCKS).filter((id) => inCatalog(`block:${id}`)).map((id) => ({
        kind: 'block', id, name: itemName(`block:${id}`), price: price(`block:${id}`), have: owns(`block:${id}`),
        on: tab === 'terrain' && build.tool === 'block' && build.block === id,
      })),
      ...['stairs', 'spiral'].map((id) => ({
        kind: id, id, name: itemName(`block:${id}`), price: price(`block:${id}`), have: owns(`block:${id}`),
        on: tab === 'terrain' && build.tool === id,
      })),
    ];
    const styles = (key) => [
      ...(key === 'wall' ? [{ kind: 'wall', id: RAIL, name: named('欄杆'), have: true, on: tab === 'wall' && paint.wall === RAIL }] : []),
      ...Object.keys(key === 'floor' ? Iso.FLOORS : Iso.WALLS).filter((id) => inCatalog(`${key}:${id}`)).map((id) => ({
        kind: key, id, name: itemName(`${key}:${id}`), have: owns(`${key}:${id}`), on: tab === key && paint[key] === id,
      })),
    ];
    const stairErr = tab === 'terrain' && build.tool !== 'block' && build.stairs?.err ? why(build.stairs.err) : '';
    return {
      editing: !!state.editing, mode, tab, tool: tool ? { type: tool.type, moving: !!tool.moving } : null,
      coins: coins(), shelves, house: islandHouse(), note: islandNote || stairErr,
      build: { blocks, floor: styles('floor'), wall: styles('wall') },
    };
  }
  // The island's 房子 shelf: the blueprints, with what each would cost now.
  let islandNote = ''; // what the last land / blueprint press did
  const extents = new Map();
  const needOf = (id) => {
    if (!extents.has(id)) { const e = Iso.extentOf(Iso.generateRoom(id)); extents.set(id, Math.max(e.w, e.d)); }
    return extents.get(id);
  };
  let houseCache = null; // (its names in the language they were asked in)
  function islandHouse() {
    const r = room();
    const key = `${L('zh', 'en')}|${JSON.stringify(r.tiles.map((t) => t[0] * 99 + t[1]))}|${Iso.extentOf(r).w}x${Iso.extentOf(r).d}|${r.blueprint || ''}|${coins()}|${(state.progress?.owned || []).length}|${worth(r)}`;
    if (houseCache?.key === key) return houseCache.house;
    const plans = Object.entries(Iso.BLUEPRINTS).map(([id, bp]) => {
      const built = Iso.blueprintRoom(id, r);
      const bill = RoomApp.replaceBill(r, built);
      return {
        id, name: named(bp.name), desc: named(bp.desc || ''), need: needOf(id), fits: true, on: r.blueprint === id,
        missing: bill.missing.length, total: bill.total, pay: bill.pay, back: bill.back,
      };
    });
    houseCache = { key, house: { lands: [], plans } };
    return houseCache.house;
  }
  // The island asks first (its own two-tap button), so no confirm box here.
  // `pay`: what the island showed when the user confirmed (the room may have changed since); `dry`: only say why not.
  function islandPlan(id, { pay = null, dry = false } = {}) {
    const bp = Iso.BLUEPRINTS[id];
    if (!bp) return;
    const built = Iso.blueprintRoom(id, room());
    const now = RoomApp.replaceBill(room(), built);
    if (now.missing.length) { const lack = RoomApp.missingText(now.missing, 6); islandNote = L(`${lack}，抽到才能蓋`, `${lack}. Recruit them before building`); return; }
    if (now.short) { islandNote = tooFew(now.pay); return; }
    if (dry) return;
    if (pay !== null && now.pay !== pay) { islandNote = L(`價錢變成 ${now.pay} 金幣了，再確認一次`, `The price is now ${now.pay} coins. Confirm again`); return; }
    cancelMove();
    tool = null;
    RoomApp.putUpRoom(built, now);
    assemble(built);
    islandNote = L(`「${bp.name}」蓋好了`, `${named(bp.name)} is built`) + paid(now.pay);
  }
  // A new house snaps together by itself: the lawn is there, then the blocks go up layer by layer,
  // back to front, then the stairs, then the furniture drops in, each piece with its own sparks.
  // Only the finished house is saved; the steps in between are just shown.
  // `startIn`: shown as the bare lawn that long first (the recorded tour opens the window meanwhile).
  // `have`: pieces of it already standing on the lawn, left where they are.
  // `ground`: tiles it goes up on instead of its own lawn (the recorded tour's square plot): each stays
  // until a tile of the house comes down on that square at the same height.
  function assemble(target, { ms = 1900, startIn = 0, have = [], ground = null } = {}) {
    if (assembling) assembling.finish();
    const zs = target.zones;
    const lawn = (f) => { const zn = zs[f]; return zn && zn.z === 0 && zn.base === 'earth' && zn.kind === 'outdoor' && !zn.thin; };
    const base = ground ? ground.slice() : target.tiles.filter((t) => lawn(t[2]));
    const rest = target.tiles.filter((t) => (ground ? !base.some((g) => g[0] === t[0] && g[1] === t[1] && g[2] === t[2]) : !lawn(t[2]))).sort((a, b) => zs[a[2]].z - zs[b[2]].z || (a[0] + a[1]) - (b[0] + b[1]));
    const fz = (o) => zs[o.f || 0]?.z || 0;
    const objs = target.objects.filter((o) => !have.includes(o)).sort((a, b) => fz(a) - fz(b) || (a.x + a.y) - (b.x + b.y));
    const pieces = [...rest.map((t) => ({ t })), ...(target.flights.length ? [{ stairs: true }] : []), ...objs.map((o) => ({ o }))];
    const hold = Iso.bounds(target);
    const STEP = 40;
    const frames = Math.max(1, Math.round(ms / STEP));
    const per = Math.max(1, Math.ceil(pieces.length / frames));
    const tiles = base.slice();
    const objects = target.objects.filter((o) => have.includes(o));
    let flights = [];
    let i = 0;
    const show = () => {
      const part = { ...target, tiles: tiles.slice(), objects: objects.slice(), flights };
      Object.defineProperty(part, 'hold', { value: hold, enumerable: false });
      RoomApp.setRoom(part);
    };
    let timer = null;
    const finish = () => {
      clearTimeout(timer);
      clearInterval(timer);
      assembling = null;
      RoomApp.setRoom(target);
      refresh();
    };
    const tick = () => {
      const now = pieces.slice(i, i + per);
      i += per;
      for (const p of now) {
        if (p.t && ground) {
          // The plot's grass under it goes where the house has something of its own at ground level.
          const z = zs[p.t[2]].z;
          for (let k = tiles.length - 1; k >= 0; k--) {
            const g = tiles[k];
            if (g[0] === p.t[0] && g[1] === p.t[1] && zs[g[2]].z === z && base.includes(g)) tiles.splice(k, 1);
          }
        }
        if (p.t) tiles.push(p.t);
        else if (p.stairs) flights = target.flights;
        else objects.push(p.o);
      }
      show();
      const r = room();
      for (const p of now) {
        if (p.t) {
          const zn = zs[p.t[2]];
          const cols = [Iso.FLOORS[zn.floor]?.base, Iso.WALLS[zn.wall]?.base, Iso.WALLS[zn.wall]?.trim].filter(Boolean);
          burst(p.t[0] + 0.5, p.t[1] + 0.5, zn.z, cols.length ? cols : ['#d8c7a8'], { n: 3, sparkle: Math.random() < 0.25 ? 1 : 0, dust: 1, spread: 0.9, ring: 0.45 });
        } else if (p.stairs) {
          for (const c of Iso.cells(r).list) if (c.kind === 'stair') burst(c.x + 0.5, c.y + 0.5, c.z, ['#b08a5e', '#8a6844', '#d9c3a0'], { n: 3, sparkle: 0, dust: 1, ring: false });
        } else if (Iso.OBJECTS[p.o.type]) {
          const fp = Iso.footprint(p.o);
          burst(fp.x + fp.w / 2, fp.y + fp.d / 2, Iso.floorZ(r, p.o.f || 0), colorsOf(Iso.objectSprite(p.o.type, p.o.flip, still).canvas), { n: 6, sparkle: 1, dust: 2 });
        }
      }
      if (i >= pieces.length) finish();
    };
    const start = () => { timer = setInterval(tick, STEP); };
    if (startIn > 0) timer = setTimeout(start, startIn); else start();
    assembling = { finish };
    show();
  }
  RoomApp.assemble = assemble;
  // The recorded tour (showreel.js): one piece dropped into the room as if just placed there, with
  // its sparks. Only shown, never saved.
  RoomApp.dropIn = (o) => {
    const next = { ...room(), objects: [...room().objects, o] };
    if (room().hold) Object.defineProperty(next, 'hold', { value: room().hold, enumerable: false });
    RoomApp.setRoom(next);
    const fp = Iso.footprint(o);
    if (!fp) return;
    const art = Iso.OBJECTS[o.type] && Iso.objectSprite(o.type, o.flip, still).canvas;
    burst(fp.x + fp.w / 2, fp.y + fp.d / 2, Iso.floorZ(next, o.f || 0), art ? colorsOf(art) : ['#d8c7a8'], { n: 12, sparkle: 3, dust: 4 });
  };

  // The recorded tour: a building put down by the mouse (only shown, never saved): the room as given,
  // and sparks where it went, even while the tour keeps the rest quiet. `at`: { type, x, y, f } for a
  // thing (its own colours), or { zone, cells? } for blocks of a part of the house (they roll over
  // those tiles of its floor; all of it without `cells`).
  RoomApp.reelPut = (next, at = {}) => {
    RoomApp.setRoom(next);
    const quiet = RoomApp.quiet;
    RoomApp.quiet = false;
    try {
      if (Number.isInteger(at.zone)) {
        const zn = next.zones[at.zone];
        const ts = next.tiles.filter((t) => t[2] === at.zone && (!at.cells || at.cells.some(([x, y]) => t[0] === x && t[1] === y))).map(([x, y, f]) => [x, y, Iso.floorZ(next, f)]);
        const cols = [Iso.FLOORS[zn?.floor]?.base, Iso.WALLS[zn?.wall]?.base, Iso.WALLS[zn?.wall]?.trim].filter(Boolean);
        wave(ts, 0, cols.length ? cols : ['#d8c7a8'], { step: 14, n: 4, flash: true });
      } else if (at.type) {
        const art = Iso.OBJECTS[at.type] && Iso.objectSprite(at.type, false, still).canvas;
        burst(at.x, at.y, Iso.floorZ(next, at.f || 0), art ? colorsOf(art) : ['#d8c7a8'], { n: 18, sparkle: 4, dust: 6 });
      }
    } finally {
      RoomApp.quiet = quiet;
    }
  };

  // Pictures for the 房子 shelf: a plot as a lawn diamond, a blueprint fully built at one fine pixel each.
  window.__islandThumb = (kind, key) => {
    let c = null;
    if (kind === 'land' && Iso.LAND_SIZES.includes(Number(key))) c = landThumb(Number(key));
    if (kind === 'bp' && Iso.BLUEPRINTS[key]) {
      const r = Iso.generateRoom(key);
      const S = Iso.size(r);
      c = document.createElement('canvas');
      c.width = S.w;
      c.height = S.h;
      const x = c.getContext('2d');
      x.imageSmoothingEnabled = false;
      Iso.drawRoom(x, r, 1, () => ({ frame: 1, active: true, now: Date.now(), hour: 14, meeting: false }), []);
    }
    return c ? c.toDataURL('image/png').split(',')[1] : null;
  };
  window.__islandBuild = (op = {}) => {
    const fx = Math.min(1, Math.max(0, Number(op.x) || 0));
    const fy = Math.min(1, Math.max(0, Number(op.y) || 0));
    if (op.op !== 'hover' && op.op !== 'leave' && op.op !== 'state') islandNote = '';
    switch (op.op) {
      case 'plan': islandPlan(String(op.id || ''), op); break;
      case 'edit': setEditing(!!op.on); break;
      case 'pick':
        if (!state.editing) setEditing(true);
        mode = 'build';
        cancelMove();
        tool = Iso.OBJECTS[op.type] && owns(`obj:${op.type}`) ? { type: op.type, flip: false } : null;
        if (tool) tab = Iso.shelfOf(op.type) || 'furniture';
        break;
      case 'flip': if (tool) tool.flip = !tool.flip; break;
      case 'block': {
        // A block, the stairs or the spiral stairs in hand: clicks on the house build with it.
        if (!state.editing) setEditing(true);
        mode = 'build';
        cancelMove();
        tool = null;
        tab = 'terrain';
        const id = String(op.id || '');
        const kind = op.kind === 'stairs' || op.kind === 'spiral' ? op.kind : 'block';
        const lockId = kind === 'block' ? `block:${id}` : `block:${kind}`;
        if (!owns(lockId)) { islandNote = locked(lockId); break; }
        if (kind === 'block' && Iso.BLOCKS[id]) Object.assign(build, { block: id, tool: 'block' });
        else build.tool = kind;
        break;
      }
      case 'paint': {
        if (!state.editing) setEditing(true);
        mode = 'build';
        cancelMove();
        tool = null;
        const key = op.key === 'wall' ? 'wall' : 'floor';
        tab = key;
        hover = null;
        if (!(key === 'wall' && op.id === RAIL) && !owns(`${key}:${op.id}`)) { islandNote = locked(`${key}:${op.id}`); break; }
        paint[key] = String(op.id);
        break;
      }
      case 'shelf': {
        // The bar moved to another shelf: what was in hand goes back.
        if (!state.editing) break;
        cancelMove();
        tool = null;
        hover = null;
        build.hover = null;
        build.stairs = null;
        tab = ['terrain', 'floor', 'wall'].includes(op.id) || SHELVES.has(op.id) ? op.id : 'furniture';
        break;
      }
      case 'erase':
        if (!state.editing) setEditing(true);
        cancelMove();
        tool = null;
        mode = op.on ? 'erase' : 'build';
        break;
      case 'hover': if (state.editing) islandMouse('mousemove', fx, fy, 0, !!op.shift); break;
      case 'leave': canvas.dispatchEvent(new MouseEvent('mouseleave')); break;
      case 'click':
        if (!state.editing) break;
        islandMouse('mousemove', fx, fy, 0, !!op.shift);
        if (mode === 'erase') doomed = eraseHit(islandPoint(fx, fy)); // the hover pick waits a frame
        islandMouse('mousedown', fx, fy, op.button === 2 ? 2 : 0, !!op.shift);
        break;
      default: break;
    }
    refresh();
    return islandState();
  };
})();
