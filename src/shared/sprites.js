// Characters, their props and extras, and little effects. Characters live on a 32x28 logical grid
// (64x56 fine pixels), facing right. Their pictures are in src/art (see Art.part); this file puts the
// parts together for a pose and a step and colours them. A drawing is a list of groups of fills.
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory(require('./art'));
  else root.Sprites = factory(root.Art);
})(typeof self !== 'undefined' ? self : this, (Art) => {
  const W = 32;
  const H = 28;

  const PAL = {
    gold: '#e8b13a',
    screen: '#7ad1ff',
    skin: '#f6cfa6',
  };

  // Each skin: head shape, hat, torso, extras (tail, cape, specs, backpack), colours.
  const SKINS = {
    // Jimmy: the closed white helm on a plain white body, and a red cape.
    commander: { head: 'helmet', body: 'plain', cape: true,
      c: { helmet: '#f4f4f7', helmetShade: '#c9cbd8', body: '#f4f4f7', bodyShade: '#d3d5df', trim: '#c3c6ce',
        leg: '#eef0f4', boot: '#c9cbd8', hand: '#f4f4f7', cape: '#b8323a', capeDark: '#86202c', capeLite: '#d9535b' } },
    office: { head: 'face', hat: 'hair', body: 'shirt',
      c: { skin: PAL.skin, hair: '#3a2a20', body: '#f4f4f6', bodyShade: '#c9ccd6', leg: '#3b4256', boot: '#262a38', hand: PAL.skin } },
    scientist: { head: 'face', hat: 'messy', specs: true, body: 'labcoat',
      c: { skin: PAL.skin, hair: '#d9d4cb', body: '#f5f7fb', bodyShade: '#c6ccd8', leg: '#4a4f63', boot: '#2e3140', hand: PAL.skin } },
    cat: { head: 'cat', body: 'fur', tail: true,
      c: { body: '#f0a35e', bodyShade: '#d0803e', belly: '#fbe3c4', leg: '#f0a35e', boot: '#d0803e', hand: '#fbe3c4' } },
    robot: { head: 'robot', body: 'metal',
      c: { head: '#b8c0cc', body: '#b8c0cc', bodyShade: '#8a93a3', leg: '#8a93a3', boot: '#5a6270', hand: '#8a93a3' } },
    ninja: { head: 'ninja', body: 'gi',
      c: { skin: PAL.skin, head: '#343a56', body: '#343a56', bodyShade: '#262a40', leg: '#343a56', boot: '#1c1f2e', hand: '#262a40' } },
    chef: { head: 'face', hat: 'chef', body: 'apron',
      c: { skin: PAL.skin, hair: '#6b4423', body: '#f7f7f7', bodyShade: '#cfd3dc', leg: '#3b4256', boot: '#262a38', hand: PAL.skin } },
    droid: { head: 'droid', body: 'mech',
      c: { head: '#34373f', headShade: '#25272e', body: '#34373f', bodyShade: '#25272e', plate: '#4a4e59', face: '#16171c', glow: '#d8f1ff',
        leg: '#2c2e36', boot: '#1b1c22', hand: '#4a4e59' } },
    astronaut: { head: 'astronaut', body: 'suit', backpack: true,
      c: { head: '#f4f6fa', body: '#f4f6fa', bodyShade: '#c3c9d6', leg: '#e6e9f0', boot: '#8a93a6', hand: '#c3c9d6' } },
    // Festival skins.
    santa: { head: 'face', hat: 'messy', body: 'labcoat',
      c: { skin: PAL.skin, hair: '#f4f2ee', body: '#d8382e', bodyShade: '#a82820', leg: '#c8302a', boot: '#262a38', hand: '#f4f4f6' } },
    tang: { head: 'face', hat: 'hair', body: 'gi',
      c: { skin: PAL.skin, hair: '#2b2233', body: '#c8302a', bodyShade: '#e0b040', leg: '#2b2233', boot: '#1c1f2e', hand: PAL.skin } },
    bunny: { head: 'bunny', body: 'fur',
      c: { body: '#f6f4f0', bodyShade: '#d8d4cc', belly: '#ffd0dc', leg: '#f6f4f0', boot: '#d8d4cc', hand: '#ffd0dc' } },
    yukata: { head: 'face', hat: 'hair', body: 'gi',
      c: { skin: PAL.skin, hair: '#3a2a20', body: '#3a5a9a', bodyShade: '#f4f2ee', leg: '#3a5a9a', boot: '#8a5a30', hand: PAL.skin } },
    vampire: { head: 'face', hat: 'hair', body: 'shirt', cape: true,
      c: { skin: '#f6f4f0', hair: '#2b2233', body: '#f4f4f6', bodyShade: '#c9ccd6', leg: '#2b2233', boot: '#1c1f2e', hand: '#f6f4f0',
        cape: '#2b2233', capeDark: '#16121c', capeLite: '#c8283a' } },
    // Prize skins on the route: Lv15 (the band) and Lv20 (the hall of kings).
    rockstar: { head: 'face', hat: 'spiky', body: 'jacket',
      c: { skin: PAL.skin, hair: '#d8303a', body: '#2b2a30', bodyShade: '#1c1b20', trim: '#c9ccd6', leg: '#3a4a6a', boot: '#1c1f2e', hand: PAL.skin } },
    king: { head: 'face', hat: 'crown', body: 'robe', cape: true,
      c: { skin: PAL.skin, hair: '#6b4423', body: '#6a2c8a', bodyShade: '#4a1e62', trim: '#f4f2ee', leg: '#4a1e62', boot: '#c8a040', hand: PAL.skin,
        cape: '#b8323a', capeDark: '#86202c', capeLite: '#f4f2ee' } },
    // Lv21 (the dragon) and Lv22 (the observatory).
    dragonknight: { head: 'face', hat: 'dragonhelm', body: 'armor', cape: true,
      c: { skin: PAL.skin, hair: '#3a2a20', body: '#8a96a6', bodyShade: '#6a7686', plate: '#b8c2ce', trim: '#e0b040', leg: '#6a7686', boot: '#5a4a3a', hand: '#b8c2ce',
        cape: '#3a7a5a', capeDark: '#245a40', capeLite: '#d8b040' } },
    astronomer: { head: 'face', hat: 'starhat', specs: true, body: 'starrobe',
      c: { skin: PAL.skin, hair: '#e8e0d0', body: '#2a3a7a', bodyShade: '#1c2858', trim: '#f2c64a', leg: '#1c2858', boot: '#5a3a24', hand: PAL.skin } },
  };

  // ---- Detail grid -----------------------------------------------------------
  // Everything below is in fine pixels (RES per logical pixel): a character is 64x56.
  const RES = 2;
  const glow = (color) => `*${color}`;

  // Motion curves (fine pixels), after the hand-made walk and idle cycles we use in-house:
  // idle sinks one pixel on the out-breath; walking rises on the passing step, and loose bits (crest,
  // cape) trail a frame behind.
  const BREATH = [0, 0, 1, 1, 1, 0, 0, 0];
  const WALK_SWAY = [0, 1, 0, -1];
  const WALK_FLAP = [2, 3, 2, 1];

  // ---- Character -------------------------------------------------------------
  // At the size of our in-house game sprites: a 28x36 box (fine pixels) with a 24-wide head, about
  // two heads tall. The same parts serve the taskbar strip (with props) and the room (without).
  const BOX = { W: 28, H: 36 };

  // ---- Parts -----------------------------------------------------------------
  // A part's picture names its colours instead of fixing them: one of the skin's ('@c.skin'), the
  // mate's own ('@col.main'), a torso colour ('@tp.b'), the shade, dark or lite of one, or a see-through
  // colour laid over another. So one picture serves every skin and every mate. A part comes out as
  // one group: its rects (painted with an edge round them), then its details colour by colour in the
  // picture's order, as runs of a colour.
  const runCache = new Map();
  function colourOf(e, bag) {
    if (typeof e === 'string') return e[0] === '@' ? (bag[e.slice(1)] || 'rgba(0, 0, 0, 0)').replace(/^\*/, '') : e;
    if (e[0] === 'over') return over(colourOf(e[1], bag), colourOf(e[2], bag));
    const v = colourOf(e[1], bag);
    return e[0] === 'shade' ? shade(v) : e[0] === 'dark' ? dark(v) : lite(v);
  }
  // `top` laid over `under`, both possibly see-through.
  function over(top, under) {
    const [r1, g1, b1, a1] = rgbaOf(top);
    const [r2, g2, b2, a2] = rgbaOf(under);
    const a = a1 + a2 * (1 - a1);
    if (a <= 0) return 'rgba(0, 0, 0, 0)';
    const ch = (c1, c2) => Math.round((c1 * a1 + c2 * a2 * (1 - a1)) / a);
    const rgb = `${ch(r1, r2)}, ${ch(g1, g2)}, ${ch(b1, b2)}`;
    return a >= 1 ? `rgb(${rgb})` : `rgba(${rgb}, ${Math.round(a * 1000) / 1000})`;
  }
  function part(key, dx, dy, bag) {
    const p = Art.part(key);
    const group = { rects: [], details: [], part: key, at: [dx, dy], bag };
    if (!p) return group;
    const cols = p.pal.map(([e, lit]) => (e == null ? null : (lit ? '*' : '') + colourOf(e, bag)));
    const rcols = p.rects.map(([e, lit]) => (lit ? '*' : '') + colourOf(e, bag));
    const ck = `${key}|${cols.join('|')}|${rcols.join('|')}`;
    let runs = runCache.get(ck);
    if (!runs) {
      runs = { rects: [], details: [] };
      rcols.forEach((c, r) => runsWhere(p, (v) => v > 0 && p.pal[v - 1][2] === r, c, runs.rects));
      cols.forEach((c, k) => { if (c != null) runsWhere(p, (v) => v === k + 1, c, runs.details); });
      if (runCache.size > 4000) runCache.clear();
      runCache.set(ck, runs);
    }
    const t = ([x, y, w, h, c]) => [x + dx, y + dy, w, h, c];
    group.rects = runs.rects.map(t);
    group.details = runs.details.map(t);
    return group;
  }
  // The pixels that pass `test`: each row's runs, a run carrying on down while the rows below repeat it.
  function runsWhere(p, test, colour, out) {
    const { w, h, px } = p;
    let open = new Map();
    for (let y = 0; y < h; y++) {
      const next = new Map();
      for (let x = 0; x < w;) {
        if (!test(px[y * w + x])) { x++; continue; }
        let e = x;
        while (e < w && test(px[y * w + e])) e++;
        const id = x * 4096 + e;
        let r = open.get(id);
        if (r) r[3]++;
        else { r = [p.x + x, p.y + y, e - x, 1, colour]; out.push(r); }
        next.set(id, r);
        x = e;
      }
      open = next;
    }
  }

  // The colours a skin's parts are named by: the skin's own, the mate's, and the torso's.
  function bagOf(sk, col) {
    const bag = { 'col.main': col.main, 'col.dark': col.dark };
    if (!sk) return bag;
    const c = sk.c;
    for (const [k, v] of Object.entries(c)) bag[`c.${k}`] = v;
    const tp = {
      a: c.body, A: c.bodyShade, b: c.plate || c.belly || c.bodyShade, c: col.main, C: col.dark, t: c.trim || '#8a93a6', d: '#2a2b33',
      l: c.leg, L: dark(c.leg), g: PAL.gold, s: c.face || '#2c3442', e: glow(c.glow || PAL.screen), E: glow('#ffffff'),
      x: glow(sk.body === 'suit' ? '#3dffb0' : col.main), y: glow('#5ef0ff'), z: glow('#ffd65a'), f: c.face || '#16171c', p: '#5aa7ff',
    };
    tp.r = c.cape || col.main;
    tp.R = dark(tp.r);
    tp.B = dark(tp.b);
    tp.T = dark(tp.t);
    tp.D = dark(tp.d);
    tp['+'] = lite(tp.b);
    tp.q = '#f2c64a';
    tp.Q = dark(tp.q);
    // Every colour has a darker twin for the back of the torso; a glowing one keeps its glow.
    for (const k of Object.keys(tp)) {
      const K = k.toUpperCase();
      if (K !== k && !(K in tp) && typeof tp[k] === 'string') tp[K] = tp[k][0] === '*' ? tp[k] : dark(tp[k]);
    }
    for (const [k, v] of Object.entries(tp)) bag[`tp.${k}`] = v;
    return bag;
  }

  // Props and effects held in front of the body.
  function propParts(S, pose, frame, B) {
    switch (pose) {
      case 'done': S(`prop.done.${frame}`); break;
      case 'wait': S(`prop.wait.${frame}`); break;
      case 'game': S(`prop.game.${frame}`, 0, B); break;
      case 'keys': S(`prop.keys.${frame % 4}`, 0, B); break;
      case 'read': S(`prop.read.${frame}`, 0, B); break;
      case 'dance': S(`prop.dance.${frame}`); break;
      default: break;
    }
  }

  function buildBody(skinId, pose, step, col, opts, ox, oy) {
    // Drawn as a whole picture: the extra is fitted to its head.
    if (gameOf(skinId)) return withAccessory(gameBody(skinId, pose, step, col, ox, oy), opts.accessory, col, skinId);
    if (DRAWN[skinId]) return withAccessory(drawnBody(DRAWN[skinId], pose, step, col, ox, oy, opts), opts.accessory, col, skinId);
    const sk = SKINS[skinId] || SKINS.commander;
    const bag = bagOf(sk, col);
    const groups = [];
    const S = (key, x = 0, y = 0) => groups.push(part(key, ox + x, oy + y, bag));
    const frame = step % 2;
    const sleeping = pose === 'sleep';

    let bob = 0;
    if (pose === 'rest') bob = BREATH[step % 8];
    if (pose === 'walk') bob = step % 2 ? -1 : 0;
    if (pose === 'read') bob = frame;
    if (pose === 'dance') bob = frame ? -1 : 1;
    if (sleeping) bob = 3;
    const sway = pose === 'walk' ? WALK_SWAY[step % 4] : pose === 'rest' ? BREATH[(step + 6) % 8] : 0;
    const B = bob;

    // --- Behind the body: cape, tail, backpack. The cape swings out behind on the walk and its hem
    // ripples a frame behind the body.
    if (sk.cape && !sleeping) S(`cape.${pose === 'walk' ? WALK_FLAP[step % 4] : pose === 'dance' ? frame * 2 : sway}.${step % 3}`, 0, B);
    if (sk.tail) S(`tail.${pose === 'walk' ? WALK_SWAY[step % 4] : frame}`, 0, B);
    if (sk.backpack) S('backpack', 0, B);
    // A moved extra moves whole: every part goes with its extra's slot (the headphones' cups with their band).
    const extras = accessoryParts(opts.accessory);
    for (const p of extras) if (p.at === 'behind') { const [fx, fy] = userFit(skinId, p.slot); S(p.key, fx, B + fy); }

    // --- Legs: the back leg in shadow; the walk is a 4-step cycle, a foot lifted on passing steps.
    if (sleeping) S('legs.sleep');
    else if (pose === 'walk') {
      const [bx, bl, fx, fl] = [[5, 0, 17, 0], [8, 1, 14, 0], [16, 0, 6, 0], [13, 0, 9, 1]][step % 4];
      S(`leg.${bl}.back`, bx);
      S(`leg.${fl}.front`, fx);
    } else if (pose === 'dangle') {
      S('legs.dangle.back');
      S('legs.dangle.front');
    } else {
      S('leg.0.back', 6);
      S('leg.0.front', 16);
    }

    S(`torso.${sk.body}`, 0, B);

    // --- Head. Helmet-like heads are shorter than faces: they sit down on the body.
    const H = B + ({ robot: 4, droid: 3, astronaut: 3 }[sk.head] || 0);
    const z = sleeping ? '.asleep' : '';
    switch (sk.head) {
      case 'helmet': S('head.helmet', 0, H); break;
      case 'face': S('head.face', 0, H); S(`face${z}`, 0, H); break;
      case 'cat': S('head.cat.ear.left', 0, H); S('head.cat.ear.right', 0, H); S('head.cat', 0, H); S(`face.cat${z}`, 0, H); break;
      case 'bunny': S('head.bunny.ear.left', 0, H); S('head.bunny.ear.right', 0, H); S('head.cat', 0, H); S(`face.cat${z}`, 0, H); break;
      case 'robot': S('head.robot.antenna', 0, H); S('head.robot.light', 0, H); S('head.robot', 0, H); S(`face.robot${z}`, 0, H); break;
      case 'droid': S('head.droid.horn.left', 0, H); S('head.droid.horn.right', 0, H); S('head.droid', 0, H); S(`face.droid${z}`, 0, H); break;
      case 'ninja': S(`head.ninja.tail.${frame}`, 0, H); S('head.ninja', 0, H); S(`face.ninja${z}`, 0, H); break;
      case 'astronaut': S('head.astronaut', 0, H); S(`face.astronaut${z}`, 0, H); break;
      default: break;
    }
    // Hair and hats over the face.
    if (sk.hat === 'hair' || sk.hat === 'chef' || sk.hat === 'crown' || sk.hat === 'starhat') S('hair.short', 0, H);
    if (sk.hat === 'messy') S('hair.messy', 0, H);
    if (sk.hat === 'spiky') S('hair.spiky', 0, H);
    if (sk.hat === 'chef') S('hat.chef', 0, H);
    if (sk.hat === 'crown') S('hat.crown', 0, H);
    if (sk.hat === 'starhat') S('hat.starhat', 0, H);
    if (sk.hat === 'dragonhelm') S('hat.dragonhelm', 0, H);
    if (sk.specs) S('specs', 0, H);

    propParts(S, pose, frame, B);

    // --- Accessory on top of everything.
    for (const p of extras) {
      if (p.at === 'behind') continue;
      const [fx, fy] = userFit(skinId, p.slot);
      S(p.key, fx, fy + (p.at === 'hips' ? B : p.at === 'neck' ? H : H + fitOf(sk.head, p.at)));
    }
    return groups;
  }

  // An extra, made for the stock head (top of the hair at y 0, the bean eyes on row 12, the middle at
  // x 14): its parts, each saying what it hangs on (the top of the head, the eyes, or the back of the
  // head at eye height).
  const EXTRAS = {
    partyhat: ['top'], flower: ['top'], glasses: ['eyes', 'eyes', 'eyes'], sunglasses: ['eyes', 'eyes', 'eyes'],
    headphones: ['top', 'back'], halo: ['top', 'top'], bow: ['top'], vr: ['back', 'eyes', 'eyes'],
    santahat: ['top'], antlers: ['top'],
    tiara: ['top'], starglasses: ['eyes', 'eyes', 'eyes'], tophat: ['top'],
    elfhat: ['top'], earmuffs: ['top'],
    lionhead: ['top'], wealthhat: ['top'], buns: ['top'],
    hearts: ['top'], cupidwings: ['behind', 'behind'], heartglasses: ['eyes', 'eyes', 'eyes'], flowercrown: ['top'],
    bunnyears: ['top'], eggshell: ['top'], bonnet: ['top'],
    dragonhorns: ['top'], racerband: ['top'], strawhat: ['top'],
    foxmask: ['top'], sunhat: ['top'], snorkel: ['eyes', 'back'],
    pomelohat: ['top'], moonhairpin: ['top'],
    witchhat: ['top'], pumpkinhead: ['top'], devilhorns: ['top'],
    foxtail: ['behind'], dinotail: ['behind'], deviltail: ['behind'], batwings: ['behind', 'behind'], jetpack: ['behind'], thong: ['hips'], tutu: ['hips'], hulaskirt: ['hips'], duckfloat: ['hips'], superbriefs: ['hips'], bowtie: ['neck'], goldchain: ['neck'], scarf: ['neck'], lei: ['neck'], mustache: ['eyes'], clownnose: ['eyes'],
  };

  // Where an extra hangs on each kind of head, from the stock head's: the top of the head and the eye
  // row (the back of the head goes with the eyes), in fine pixels up (-) or down. Extras on the body
  // ('neck', 'hips', 'behind') are drawn in the box's own pixels and move with it; the neck goes down
  // with a helmet-like head.
  const HEAD_FIT = { robot: { eyes: -2 }, droid: { top: -1, eyes: -5 }, astronaut: { top: -1, eyes: -1 }, helmet: { eyes: -4 } };
  const fitOf = (head, at) => (HEAD_FIT[head] || {})[at === 'back' ? 'eyes' : at] || 0;
  // Where the player moved the extras on one look (調整位置): { [skin]: { top|eyes|mouth|neck|hips|behind:
  // [dx, dy] } } in fine pixels, at most FIT_MAX each way. The back of the head goes with the eyes.
  const FIT_MAX = 8;
  const FITS = {};
  const slotOf = (at) => (at === 'back' ? 'eyes' : at);
  const clampFit = (n) => Math.max(-FIT_MAX, Math.min(FIT_MAX, Math.round(Number(n) || 0)));
  function userFit(skinId, at) {
    const f = Object.hasOwn(FITS, skinId) ? FITS[skinId] : null;
    const v = f && Object.hasOwn(f, slotOf(at)) ? f[slotOf(at)] : null;
    return Array.isArray(v) ? [clampFit(v[0]), clampFit(v[1])] : [0, 0];
  }
  function useFits(map) {
    for (const k of Object.keys(FITS)) delete FITS[k];
    for (const [k, v] of Object.entries(map && typeof map === 'object' ? map : {})) if (v && typeof v === 'object') FITS[k] = v;
  }
  // The slots, head to toe (the wardrobe groups the extras this way; 調整位置 keeps one fit a slot).
  const SLOTS = ['top', 'eyes', 'mouth', 'neck', 'hips', 'behind'];
  // Extras hung on the eye row but worn with glasses: the mustache and the clown nose (口鼻).
  const OWN_SLOT = { mustache: 'mouth', clownnose: 'mouth' };
  // The slot an extra sits in (one of SLOTS), or null.
  const extraSlot = (acc) => (!Object.hasOwn(EXTRAS, acc) ? null : Object.hasOwn(OWN_SLOT, acc) ? OWN_SLOT[acc] : slotOf(EXTRAS[acc][0]));
  // Several extras at once, one a slot: 'partyhat,foxtail,bowtie'. Drawn behind first, then the hips,
  // the neck, the eyes, the nose and mouth (over glasses and visors, so a clown nose always shows) and the head on top;
  // each part says its extra's slot.
  const SLOT_ORDER = ['behind', 'hips', 'neck', 'eyes', 'mouth', 'top'];
  const wornList = (acc) => [...new Set(String(acc || '').split(','))].filter((a) => Object.hasOwn(EXTRAS, a));
  // Put on an extra (taking off whatever was in its slot), or take it off if it is on.
  function wearToggle(acc, id) {
    const worn = wornList(acc);
    if (worn.includes(id)) return worn.filter((a) => a !== id).join(',');
    if (!Object.hasOwn(EXTRAS, id)) return worn.join(',');
    return [...worn.filter((a) => extraSlot(a) !== extraSlot(id)), id].join(',');
  }
  function accessoryParts(acc) {
    const worn = wornList(acc).map((a, i) => [a, i]);
    worn.sort((x, y) => SLOT_ORDER.indexOf(extraSlot(x[0])) - SLOT_ORDER.indexOf(extraSlot(y[0])) || x[1] - y[1]);
    return worn.flatMap(([a]) => EXTRAS[a].map((at, i) => ({ at, key: `acc.${a}.${i}`, slot: extraSlot(a) })));
  }

  // An extra on a character drawn as a whole picture (one drawn by hand, the knight, a game's): its
  // head found in the picture as it stands in this frame (the top row, the middle of the rows under
  // it, where it narrows into the body), and the extra moved there.
  function withAccessory(groups, acc, col, skinId) {
    const parts = accessoryParts(acc);
    if (!parts.length || !groups[0]) return groups;
    const rows = new Map();
    for (const [x, y, w] of [...groups[0].rects, ...groups[0].details]) {
      const r = rows.get(y);
      if (r) { r[0] = Math.min(r[0], x); r[1] = Math.max(r[1], x + w); } else rows.set(y, [x, x + w]);
    }
    if (!rows.size) return groups;
    const top = Math.min(...rows.keys());
    const span = (y) => rows.get(y) || null;
    let mid = 0;
    let n = 0;
    for (let y = top; y < top + 4; y++) { const r = span(y); if (r) { mid += (r[0] + r[1]) / 2; n++; } }
    mid = n ? mid / n : 14;
    // The head ends where the rows narrow by a quarter (a neck), or after 18 rows.
    let widest = 0;
    let headH = 18;
    for (let y = top; y < top + 26; y++) {
      const r = span(y);
      if (!r) continue;
      const w = r[1] - r[0];
      if (y - top >= 8 && w < widest * 0.75) { headH = y - top; break; }
      widest = Math.max(widest, w);
    }
    const eyes = top + Math.round(headH * 0.68);
    // A sparse drawing can have no eye row. Snap the strap to the same pixel as DeskArt.
    const left = span(eyes)?.[0] ?? Math.floor(mid - 12);
    const dx = Math.round(mid) - 14;
    // The body: from the neck down to the feet (the box's torso starts on row 19, its feet end on row 36).
    const neck = top + headH;
    const feet = Math.max(...rows.keys()) + 1;
    const move = (at) => (at === 'top' ? [dx, top + 1] : at === 'eyes' ? [dx, eyes - 12] : at === 'back' ? [left - 2, eyes - 12]
      : at === 'hips' ? [dx, feet - 36] : [dx, neck - 19]);
    const bag = bagOf(null, col);
    const behind = [];
    const front = [];
    for (const p of parts) {
      const [mx, my] = move(p.at);
      const [fx, fy] = userFit(skinId, p.slot);
      (p.at === 'behind' ? behind : front).push(part(p.key, mx + fx, my + fy, bag));
    }
    return [...behind, ...groups, ...front];
  }

  // Full-size character: the body box sits at the bottom-left of a 64x56 canvas with room for props.
  const OX = 15;
  const OY = 18;
  function buildCharacter(skinId, pose, frame, col, opts = {}) {
    const prop = opts.prop !== false && !hasMotion(skinId, pose);
    const groups = [];
    const bag = bagOf(null, col);
    const S = (key) => groups.push(part(key, 0, 0, bag));
    const f = frame % 2;
    // Props behind the body.
    if (pose === 'type' && prop) { S('desk.type'); S(`desk.type.${f}`); }
    if (pose === 'command' && prop) { S('desk.command'); S(`desk.command.${f}`); }
    if (pose === 'paint' && prop) { S('desk.paint'); S(`desk.paint.${f}`); }
    groups.push(...buildBody(skinId, pose, frame, col, opts, OX, OY));
    if (pose === 'paint' && !hasMotion(skinId, pose)) S(`desk.brush.${f}`);
    if (pose === 'command' && prop && f) S('desk.command.spark');
    return groups;
  }

  // ---- Mini characters (room mode) -------------------------------------------
  // The same art without props; the grid has headroom for plumes and hats.
  const MINI = { W: 14, H: 23, anchor: 7, feet: 23 };
  const MINI_OY = MINI.H * RES - BOX.H;

  function buildMini(skinId, pose, frame, col, opts = {}) {
    return buildBody(skinId, pose, frame, col, opts, 0, MINI_OY);
  }

  function drawMiniAt(ctx, unit, x, y, skin, pose, frame, col, facing, opts) {
    ctx.save();
    ctx.translate(x, y);
    paint(ctx, unit, buildMini(skin, pose, frame, col, opts), facing, MINI.W);
    ctx.restore();
  }

  // ---- Effects ---------------------------------------------------------------
  // A literal bug, scurrying in when a tool fails; a delivery box that drops after a long turn (frame
  // 1 is open); a little UFO crossing the sky when the context gets compacted; a butterfly; a heart.
  const fxBuild = (kind) => (frame) => {
    const frames = Art.table().cast?.fx?.[kind] || [[]];
    return frames[(Number(frame) || 0) % frames.length].map((key) => part(key, 0, 0, {}));
  };
  const FX = {
    bug: { w: 16, h: 16, build: fxBuild('bug') },
    chest: { w: 16, h: 12, build: fxBuild('chest') },
    ufo: { w: 32, h: 16, build: fxBuild('ufo') },
    butterfly: { w: 8, h: 6, build: fxBuild('butterfly') },
    heart: { w: 8, h: 7, build: fxBuild('heart') },
  };

  // ---- Edge shading ------------------------------------------------------------
  // Each silhouette is edged with a darker, slightly cooler and more saturated version of its own
  // colour, the way the 2D sprites in hand-made pixel art are: no black lines anywhere.
  const shadeCache = new Map();
  function parseColor(c) {
    let m = /^#([0-9a-f]{3}|[0-9a-f]{6})$/i.exec(c);
    if (m) {
      const h = m[1].length === 3 ? [...m[1]].map((x) => x + x).join('') : m[1];
      return [parseInt(h.slice(0, 2), 16), parseInt(h.slice(2, 4), 16), parseInt(h.slice(4, 6), 16)];
    }
    m = /^hsla?\(\s*([\d.]+)[,\s]+([\d.]+)%[,\s]+([\d.]+)%/i.exec(c);
    if (m) return hslToRgb(+m[1], +m[2] / 100, +m[3] / 100);
    m = /^rgba?\(\s*([\d.]+)[,\s]+([\d.]+)[,\s]+([\d.]+)/i.exec(c);
    if (m) return [+m[1], +m[2], +m[3]];
    return [40, 30, 50];
  }
  // r, g, b (0-255) and alpha (0-1) of a colour, the way DeskArt's Tone.rgbaOf reads it.
  function rgbaOf(c) {
    const s = c[0] === '*' ? c.slice(1) : c;
    const m = /^#([0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$/i.exec(s);
    if (m) {
      const h = m[1].length === 3 ? [...m[1]].map((x) => x + x).join('') : m[1].toLowerCase();
      return [parseInt(h.slice(0, 2), 16), parseInt(h.slice(2, 4), 16), parseInt(h.slice(4, 6), 16), h.length === 8 ? parseInt(h.slice(6), 16) / 255 : 1];
    }
    const n = (s.match(/[\d.]+/g) || []).map(Number);
    if (s.startsWith('hsl') && n.length >= 3) return [...hslToRgb(n[0], n[1] / 100, n[2] / 100), n.length >= 4 ? n[3] : 1];
    if (s.startsWith('rgb') && n.length >= 3) return [n[0], n[1], n[2], n.length >= 4 ? n[3] : 1];
    return [40, 30, 50, 1];
  }
  function hslToRgb(h, s, l) {
    const k = (n) => (n + h / 30) % 12;
    const a = s * Math.min(l, 1 - l);
    const f = (n) => l - a * Math.max(-1, Math.min(k(n) - 3, 9 - k(n), 1));
    return [f(0) * 255, f(8) * 255, f(4) * 255];
  }
  // The edge shade: the hue drifts toward violet-blue, darker, keeping some colour in the dark.
  const shade = (color) => tone(color[0] === '*' ? color.slice(1) : color, 255, 10, (v) => Math.min(1, v * 0.7 + 0.06), (v) => Math.max(0.09, v * 0.48));

  // Softer steps for shading inside a part: a cooler mid shadow and a warmer light.
  function tone(color, toward, maxShift, sF, lF) {
    const key = `${color}|${toward}|${maxShift}|${sF}|${lF}`;
    if (shadeCache.has(key)) return shadeCache.get(key);
    const [r, g, b] = parseColor(color).map((v) => v / 255);
    const max = Math.max(r, g, b);
    const min = Math.min(r, g, b);
    let h = 0;
    const l = (max + min) / 2;
    const d = max - min;
    const s = d === 0 ? 0 : d / (1 - Math.abs(2 * l - 1));
    if (d) {
      if (max === r) h = 60 * (((g - b) / d) % 6);
      else if (max === g) h = 60 * ((b - r) / d + 2);
      else h = 60 * ((r - g) / d + 4);
    }
    if (h < 0) h += 360;
    const diff = ((toward - h + 540) % 360) - 180;
    const nh = (h + Math.sign(diff) * Math.min(Math.abs(diff), maxShift) + 360) % 360;
    const [R, G, B] = hslToRgb(nh, Math.min(1, sF(s)), Math.min(1, lF(l))).map((v) => Math.round(v));
    const out = `rgb(${R}, ${G}, ${B})`;
    shadeCache.set(key, out);
    return out;
  }
  const darkS = (s) => s * 0.9 + 0.05;
  const darkL = (l) => l * 0.76;
  const liteS = (s) => s * 0.95;
  const liteL = (l) => l + (1 - l) * 0.3;
  const dark = (color) => tone(color, 255, 8, darkS, darkL);
  const lite = (color) => tone(color, 55, 8, liteS, liteL);

  // ---- Drawing ---------------------------------------------------------------

  function drawAccessoryIcon(ctx, key) {
    const parts = accessoryParts(key);
    const boxes = parts.map((p) => Art.part(p.key)?.box).filter(Boolean);
    if (!boxes.length) return;
    const left = Math.min(...boxes.map((b) => b[0]));
    const top = Math.min(...boxes.map((b) => b[1]));
    const right = Math.max(...boxes.map((b) => b[2]));
    const bottom = Math.max(...boxes.map((b) => b[3]));
    const { width, height } = ctx.canvas;
    const scale = Math.max(1, Math.floor(Math.min(width / 32, (width - 4) / (right - left + 2), (height - 4) / (bottom - top + 2))));
    ctx.save();
    ctx.translate(Math.round((width - (left + right) * scale) / 2), Math.round((height - (top + bottom) * scale) / 2));
    const bag = bagOf(null, colorsFor(210));
    paint(ctx, scale * RES, parts.map((p) => part(p.key, 0, 0, bag)), 1, W);
    ctx.restore();
  }

  // `unit` is device pixels per logical pixel; groups are in fine pixels (RES per logical pixel).
  // Each rect is edged one fine pixel wide in a darker shade of its own colour (all edges first, then
  // fills, so seams inside a group vanish). Colours starting with '*' glow.
  // `width` is in logical pixels (for mirroring).
  function paint(ctx, unit, groups, facing, width) {
    ctx.save();
    if (facing < 0) ctx.setTransform(-1, 0, 0, 1, width * unit + ctx.getTransform().e, ctx.getTransform().f);
    const f = unit / RES;
    const o = Math.max(1, Math.round(f));
    const px = (v) => Math.round(v * f);
    const fill = (x, y, w, h, color) => {
      let c = color;
      const lit = c[0] === '*';
      if (lit) {
        c = c.slice(1);
        ctx.shadowColor = c;
        ctx.shadowBlur = unit * 2;
      }
      ctx.fillStyle = c;
      ctx.fillRect(px(x), px(y), px(x + w) - px(x), px(y + h) - px(y));
      if (lit) ctx.shadowBlur = 0;
    };
    for (const { rects, details } of groups) {
      for (const [x, y, w, h, color] of rects) {
        ctx.fillStyle = shade(color);
        ctx.fillRect(px(x) - o, px(y) - o, px(x + w) - px(x) + 2 * o, px(y + h) - px(y) + 2 * o);
      }
      for (const [x, y, w, h, color] of rects) fill(x, y, w, h, color);
      for (const [x, y, w, h, color] of details) fill(x, y, w, h, color);
    }
    ctx.restore();
  }

  // Draw a character at an offset on a shared canvas (room mode). (x, y) is the sprite's top-left in pixels.
  function drawCharacterAt(ctx, unit, x, y, skin, pose, frame, col, facing, opts) {
    ctx.save();
    ctx.translate(x, y);
    paint(ctx, unit, buildCharacter(skin, pose, frame, col, opts), facing, W);
    ctx.restore();
  }

  function drawFx(ctx, unit, kind, frame, facing = 1) {
    const fx = FX[kind];
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, ctx.canvas.width, ctx.canvas.height);
    paint(ctx, unit, fx.build(frame), facing, fx.w);
  }

  function drawFxAt(ctx, unit, x, y, kind, frame, facing = 1) {
    ctx.save();
    ctx.translate(x, y);
    paint(ctx, unit, FX[kind].build(frame), facing, FX[kind].w);
    ctx.restore();
  }

  // ---- Custom sprite sheets (Aseprite JSON export) ---------------------------

  const POSE_FALLBACK = {
    rest: ['idle', 'rest'], walk: ['walk', 'idle'], type: ['type', 'work', 'idle'], keys: ['type', 'work', 'idle'], command: ['command', 'hammer', 'work', 'idle'], game: ['game', 'work', 'idle'],
    read: ['read', 'work', 'idle'], paint: ['paint', 'work', 'idle'], wait: ['wait', 'idle'], done: ['done', 'idle'],
    sleep: ['sleep', 'idle'], dangle: ['dangle', 'idle'], dance: ['dance', 'idle'],
  };

  function parseSheet(json) {
    const frames = Array.isArray(json.frames) ? json.frames : Object.values(json.frames || {});
    const list = frames.map((f) => ({ ...f.frame, duration: f.duration || 120 }));
    const tags = {};
    for (const t of json.meta?.frameTags || []) tags[t.name.toLowerCase()] = [t.from, t.to];
    return { frames: list, tags };
  }

  // Draws the frame for `pose` at time `now`, bottom-centred in a W x H sprite box.
  function drawCustomAt(ctx, unit, x, y, sheet, pose, now, facing) {
    if (!sheet?.img?.complete || !sheet.frames.length) return;
    const tag = (POSE_FALLBACK[pose] || ['idle']).map((n) => sheet.tags[n]).find(Boolean) || [0, 0];
    const [from, to] = tag;
    const span = sheet.frames.slice(from, to + 1);
    const total = span.reduce((s, f) => s + f.duration, 0) || 1;
    let t = now % total;
    let f = span[0];
    for (const fr of span) {
      if (t < fr.duration) { f = fr; break; }
      t -= fr.duration;
    }
    const dw = f.w * unit;
    const dh = f.h * unit;
    const dx = x + (W * unit - dw) / 2;
    const dy = y + H * unit - dh;
    ctx.save();
    ctx.imageSmoothingEnabled = false;
    if (facing < 0) {
      ctx.translate(dx + dw, dy);
      ctx.scale(-1, 1);
      ctx.drawImage(sheet.img, f.x, f.y, f.w, f.h, 0, 0, dw, dh);
    } else {
      ctx.drawImage(sheet.img, f.x, f.y, f.w, f.h, dx, dy, dw, dh);
    }
    ctx.restore();
  }

  // FNV-1a with a final avalanche, so ids that differ by one character still get far-apart hues.
  // Accepts a hue number directly, or any id string to hash.
  function colorsFor(id) {
    if (typeof id === 'number') return { main: `hsl(${id}, 65%, 55%)`, dark: `hsl(${id}, 60%, 38%)` };
    let h = 0x811c9dc5;
    for (const ch of String(id)) {
      h ^= ch.charCodeAt(0);
      h = Math.imul(h, 0x01000193);
    }
    h ^= h >>> 16;
    h = Math.imul(h, 0x45d9f3b);
    h ^= h >>> 16;
    const hue = (h >>> 0) % 360;
    return { main: `hsl(${hue}, 65%, 55%)`, dark: `hsl(${hue}, 60%, 38%)` };
  }

  // ---- Drawn characters ------------------------------------------------------
  // A drawing is a small picture, ART.W x ART.H fine pixels, feet on the bottom row. It is stored as
  // a palette and run-length text: { pal: ['#rrggbb', ...], px: '40.3a2b...' } where '.' is
  // see-through, a letter picks a palette colour and a number repeats the next pixel.
  // One picture is enough: the game finds the legs and makes it walk, breathe, nod, sit and jump.
  // Anyone who wants to can also draw a step, a working pose, a sleeping pose and a happy one.
  // The board is 48 wide (our game's characters are up to 42). The board used to be 32 wide, and a
  // picture that keeps to the middle 32 columns is still stored that way (no `w`), so drawings made
  // before, and apps that still have the narrow board, read it as before; one drawn wider says w: 48.
  // X, Y: where the board sits on a character's frame (fine px), centred on the body, feet on its
  // bottom row: where any character is cut out to start a drawing from.
  const ART_NARROW = 32;
  const ART = { W: 48, H: 44, X: 13 - (48 - ART_NARROW) / 2, Y: 10 };
  const ART_SIDE = (ART.W - ART_NARROW) / 2;
  // A picture of either width as a whole board's worth (a narrow one in the middle).
  function fitArt(px) {
    if (!Array.isArray(px) || px.length !== ART_NARROW * ART.H) return px;
    const out = new Array(ART.W * ART.H).fill(null);
    px.forEach((c, i) => { if (c) out[Math.floor(i / ART_NARROW) * ART.W + ART_SIDE + (i % ART_NARROW)] = c; });
    return out;
  }
  const ART_POSES = ['base', 'walk', 'work', 'sleep', 'happy'];
  const ART_KEYS = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';
  const DRAWN = {};

  function encodeArt(pic) {
    const full = fitArt(pic);
    // Nothing outside the middle 32 columns: stored narrow, as it always was.
    const narrow = full.every((c, i) => !c || (i % ART.W >= ART_SIDE && i % ART.W < ART_SIDE + ART_NARROW));
    const px = narrow ? full.filter((c, i) => i % ART.W >= ART_SIDE && i % ART.W < ART_SIDE + ART_NARROW) : full;
    const pal = [];
    const key = (c) => {
      if (!c) return '.';
      let i = pal.indexOf(c);
      if (i < 0) {
        if (pal.length >= ART_KEYS.length) i = 0; // never happens: drawings use far fewer colours
        else { pal.push(c); i = pal.length - 1; }
      }
      return ART_KEYS[i];
    };
    let out = '';
    for (let i = 0; i < px.length;) {
      const k = key(px[i]);
      let n = 1;
      while (i + n < px.length && key(px[i + n]) === k) n++;
      out += (n > 1 ? n : '') + k;
      i += n;
    }
    return narrow ? { pal, px: out } : { pal, px: out, w: ART.W };
  }

  function decodeArt(a) {
    const px = new Array(ART.W * ART.H).fill(null);
    if (!a || typeof a.px !== 'string') return px;
    // A narrow one (no w) goes in the middle.
    const w = a.w === ART.W ? ART.W : ART_NARROW;
    const side = (ART.W - w) / 2;
    const n = w * ART.H;
    let i = 0;
    for (const [, r, k] of a.px.matchAll(/(\d*)([.a-zA-Z])/g)) {
      const c = k === '.' ? null : a.pal?.[ART_KEYS.indexOf(k)] || null;
      for (let j = 0; j < (Number(r) || 1) && i < n; j++, i++) if (c) px[Math.floor(i / w) * ART.W + side + (i % w)] = c;
    }
    return px;
  }

  // Where the legs are: from the bottom up, the rows where the picture splits in two.
  function findLegs(px) {
    const W = ART.W;
    const runs = (y) => {
      const out = [];
      let from = -1;
      for (let x = 0; x <= W; x++) {
        const on = x < W && px[y * W + x];
        if (on && from < 0) from = x;
        if (!on && from >= 0) { out.push([from, x - 1]); from = -1; }
      }
      return out;
    };
    let top = -1;
    let bottom = -1;
    for (let y = 0; y < ART.H; y++) if (runs(y).length) { if (top < 0) top = y; bottom = y; }
    if (bottom < 0) return null;
    let y = bottom;
    let skipped = 0;
    while (y > top && runs(y).length < 2 && skipped < 2) { y--; skipped++; }
    let legTop = -1;
    const legEnd = y; // the lowest split row; anything below it was skipped as unsplit
    while (y > top && runs(y).length >= 2) { legTop = y; y--; }
    if (legTop < 0 || bottom - legTop < 1) return { top, bottom, legTop: null };
    // No higher than 45% up the picture, but never past the split rows: on a tiny picture that
    // limit can land on an empty row, with nothing to split.
    legTop = Math.min(Math.max(legTop, bottom - Math.floor((bottom - top) * 0.45)), legEnd);
    // Split the legs at the gap nearest the middle of the picture.
    const r = runs(legTop);
    const mid = (r[0][0] + r[r.length - 1][1]) / 2;
    let split = mid;
    let best = Infinity;
    for (let i = 1; i < r.length; i++) {
      const gap = (r[i - 1][1] + r[i][0]) / 2;
      if (Math.abs(gap - mid) < best) { best = Math.abs(gap - mid); split = gap; }
    }
    return { top, bottom, legTop, split };
  }

  // { base, walk?, work?, sleep?, happy? } of encoded (or already decoded) pictures.
  // Imported animations use a palette per frame. Decimal run lengths precede
  // a single UTF-16 index starting at A. A dot is transparent. Unlike the old
  // editable front this preserves full RGBA and is not limited to 52 colours.
  const MOTIONS = ['rest','walk','work','type','command','read','paint','game','wait','done','sleep','dance','dangle','throw','fall','rise','jump'];
  function packFrame(pic, ms = 120) {
    const pal = [], keys = new Map();
    let px = '';
    for (let i = 0; i < pic.length;) {
      const c = pic[i];
      let j = i + 1;
      while (j < pic.length && c === pic[j]) j++;
      if (c && !keys.has(c)) keys.set(c, String.fromCharCode(65 + pal.push(c) - 1));
      px += (j - i > 1 ? String(j - i) : '') + (c ? keys.get(c) : '.');
      i = j;
    }
    return { ms, pal, px };
  }
  function unpackFrame(fr) {
    const len = ART.W * ART.H;
    if (!fr || !Array.isArray(fr.pal) || fr.pal.length > len || !fr.pal.every(c => typeof c === 'string' && /^#[a-f0-9]{6}([a-f0-9]{2})?$/i.test(c))
      || typeof fr.px !== 'string' || fr.px.length > 2 * len || !Number.isInteger(fr.ms) || fr.ms < 1 || fr.ms > 60000) throw Error('frame');
    const pic = [];
    let n = 0;
    for (const ch of fr.px) {
      if (ch >= '0' && ch <= '9') { n = n * 10 + Number(ch); if (!n || n > len) throw Error('run'); continue; }
      const c = ch === '.' ? null : fr.pal[ch.charCodeAt(0) - 65];
      if (c === undefined || pic.length + (n || 1) > len) throw Error('pixel');
      pic.push(...Array(n || 1).fill(c));
      n = 0;
    }
    if (n || pic.length !== len) throw Error('size');
    return pic;
  }
  function decodeMotion(motion) {
    if (!motion || !Object.hasOwn(motion,'rest') || JSON.stringify(motion).length > 185000) throw Error('size');
    let count = 0;
    const clips = {};
    for (const [pose, clip] of Object.entries(motion)) {
      if (!MOTIONS.includes(pose) || !clip || !['loop','once','pingpong'].includes(clip.mode) || !Array.isArray(clip.frames)
        || !clip.frames.length || (count += clip.frames.length) > 180) throw Error('clip');
      const frames = clip.frames.map(f => ({ pic: unpackFrame(f), ms: f.ms }));
      if (clip.mode === 'pingpong') frames.push(...frames.slice(1,-1).reverse());
      clips[pose] = { frames, once: clip.mode === 'once', duration: frames.reduce((s,f) => s + f.ms,0) };
    }
    if (!clips.rest.frames[0].pic.some(Boolean)) throw Error('empty');
    return clips;
  }
  function motionClip(clips, pose) {
    if (pose === 'rest' && clips?.rest?.frames.length === 1) return null;
    return clips?.[pose] || (['type','command','read','paint','game'].includes(pose) ? clips?.work : null);
  }
  function motionIndex(clip, elapsed) {
    let t = Math.max(0,elapsed);
    if (!clip.once) t %= clip.duration;
    for (const [i, f] of clip.frames.entries()) {
      if (t < f.ms) return i;
      t -= f.ms;
    }
    return clip.frames.length - 1;
  }
  function hasMotion(id, pose) { return !!motionClip(DRAWN[id]?.clips, pose); }
  const clocks = new Map();
  function playback(d, pose, opts) {
    const now = opts.now ?? Date.now();
    const key = opts.actorId || 'preview';
    if (opts.elapsed != null) {
      const clip = motionClip(d.clips, pose);
      return clip ? motionIndex(clip, opts.elapsed) : -1;
    }
    if (clocks.size > 256) clocks.clear();
    let state = clocks.get(key);
    if (!state || state.pose !== pose || state.token !== d.token || state.last > now) {
      state = { token: d.token, pose, start: now }; clocks.set(key,state);
    }
    state.last = now;
    const clip = motionClip(d.clips, pose);
    return clip ? motionIndex(clip, now - state.start) : -1;
  }

  function makeDrawn(art) {
    const d = { cache: new Map() };
    for (const k of ART_POSES) if (art?.[k]) d[k] = Array.isArray(art[k]) ? fitArt(art[k]) : decodeArt(art[k]);
    if (art?.motion) {
      try { d.token = Symbol(); d.clips = decodeMotion(art.motion); d.base = d.clips.rest.frames[0].pic; }
      catch { /* A damaged animation can still use its ordinary front. */ }
    }
    d.base ||= new Array(ART.W * ART.H).fill(null);
    d.legs = findLegs(d.base);
    return d;
  }

  // The picture for a pose and step, as pixel moves: which picture, then where each part goes.
  function drawnFrame(d, pose, step) {
    const f = step % 2;
    const work = ['type', 'command', 'game', 'read', 'paint'].includes(pose);
    const legs = d.legs?.legTop != null ? d.legs : null;
    let pic = d.base;
    let all = [0, 0];
    let body = [0, 0];
    let legL = [0, 0];
    let legR = [0, 0];
    let mirror = false;
    let feetOnly = false;
    if (pose === 'walk' && d.walk) { pic = step % 2 ? d.base : d.walk; body = [0, step % 2]; }
    else if (pose === 'walk' && legs) {
      const s4 = step % 4;
      legL = [[-1, 0, 1, 0][s4], [-1, 0, 0, 0][s4]];
      legR = [[1, 0, -1, 0][s4], [0, 0, -1, 0][s4]];
      body = [0, s4 % 2];
    } else if (pose === 'walk') all = [0, step % 2 ? -1 : 0];
    else if (pose === 'rest') body = [0, BREATH[step % 8]];
    else if (work && d.work) pic = f ? d.work : d.base;
    else if (work) body = [0, f];
    else if (pose === 'sleep' && d.sleep) pic = d.sleep;
    else if (pose === 'sleep' && legs) { feetOnly = true; body = [0, legs.bottom - legs.legTop - 1 + f]; }
    else if (pose === 'sleep') body = [0, f];
    else if (pose === 'done') { pic = d.happy || d.base; all = [0, f ? 0 : -3]; }
    else if (pose === 'dance') { pic = d.happy || d.base; all = [f ? 1 : -1, f ? -1 : 0]; mirror = !!f; }
    else if (pose === 'dangle' && legs) { legL = [f ? 1 : -1, 0]; legR = [f ? -1 : 1, 0]; }
    if (pic !== d.base) return { pic, parts: [{ all: true, at: [all[0] + body[0], all[1] + body[1]] }], mirror };
    return { pic, legs, all, body, legL, legR, mirror, feetOnly };
  }

  function drawnBody(d, pose, step, col, ox, oy, opts) {
    const index = d.clips ? playback(d, pose, opts) : -1;
    const key = index >= 0 ? `clip:${pose}:${index}:${ox}:${oy}` : `${pose}:${pose === 'walk' ? step % 4 : pose === 'rest' ? step % 8 : step % 2}:${ox}:${oy}`;
    let groups = d.cache.get(key);
    if (!groups) {
      const fr = index < 0 ? drawnFrame(d, pose, step)
        : { pic: motionClip(d.clips, pose).frames[index].pic, parts: [{ at: [0, 0] }] };
      const W = ART.W;
      const x0 = ox + 14 - W / 2;
      const y0 = oy + BOX.H - ART.H;
      // Legs behind, body over them; each part keeps its own offset.
      const layers = [];
      if (fr.parts) layers.push({ test: () => true, at: fr.parts[0].at });
      else if (fr.legs) {
        const { legTop, split, bottom } = fr.legs;
        const leg = (left, mv) => ({ test: (x, y) => y >= legTop && (left ? x < split : x >= split) && (!fr.feetOnly || y >= bottom - 1), at: [fr.all[0] + mv[0], fr.all[1] + mv[1]] });
        layers.push(leg(true, fr.legL), leg(false, fr.legR), { test: (x, y) => y < legTop, at: [fr.all[0] + fr.body[0], fr.all[1] + fr.body[1]] });
      } else layers.push({ test: () => true, at: [fr.all[0] + fr.body[0], fr.all[1] + fr.body[1]] });
      const details = [];
      for (const { test, at } of layers) {
        for (let y = 0; y < ART.H; y++) {
          let run = null;
          for (let x = 0; x <= W; x++) {
            const sx = fr.mirror ? W - 1 - x : x;
            const c = x < W && test(sx, y) ? fr.pic[y * W + sx] : null;
            if (run && run.c === c) { run.w++; continue; }
            if (run?.c) details.push([x0 + at[0] + run.x, y0 + at[1] + y, run.w, 1, run.c]);
            run = { x, w: 1, c };
          }
        }
      }
      groups = [{ rects: [], details }];
      d.cache.set(key, groups);
    }
    if (index >= 0) return [...groups];
    const out = [...groups];
    const bag = bagOf(null, col);
    propParts((key, x = 0, y = 0) => out.push(part(key, ox + x, oy + y, bag)), pose, step % 2, 0);
    return out;
  }

  // ---- Characters from our game -----------------------------------------------
  // Mia and Bunbun from Monster Meal Time, every frame as the game draws them (Art.game: a PNG per
  // character, a row per animation). They play by the clock, like the game does, not by the steps
  // the rest step through; the pages that keep a drawn picture redraw them as often as Sprites.tick
  // says.
  const gameOf = (skinId) => (typeof skinId === 'string' && Art.game(skinId)) || null;
  const GAME_POSE = { walk: 'walk', done: 'happy', dance: 'happy', sleep: 'sleep' };
  const GAME_CACHE = new Map();
  function gameAnim(skinId, pose) {
    const g = gameOf(skinId);
    return g.anims[GAME_POSE[pose]] || g.anims.idle;
  }
  function gameFrame(anim, now) {
    const total = anim.ms.reduce((s, v) => s + v, 0) || 1;
    let t = now % total;
    for (let i = 0; i < anim.ms.length; i++) {
      if (t < anim.ms[i]) return i;
      t -= anim.ms[i];
    }
    return 0;
  }
  function gameBody(skinId, pose, step, col, ox, oy) {
    const g = gameOf(skinId);
    const anim = gameAnim(skinId, pose);
    const i = gameFrame(anim, Date.now());
    const key = `${skinId}:${GAME_POSE[pose] || 'idle'}:${i}:${ox}:${oy}`;
    let details = GAME_CACHE.get(key);
    if (!details) {
      details = [];
      const x0 = ox + BOX.W / 2 + anim.x;
      const y0 = oy + BOX.H + anim.y;
      const px = g.pixels(anim, i);
      for (let y = 0; y < anim.h; y++) {
        let run = null;
        for (let x = 0; x <= anim.w; x++) {
          const c = x < anim.w ? px[y * anim.w + x] : null;
          if (run && run.c === c) { run.w++; continue; }
          if (run?.c) details.push([x0 + run.x, y0 + y, run.w, 1, run.c]);
          run = { x, w: 1, c };
        }
      }
      if (GAME_CACHE.size > 400) GAME_CACHE.clear();
      GAME_CACHE.set(key, details);
    }
    const out = [{ rects: [], details }];
    if (!GAME_POSE[pose]) {
      const bag = bagOf(null, col);
      propParts((key, x = 0, y = 0) => out.push(part(key, ox + x, oy + y, bag)), pose, step % 2, 0);
    }
    return out;
  }
  // Which frame a game character is on now ('' for everyone else): part of a page's redraw key.
  function tick(skinId, now = Date.now(), pose, actorId) {
    const d = DRAWN[skinId];
    if (d?.clips) return pose ? playback(d, pose, { now, actorId }) : Math.floor(now / 50);
    return gameOf(skinId) ? Math.floor(now / 100) : '';
  }
  // How far (logical pixels, each side) a game character reaches past the room-size box.
  function spill(skinId) {
    if (DRAWN[skinId]?.clips) return 5;
    const g = gameOf(skinId);
    if (!g) return 0;
    let most = 0;
    for (const a of Object.values(g.anims)) most = Math.max(most, -(BOX.W / 2 + a.x) - (MINI.W * RES - BOX.W) / 2, BOX.W / 2 + a.x + a.w - BOX.W - (MINI.W * RES - BOX.W) / 2);
    return Math.max(0, Math.ceil(most / RES));
  }

  // Registers drawn characters (and friends' dress-up characters) as skins 'draw:<id>'.
  function useDrawings(list = []) {
    for (const k of Object.keys(DRAWN)) if (k.startsWith('draw:') && !k.startsWith('draw:__')) delete DRAWN[k];
    for (const k of Object.keys(SKINS)) if (k.startsWith('draw:') && !k.startsWith('draw:__')) delete SKINS[k];
    for (const m of list) {
      if (m.art) DRAWN[`draw:${m.id}`] = makeDrawn(m.art);
      else if (m.recipe) SKINS[`draw:${m.id}`] = skinFor(m.recipe);
    }
  }
  // A drawing being painted right now (no saving): skin 'draw:__<name>'.
  function setDrawing(name, art) {
    if (art) DRAWN[`draw:__${name}`] = makeDrawn(art);
    else delete DRAWN[`draw:__${name}`];
  }

  // ---- The character studio --------------------------------------------------
  // A home-made character is a recipe: a head, hair, a body, a tail, a cape or a backpack, and a
  // few colours. It becomes a skin like any other ('mix:<id>'). Parts that come from a recruited
  // character unlock with that character.
  const PARTS = {
    head: { face: '人臉', cat: '貓貓', bunny: '兔兔', robot: '機器人', droid: '暴走機器人', ninja: '忍者頭巾', astronaut: '太空頭盔', helmet: '白盔' },
    hat: { none: '光頭', hair: '短髮', messy: '亂髮', chef: '廚師帽', spiky: '刺蝟頭', crown: '王冠', dragonhelm: '龍角頭盔', starhat: '星星帽' },
    body: { shirt: '襯衫', labcoat: '實驗袍', fur: '毛茸茸', metal: '金屬', mech: '機甲', gi: '忍者服', apron: '圍裙', suit: '太空衣', plain: '素面', jacket: '皮衣', robe: '王袍', armor: '鎧甲', starrobe: '星空袍' },
    extra: { none: '無', tail: '貓尾巴', cape: '披風', backpack: '背包', specs: '眼鏡' },
  };
  const PART_FROM = {
    'head:ninja': 'ninja', 'body:gi': 'ninja', 'hat:chef': 'chef', 'body:apron': 'chef', 'head:astronaut': 'astronaut',
    'head:cat': 'cat', 'head:bunny': 'bunny', 'head:robot': 'robot', 'head:droid': 'droid',
    'body:suit': 'astronaut', 'extra:backpack': 'astronaut', 'head:helmet': 'commander', 'body:plain': 'commander',
    'extra:cape': 'commander', 'hat:spiky': 'rockstar', 'body:jacket': 'rockstar', 'hat:crown': 'king', 'body:robe': 'king',
    'hat:dragonhelm': 'dragonknight', 'body:armor': 'dragonknight', 'hat:starhat': 'astronomer', 'body:starrobe': 'astronomer',
  };
  // Colour swatches to pick from: skin or fur, clothes, trousers, shoes, hair.
  const SWATCHES = {
    skin: ['#f6cfa6', '#e8b48a', '#c98e64', '#8d5a3c', '#f6f4f0', '#f0a35e', '#9a9aa6', '#b8c0cc'],
    body: ['#f4f4f6', '#e2564a', '#f0b54d', '#7cc47f', '#5aa7ff', '#8a6ad8', '#ff8fb1', '#34373f'],
    leg: ['#3b4256', '#6b4a32', '#5a7a4a', '#2c3a5a', '#7a2a3a', '#d8d4cc', '#34373f', '#4a5a8a'],
    boot: ['#262a38', '#5a3a24', '#c9473d', '#f4f4f6', '#3a5a8a', '#e8b13a'],
    hair: ['#3a2a20', '#6b4423', '#d9a24a', '#e8e0d0', '#c9473d', '#5aa7ff', '#ff8fb1', '#2b2233'],
  };
  const FURRY = new Set(['cat', 'bunny']);
  function composeSkin(r = {}) {
    const C = r.colors || {};
    const head = PARTS.head[r.head] ? r.head : 'face';
    const body = PARTS.body[r.body] ? r.body : 'shirt';
    const extra = PARTS.extra[r.extra] ? r.extra : 'none';
    // Fur heads and metal heads take their colour from the "skin" swatch; clothes from "body".
    const skin = C.skin || PAL.skin;
    const cloth = C.body || '#f4f4f6';
    const coat = FURRY.has(head) || ['robot', 'droid', 'astronaut', 'helmet'].includes(head) ? skin : cloth;
    return {
      head,
      hat: head === 'face' && PARTS.hat[r.hat] && r.hat !== 'none' ? r.hat : undefined,
      specs: extra === 'specs' && head === 'face',
      body,
      tail: extra === 'tail' || undefined,
      cape: extra === 'cape',
      backpack: extra === 'backpack',
      c: {
        skin, hair: C.hair || '#3a2a20', body: cloth, bodyShade: dark(cloth), belly: lite(cloth), trim: dark(cloth),
        leg: C.leg || '#3b4256', boot: C.boot || '#262a38', hand: head === 'face' || head === 'ninja' ? skin : coat,
        head: head === 'ninja' ? cloth : coat, headShade: dark(coat), helmet: coat, helmetShade: dark(coat),
        plate: lite(coat), face: '#16171c', glow: '#d8f1ff',
        cape: C.cape || '#b8323a', capeDark: dark(C.cape || '#b8323a'), capeLite: lite(C.cape || '#b8323a'),
      },
    };
  }
  // A furry head on a furry body is one creature, all in the fur colour.
  function skinFor(recipe) {
    const sk = composeSkin(recipe);
    if (FURRY.has(sk.head) && sk.body === 'fur') {
      Object.assign(sk.c, { body: sk.c.head, bodyShade: dark(sk.c.head), belly: lite(sk.c.head), leg: sk.c.head, boot: dark(sk.c.head) });
    }
    return sk;
  }
  function useCustoms(list = []) {
    for (const k of Object.keys(SKINS)) if (k.startsWith('mix:')) delete SKINS[k];
    for (const m of list) SKINS[`mix:${m.id}`] = skinFor(m.recipe);
  }

  // The little knight of Number Dungeon, as his author drew him for this: a white helm with rounded
  // corners and an off-centre black T, on the middle 32 columns of the board (Art.picture).
  Object.defineProperty(DRAWN, 'knight', {
    configurable: true,
    enumerable: true,
    get() {
      const d = makeDrawn({ base: fitArt(Art.picture('knight') || []) });
      Object.defineProperty(DRAWN, 'knight', { value: d, configurable: true, enumerable: true, writable: true });
      return d;
    },
  });
  // (米亞 and 邦邦 from our game Monster Meal Time are drawn from the game's own frames: Art.game.)

  return {
    W, H, RES, SKINS, FX, MINI, shade, dark, lite,
    buildCharacter, buildMini, drawMiniAt, drawAccessoryIcon, drawCharacterAt, drawFx, drawFxAt, paint,
    parseSheet, drawCustomAt, colorsFor,
    PARTS, PART_FROM, SWATCHES, skinFor, useCustoms, useFits, SLOTS, extraSlot, wornList, wearToggle, FIT_MAX,
    MOTIONS, packFrame, unpackFrame, decodeMotion, motionClip, motionIndex, hasMotion,
    ART, ART_NARROW, ART_POSES, encodeArt, decodeArt, fitArt, useDrawings, setDrawing,
    tick, spill,
  };
});
