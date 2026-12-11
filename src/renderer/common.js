/* global Sprites, Catalog */
// Helpers shared by the strip and room views.
(function () {
  window.addEventListener('error', (e) => console.error(`[uncaught] ${e.message} @ ${e.filename?.split('/').pop()}:${e.lineno}`));
  window.addEventListener('unhandledrejection', (e) => console.error(`[unhandled] ${e.reason?.stack || e.reason}`));
  const { STATIONS } = Catalog;

  const STATE_LABEL = {
    idle: '閒著', think: '思考中', work: '工作中', wait: '等你批准', done: '完成！', sleep: '睡覺中', leaving: '下班',
  };

  const POSE_SPEED = { command: 220, game: 260, type: 180, read: 600, paint: 400, dance: 300, rest: 160, sleep: 1400, wait: 250, done: 200, walk: 110 };
  // Walking is a 4-step cycle and idling an 8-frame breath; everything else flips between two frames.
  const POSE_FRAMES = { walk: 4, rest: 8 };

  function poseFor(actor, { moving, dragging, now, atStation = true }) {
    let pose = 'rest';
    let station = null;
    if (dragging) pose = 'dangle';
    else if (moving) pose = 'walk';
    else {
      switch (actor.state) {
        case 'think': pose = 'rest'; break;
        case 'work':
          station = STATIONS[actor.station] ? actor.station : 'code';
          pose = atStation ? STATIONS[station].pose : 'rest';
          break;
        case 'wait': pose = 'wait'; break;
        case 'done': pose = 'done'; break;
        case 'sleep': pose = 'sleep'; break;
        default: pose = 'rest';
      }
    }
    const speed = actor.state === 'think' && pose === 'rest' ? 220 : POSE_SPEED[pose] || 700;
    return { pose, frame: Math.floor(now / speed) % (POSE_FRAMES[pose] || 2), station };
  }

  const mmss = (ms) => `${Math.floor(ms / 60000)}:${String(Math.floor((ms % 60000) / 1000)).padStart(2, '0')}`;

  // The bubbles' words follow the language the page was given (setLang); Chinese until then.
  let en = false;
  const setLang = (l) => { en = l === 'en'; };
  // The words in the page's language: Chinese, or English when it was given 'en'.
  const L = (zh, english) => (en ? english : zh);
  function bubbleFor(actor, now) {
    if (actor.say && actor.say.until > now) return { text: actor.say.text, cls: actor.say.cls || '' };
    if (actor.focus) {
      const left = Math.max(0, actor.focus.endsAt - now);
      return actor.focus.phase === 'focus' ? { text: `🍅 ${mmss(left)}`, cls: 'focus' } : { text: `☕ ${en ? 'Break' : '休息'} ${mmss(left)}`, cls: 'success' };
    }
    if (actor.kind === 'user' || actor.kind === 'resident') return null;
    switch (actor.state) {
      case 'think': return { text: `💭 ${en ? 'Thinking' : '思考中'}${'.'.repeat(1 + (Math.floor(now / 400) % 3))}`, cls: '' };
      case 'work': return { text: `${actor.icon || '🛠️'} ${actor.label}`.trim(), cls: '' };
      case 'wait': return { text: `❗ ${en ? 'Needs your OK' : '等你批准'}${actor.label ? `${en ? ': ' : '：'}${actor.label}` : ''}`, cls: 'alert' };
      case 'done': return { text: en ? '✨ Done!' : '✨ 完成！', cls: 'success' };
      default: return null;
    }
  }

  function infoRows(actor, now) {
    const mins = Math.floor((now - actor.startedAt) / 60000);
    const activity = actor.state === 'work' || actor.state === 'wait'
      ? `${STATE_LABEL[actor.state]} · ${actor.icon || ''} ${actor.label}`.replace(/\s+/g, ' ').trim()
      : STATE_LABEL[actor.state] || actor.state;
    const rows = [['狀態', activity]];
    if (actor.kind === 'user') {
      if (actor.focus) rows.push(['番茄鐘', `${actor.focus.phase === 'focus' ? '專注' : '休息'} ${mmss(Math.max(0, actor.focus.endsAt - now))}`]);
      rows.push(['陪伴', mins < 1 ? '剛剛' : `${mins} 分鐘`]);
    } else if (actor.kind === 'resident') {
      rows.push(['身分', '🏡 住在這裡的居民']);
      rows.push(['今天', mins < 1 ? '剛起床' : `醒著 ${mins} 分鐘`]);
    } else {
      rows.push(['最後交代', actor.prompt || '—']);
      rows.push(['上工', mins < 1 ? '剛剛' : `${mins} 分鐘`]);
      rows.push(['小幫手', actor.helpers ? `${actor.helpers} 位` : '—']);
      rows.push(['來源', actor.source === 'claude' ? `Claude Code · ${actor.id.split(':')[1].slice(0, 8)}` : actor.source]);
    }
    return rows;
  }

  // Custom Aseprite sheets: id -> { img, frames, tags }.
  const sheets = new Map();
  function loadSheets(assets) {
    sheets.clear();
    for (const c of assets?.characters || []) {
      const img = new Image();
      img.src = c.dataUrl;
      sheets.set(c.id, { img, ...Sprites.parseSheet(c.json) });
    }
  }

  // Draws an actor's sprite with its top-left at (x, y) on ctx.
  function drawActorAt(ctx, unit, x, y, actor, pose, frame, facing, opts, now) {
    const colors = Sprites.colorsFor(actor.hue ?? actor.id);
    if (actor.skin?.startsWith('custom:') && sheets.has(actor.skin)) {
      Sprites.drawCustomAt(ctx, unit, x, y, sheets.get(actor.skin), pose, now, facing);
    } else {
      Sprites.drawCharacterAt(ctx, unit, x, y, actor.skin || 'office', pose, frame, colors, facing, { accessory: actor.accessory, ...opts });
    }
  }

  // Room-scale (12x16) version; (x, y) is the top-left of the 14x18 mini grid.
  function drawMiniAt(ctx, unit, x, y, actor, pose, frame, facing, now) {
    if (actor.skin?.startsWith('custom:') && sheets.has(actor.skin)) {
      const half = unit / 2;
      Sprites.drawCustomAt(ctx, half, x + (Sprites.MINI.W * unit - Sprites.W * half) / 2, y + (Sprites.MINI.H * unit - Sprites.H * half), sheets.get(actor.skin), pose, now, facing);
      return;
    }
    Sprites.drawMiniAt(ctx, unit, x, y, actor.skin || 'office', pose, frame, Sprites.colorsFor(actor.hue ?? actor.id), facing, { accessory: actor.accessory });
  }

  // A mate drawn tipped over by `deg` (clockwise) about (px, py), in art pixels from the top left of
  // its box (2 to a mini pixel): turned at the art's own size, every pixel taken whole from the nearest
  // one, then blown up square, so it stays pixel art (no smeared, slanted pixels). Steps of 6 degrees.
  const tiltA = document.createElement('canvas');
  const tiltB = document.createElement('canvas');
  const TILT_PAD = 12;
  function drawMiniTilted(ctx, unit, x, y, actor, pose, frame, facing, now, deg, px, py, tint) {
    const step = Math.round(deg / 6) * 6;
    if (!step) { drawMiniAt(ctx, unit, x, y, actor, pose, frame, facing, now); return; }
    const P = TILT_PAD, w = Sprites.MINI.W * 2 + 2 * P, h = Sprites.MINI.H * 2 + P;
    tiltA.width = w; tiltA.height = h;
    const a = tiltA.getContext('2d');
    a.imageSmoothingEnabled = false;
    drawMiniAt(a, 2, P, P, actor, pose, frame, facing, now);
    if (tint) { a.globalCompositeOperation = 'source-in'; a.fillStyle = tint; a.fillRect(0, 0, w, h); }
    const D = 2 * Math.ceil(Math.hypot(w, h));
    tiltB.width = D; tiltB.height = D;
    const b = tiltB.getContext('2d');
    b.imageSmoothingEnabled = false;
    b.translate(D / 2, D / 2);
    b.rotate((step * Math.PI) / 180);
    b.drawImage(tiltA, -(px + P), -(py + P));
    const s = unit / 2;
    const was = ctx.imageSmoothingEnabled;
    ctx.imageSmoothingEnabled = false;
    ctx.drawImage(tiltB, Math.round(x + px * s - (D / 2) * s), Math.round(y + py * s - (D / 2) * s), Math.round(D * s), Math.round(D * s));
    ctx.imageSmoothingEnabled = was;
  }
  // The same, flat in one colour (a trail's afterimage).
  function drawMiniTinted(ctx, unit, x, y, actor, pose, frame, facing, now, tint, deg = 0, px = 0, py = 0) {
    if (Math.round(deg / 6)) { drawMiniTilted(ctx, unit, x, y, actor, pose, frame, facing, now, deg, px, py, tint); return; }
    const P = TILT_PAD, w = Sprites.MINI.W * 2 + 2 * P, h = Sprites.MINI.H * 2 + P;
    tiltA.width = w; tiltA.height = h;
    const a = tiltA.getContext('2d');
    a.imageSmoothingEnabled = false;
    drawMiniAt(a, 2, P, P, actor, pose, frame, facing, now);
    a.globalCompositeOperation = 'source-in'; a.fillStyle = tint; a.fillRect(0, 0, w, h);
    const s = unit / 2, was = ctx.imageSmoothingEnabled;
    ctx.imageSmoothingEnabled = false;
    ctx.drawImage(tiltA, Math.round(x - P * s), Math.round(y - P * s), Math.round(w * s), Math.round(h * s));
    ctx.imageSmoothingEnabled = was;
  }

  const colorOf = (actor) => Sprites.colorsFor(actor.hue ?? actor.id);

  // `fn(dpr)` whenever the window's pixel density changes: moved onto a screen with other scaling,
  // or the scaling itself changed. Pages size their canvases in whole device pixels, so they redo it.
  function onDprChange(fn) {
    const watch = () => matchMedia(`(resolution: ${window.devicePixelRatio}dppx)`)
      .addEventListener('change', () => { fn(window.devicePixelRatio || 1); watch(); }, { once: true });
    watch();
  }

  // The level with a bar of how far it is to the next one, and the coins, for a toolbar.
  function showPurse(levelEl, coinsEl, p) {
    const span = p.levelCeil - p.levelFloor;
    const got = p.xp - p.levelFloor;
    const fill = span > 0 ? Math.max(0, Math.min(100, Math.round((got / span) * 100))) : 100;
    levelEl.innerHTML = `<b>Lv.${p.level}</b><span class="meter"><i style="--fill:${fill}%"></i></span>`;
    levelEl.title = `經驗值 ${got}/${span}，再 ${Math.max(0, span - got)} 就升到 Lv.${p.level + 1}`;
    coinsEl.innerHTML = window.Icons?.svg('coin') || '';
    coinsEl.append(String(p.coins));
    coinsEl.title = `${p.coins} 金幣`;
  }

  // ---- Bubbles (room.js and the island) ----
  // A bubble the way Monster Meal Time's dialogue comes up (the Mac's BubbleLine): it pops out, its
  // letters one after another, each from small to a little too big and back. A new line keeps the
  // letters it shares with the old one and pops only the rest, the frame stretching to the new width
  // (and colour); closing, the letters shrink away from the last one back, the frame narrows and the
  // whole thing fades. `v.bubble` is the element, `v.line` its state. Times in ms.
  const bclamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));
  const BUBBLE = { charTime: 250, stagger: 25, popTime: 200, lead: 60, sizeTime: 300, outTime: 300, charOut: 120 };
  const graphemes = (text) => (typeof Intl !== 'undefined' && Intl.Segmenter
    ? [...new Intl.Segmenter(undefined, { granularity: 'grapheme' }).segment(text)].map((s) => s.segment) : Array.from(text));
  // From `from` times its size quickly up to `peak`, then slowly back to 1 (the game's EaseOutElasticScale).
  function bounce(t, from, peak) {
    const k = bclamp(t, 0, 1);
    if (k < 0.4) return from + (peak - from) * (1 - (1 - k / 0.4) ** 3);
    return peak + (1 - peak) * (1 - (1 - (k - 0.4) / 0.6) ** 2);
  }
  // Many letters come closer together: a whole line is out within half a second.
  const bubbleStep = (n) => (n > 1 ? Math.min(BUBBLE.stagger, 500 / n) : 0);
  // How wide the frame leaves room for the words right now: there fast, a touch too far, and back.
  function bubbleWide(l, now) {
    const u = bclamp((now - l.sized) / BUBBLE.sizeTime, 0, 1) - 1;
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
      let a = bclamp(t * 3, 0, 1);
      if (l.gone !== null) {
        const o = bclamp((now - (l.gone + (n - 1 - i) * outStep)) / BUBBLE.charOut, 0, 1);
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
    let a = bclamp(t * 3, 0, 1);
    if (l.gone !== null) {
      // Still there while the frame narrows; over the second half it shrinks a little and fades.
      const o = bclamp(((now - l.gone) / BUBBLE.outTime - 0.45) / 0.55, 0, 1);
      s *= 1 - 0.25 * o * o;
      a *= 1 - o * o;
    }
    v.bubble.style.scale = s.toFixed(3);
    v.bubble.style.opacity = a.toFixed(3);
    return true;
  }

  // A mate held by the head swings like a pendulum under the hand: the hand speeding up or slowing
  // down sideways pushes it (it lags behind, then swings past), gravity brings it back, and it swings
  // a few times before it hangs still. `s` keeps the state between frames; `x` is where the hand is
  // (any unit, about one per art pixel), `dt` in seconds; `held` false: it settles back upright,
  // quickly (let go, it is falling or standing). Gives the angle in degrees, clockwise (the body out to
  // the left of the head while the hand goes right), -180 to 180.
  const SWING = { w0: 6.5, damp: 1.4, settle: 9, reach: 34 };
  function swing(s, x, dt, held = true) {
    dt = Math.min(0.05, Math.max(0.001, dt));
    if (s.x === undefined) Object.assign(s, { x, v: 0, a: 0, w: 0, acc: 0 });
    let acc = 0;
    if (held) {
      // The hand's speed, smoothed a little (the pointer comes in steps), and how fast that changes.
      const v = s.v + ((x - s.x) / dt - s.v) * (1 - Math.exp(-dt * 30));
      acc = Math.max(-12000, Math.min(12000, (v - s.v) / dt));
      s.v = v;
    } else s.v = 0;
    s.x = x;
    const w0 = SWING.w0 * SWING.w0;
    s.w += (-w0 * Math.sin(s.a) + (acc / SWING.reach) * Math.cos(s.a) - (held ? SWING.damp : SWING.settle) * s.w) * dt;
    s.a += s.w * dt;
    // Swung hard enough it goes right over the top and round (no stop): kept within one turn.
    if (s.a > Math.PI) s.a -= 2 * Math.PI;
    else if (s.a < -Math.PI) s.a += 2 * Math.PI;
    return (s.a * 180) / Math.PI;
  }

  // A mate knocked over (the island's edge and the room alike): tipping about a foot, `a` degrees over
  // and `w` degrees a second, towards `side` (1 or -1). Down: faster and faster as it goes (gravity),
  // a small bounce off the ground at 90. Not down any more: back up at a steady 260 degrees a second.
  function topple(a, w, side, dt, down) {
    if (!down) return { a: a - side * Math.min(Math.abs(a), 260 * dt), w };
    w += side * (160 + 1500 * Math.sin((Math.abs(a) * Math.PI) / 180)) * dt;
    a += w * dt;
    if (Math.abs(a) >= 90) { a = side * 90; w = Math.abs(w) > 60 ? -w * 0.28 : 0; }
    return { a, w };
  }
  // Afterimages behind a mate going fast: one every `every` ms, `keep` of them at most, each gone in `ms`.
  const TRAIL = { ms: 260, every: 30, keep: 12 };

  window.Common = { setLang, L, colorOf, drawMiniAt, drawMiniTilted, drawMiniTinted, swing, topple, TRAIL, setBubble, STATE_LABEL, poseFor, bubbleFor, infoRows, loadSheets, drawActorAt, mmss, sheets, onDprChange, showPurse };
})();
