/* global Sprites, Catalog */
// Helpers shared by the island (isle) and the room window.
(function () {
  window.addEventListener('error', (e) => console.error(`[uncaught] ${e.message} @ ${e.filename?.split('/').pop()}:${e.lineno}`));
  window.addEventListener('unhandledrejection', (e) => console.error(`[unhandled] ${e.reason?.stack || e.reason}`));
  const { STATIONS } = Catalog;

  const POSE_SPEED = { command: 220, game: 260, type: 180, read: 600, paint: 400, dance: 300, rest: 160, sleep: 1400, wait: 250, done: 200, walk: 110 };
  // Walking is a 4-step cycle and idling an 8-frame breath; everything else flips between two frames.
  const POSE_FRAMES = { walk: 4, rest: 8 };

  // Your hands (main's fx 'input': a key or a click, never which): how many so far and when the last.
  // Your mate takes a frame a press from it at work in the room and at its keyboard on the island, and
  // holds still between them.
  const input = { count: 0, at: 0 };
  const pressed = () => { input.count++; input.at = Date.now(); };
  // Pressing away now: a press within the last `within` ms (none ever: the helper isn't telling).
  const typing = (now = Date.now(), within = 2000) => input.count > 0 && now - input.at < within;
  const WORK_POSES = new Set(['type', 'command', 'read', 'paint', 'game']);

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

  // Theme colours (Theme.swift on the Mac): the one the island's settings name, a light one for buttons
  // and progress and a deep one. A save can also hold "#rrggbb" from the hue pad (the light one); the
  // deep one is then the same hue, stronger and a little darker.
  const THEMES = [
    ['amber', '暖黃', 'Amber', '#FBB954', '#E6904E'], ['rose', '玫瑰', 'Rose', '#F68181', '#F04F78'], ['sky', '天藍', 'Sky', '#8FD3FF', '#4D9BE6'],
    ['mint', '薄荷', 'Mint', '#8FF8E2', '#30E1B9'], ['violet', '紫', 'Violet', '#C9A8FF', '#A884F3'], ['mono', '白', 'Mono', '#FFFFFF', '#C7DCD0'],
  ];
  const isHex = (v) => typeof v === 'string' && /^#[0-9a-f]{6}$/i.test(v);
  const hsbOf = (hex) => {
    const v = parseInt((isHex(hex) ? hex : '#fbb954').slice(1), 16);
    const [r, g, b] = [(v >> 16) & 255, (v >> 8) & 255, v & 255].map((x) => x / 255);
    const max = Math.max(r, g, b);
    const d = max - Math.min(r, g, b);
    let h = 0;
    if (d) h = max === r ? ((g - b) / d) % 6 : max === g ? (b - r) / d + 2 : (r - g) / d + 4;
    return { h: ((h / 6) + 1) % 1, s: max ? d / max : 0, b: max };
  };
  const hsbHex = (h, s, b) => {
    const f = (n) => { const k = (n + h * 6) % 6; return b - b * s * Math.max(0, Math.min(k, 4 - k, 1)); };
    return `#${[f(5), f(3), f(1)].map((v) => Math.round(v * 255).toString(16).padStart(2, '0')).join('')}`;
  };
  function themeOf(v) {
    if (isHex(v)) {
      const c = hsbOf(v);
      return ['custom', '自己調的', 'Custom', hsbHex(c.h, c.s, c.b), hsbHex(c.h, Math.min(1, c.s + 0.2), c.b * 0.9)];
    }
    return THEMES.find((t) => t[0] === v) || THEMES[0];
  }
  // The page's accent (tokens.css): the theme's light and deep colours.
  function applyTheme(v, root = document.documentElement) {
    const t = themeOf(v);
    root.style.setProperty('--accent', t[3]);
    root.style.setProperty('--accent-deep', t[4]);
    return t;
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
      case 'done': return { text: en ? '✅ Done!' : '✅ 完成！', cls: 'success' };
      default: return null;
    }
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
      Sprites.drawCharacterAt(ctx, unit, x, y, actor.skin || 'office', pose, frame, colors, facing, { now, actorId: actor.id, accessory: actor.accessory, ...opts });
    }
  }

  // Room-scale (12x16) version; (x, y) is the top-left of the 14x18 mini grid.
  function drawMiniAt(ctx, unit, x, y, actor, pose, frame, facing, now) {
    if (actor.skin?.startsWith('custom:') && sheets.has(actor.skin)) {
      const half = unit / 2;
      Sprites.drawCustomAt(ctx, half, x + (Sprites.MINI.W * unit - Sprites.W * half) / 2, y + (Sprites.MINI.H * unit - Sprites.H * half), sheets.get(actor.skin), pose, now, facing);
      return;
    }
    Sprites.drawMiniAt(ctx, unit, x, y, actor.skin || 'office', pose, frame, Sprites.colorsFor(actor.hue ?? actor.id), facing, { now, actorId: actor.id, accessory: actor.accessory });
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
    if (actor.skin?.startsWith('draw:')) actor = { ...actor, id: 'trail:' + actor.id };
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

  // ---- The bar over your mate and the gains popping up (the island's edge and the room window) ----
  // The engine counts the computer in use a second at a time while you're not away (actors.js tick) and
  // pays a coin every Catalog.BONUS_COIN_EVERY points of today's bonus. A page sees the minutes in progress.stats and counts
  // the seconds itself from the last minute it saw, stopped while you're away: (progress, your actor,
  // seconds since the last frame) -> 0...1 to the next coin, null while away. Desk.earnFill on the Mac.
  function earnClock() {
    let mins = null;
    let secs = 0;
    return (progress, me, dt) => {
      const m = progress?.stats?.activeMinutes;
      const b = progress?.bonus || 0;
      // Away, or today's bonus is full (nothing more until tomorrow): no bar.
      if (typeof m !== 'number' || !me || me.state === 'sleep' || b >= Catalog.BONUS_POINTS) return null;
      if (m !== mins) { mins = m; secs = 0; }
      secs = Math.min(59.5, secs + Math.max(0, Math.min(dt, 1)));
      const every = Catalog.BONUS_COIN_EVERY;
      return ((b % every) * 60 + secs) / (every * 60);
    };
  }
  // Today's bonus (今日獎勵) as a ring round the coin, like a ring on the Apple Watch: closing as the
  // computer and your AI fill the day's points (progress.bonus of Catalog.BONUS_POINTS). The Mac's CoinRing.
  function coinRing(points, size = 13) {
    const f = Math.max(0, Math.min(1, (points || 0) / Catalog.BONUS_POINTS));
    const r = 5.5;
    const len = 2 * Math.PI * r;
    return `<svg class="coin-ring" viewBox="0 0 13 13" width="${size}" height="${size}" aria-hidden="true">`
      + `<circle cx="6.5" cy="6.5" r="${r}" fill="none" style="stroke:var(--fill-hi)" stroke-width="1.6"/>`
      + (f > 0 ? `<circle cx="6.5" cy="6.5" r="${r}" fill="none" style="stroke:var(--yellow)" stroke-width="1.6" stroke-linecap="round" stroke-dasharray="${(len * f).toFixed(2)} ${len.toFixed(2)}" transform="rotate(-90 6.5 6.5)"/>` : '')
      + '<circle cx="6.5" cy="6.5" r="3.2" style="fill:var(--yellow)"/></svg>';
  }
  // What the ring is, on the pointer.
  const coinRingTip = (points, L) => ((points || 0) >= Catalog.BONUS_POINTS
    ? L('今日獎勵拿滿了，明天再來', "Today's bonus is full. More tomorrow")
    : L(`今日獎勵 ${points || 0}/${Catalog.BONUS_POINTS}：用電腦、AI 做事都會補，補滿多 ${Catalog.BONUS_DONE} 金幣`,
      `Today's bonus ${points || 0}/${Catalog.BONUS_POINTS}: using the computer and your AI's work fill it; full pays ${Catalog.BONUS_DONE} more coins`));
  // A gain over a mate (progress.js 'coins': { amount, xp, source }): "+3", the coin and what it was for;
  // an AI's job past the day's coins, its XP. The same yellow dot as the purse (not the 🪙 emoji).
  function gainHtml(f, L, esc) {
    const why = window.Catalog?.EARN?.[f.source];
    const what = why ? `<small>${esc(L(why[0], why[1]))}</small>` : '';
    return f.amount > 0 ? `<b>+${f.amount}</b><i class="gain-coin"></i>${what}`
      : `<b class="xp">+${Math.round(f.xp)} ${esc(L('經驗', 'XP'))}</b>${what}`;
  }

  // ---- Bubbles (room.js and the island) ----
  // A bubble the way Monster Meal Time's dialogue comes up (the Mac's BubbleLine): it pops out, its
  // letters one after another, each from small to a little too big and back. A new line keeps the
  // letters it shares with the old one and pops only the rest, the frame stretching to the new width
  // (and colour); closing, the letters shrink away from the last one back, the frame narrows and the
  // whole thing fades. `v.bubble` is the element, `v.line` its state. Times in ms.
  const bclamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));
  const BUBBLE = { charTime: 250, stagger: 25, popTime: 200, lead: 60, sizeTime: 300, outTime: 300, charOut: 120 };
  const { graphemes } = window.Glyphs;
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
      const g = window.Glyphs?.of(l.chars[i]);
      const pic = g && window.Glyphs.svg(g);
      if (pic) { s.className = 'g'; s.innerHTML = pic; } else s.textContent = l.chars[i];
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
  // A parcel waiting to be opened beckons: every 2.4 s a little hop and a gold glow, 0 up to 1 and back
  // over 0.6 s; `age`: ms since it landed (room.js drawParcel, isle.js placeCritters; Critters.beckon on the Mac).
  function beckon(age) {
    if (!(age >= 0)) return 0;
    const t = age % 2400;
    return t < 600 ? Math.sin((Math.PI * t) / 600) : 0;
  }
  // Afterimages behind a mate going fast: one every `every` ms, `keep` of them at most, each gone in `ms`.
  const TRAIL = { ms: 260, every: 30, keep: 12 };

  window.Common = { setLang, L, colorOf, drawMiniAt, drawMiniTilted, drawMiniTinted, swing, topple, beckon, TRAIL, setBubble, poseFor, bubbleFor, loadSheets, drawActorAt, onDprChange, earnClock, gainHtml, input, pressed, typing, WORK_POSES, THEMES, isHex, hsbOf, themeOf, applyTheme, coinRing, coinRingTip };
})();
