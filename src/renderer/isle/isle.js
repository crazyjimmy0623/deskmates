/* global desk, Sprites, Common */
// The island: mates walk beside a black capsule at the top of the screen; touching it grows the
// capsule into a card of pages. A copy of the macOS one (mac/Sources/KnightNotch): CardLayout and
// the card's tabs and elements in Island.swift, widths in Layout.swift, the pomodoro in
// Pomodoro.swift, the lobes in Helpers.swift. When one changes, change the other.
(function () {
  const $ = (id) => document.getElementById(id);

  // ---- Icons: the SF Symbols the Mac uses, drawn on a 24 grid ------------------------

  // gearshape.fill: eight rounded teeth around a hole.
  const GEAR = (() => {
    const pts = [];
    for (let i = 0; i < 8; i++) {
      const a = (i / 8) * Math.PI * 2;
      for (const [da, r] of [[-0.2, 7.4], [-0.13, 10.2], [0.13, 10.2], [0.2, 7.4]]) pts.push([12 + r * Math.cos(a + da), 12 + r * Math.sin(a + da)]);
    }
    return `M${pts.map((p) => p.map((v) => v.toFixed(2)).join(' ')).join('L')}Z M12 8.6a3.4 3.4 0 1 0 0 6.8a3.4 3.4 0 1 0 0-6.8Z`;
  })();
  const S = 'fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round"';
  const batteryIcon = (level, bolt = false) => `<rect x="1.8" y="6.8" width="17.6" height="10.4" rx="3.2" ${S} stroke-width="1.6"/>`
    + `<rect x="21" y="10" width="1.8" height="4" rx="0.9"/>`
    + (level > 0 ? `<rect x="4" y="9" width="${(13.2 * level) / 100}" height="6" rx="1.5"/>` : '')
    + (bolt ? '<path d="M11.6 7.6 7.8 12.6h3l-1 3.8 4-5h-3z" fill="#000" stroke="#000" stroke-width="1.2" stroke-linejoin="round"/>' : '');
  const SYM = {
    clock: '<path fill-rule="evenodd" d="M12 2a10 10 0 1 1 0 20a10 10 0 1 1 0-20zM11 5.5h2v7.5h-2zM13 11h4.6v2H13z"/>',
    sparkle: '<path d="M12 1.5C12.7 7.6 16.4 11.3 22.5 12C16.4 12.7 12.7 16.4 12 22.5C11.3 16.4 7.6 12.7 1.5 12C7.6 11.3 11.3 7.6 12 1.5Z"/>',
    timer: `<circle cx="12" cy="13" r="8.2" ${S} stroke-width="2"/><path d="M12 13l3.2-3.2M12 2.6v2.6" ${S} stroke-width="2"/>`,
    cup: '<path d="M4 7.5h12.5v5.2a5.2 5.2 0 0 1-5.2 5.2h-2.1A5.2 5.2 0 0 1 4 12.7z"/><path d="M16.5 9h1.2a2.6 2.6 0 0 1 0 5.2h-1.4" fill="none" stroke="currentColor" stroke-width="1.8"/><rect x="2.5" y="19.4" width="16" height="2" rx="1"/>',
    house: '<path d="M12 2.8 1.9 11.4l1.3 1.5 1.3-1.1v8.7c0 .6.5 1 1 1h4.3v-5.8h4.4v5.8h4.3c.5 0 1-.4 1-1v-8.7l1.3 1.1 1.3-1.5-3.1-2.6V4.2h-2.6v2.4z"/>',
    people: '<circle cx="8.6" cy="7.6" r="3.4"/><path d="M2 19c0-3.7 3-6.2 6.6-6.2s6.6 2.5 6.6 6.2c0 .6-.4 1-1 1H3c-.6 0-1-.4-1-1z"/><circle cx="17" cy="8.4" r="2.8"/><path d="M16.3 13.3c3.4-.3 5.7 1.9 5.7 5.1 0 .5-.4.9-.9.9h-4.4c.1-2.5-.2-4.5-1.6-5.9z"/>',
    gear: `<path fill-rule="evenodd" d="${GEAR}"/>`,
    hand: '<path d="M7.6 11.4V4.6a1.4 1.4 0 0 1 2.8 0v5.6h.5V3.3a1.4 1.4 0 0 1 2.8 0v6.9h.5V4.4a1.4 1.4 0 0 1 2.8 0v6.8h.5V7.3a1.4 1.4 0 0 1 2.8 0v6.5c0 4.7-3.1 8-7.4 8-2.7 0-4.6-1.4-6-3.7l-3.1-5c-.8-1.2.9-2.6 2-1.5l1.8 1.9z"/>',
    check: `<path d="M5 12.6l4.6 4.6L19.2 7" ${S} stroke-width="3.2"/>`,
    plus: `<path d="M12 5v14M5 12h14" ${S} stroke-width="2.6"/>`,
    terminal: `<rect x="2.5" y="4" width="19" height="16" rx="3.5" ${S} stroke-width="1.9"/><path d="M7 9.5l3 2.5-3 2.5M12.5 15h4.5" ${S} stroke-width="1.9"/>`,
    laptop: `<rect x="4.2" y="5" width="15.6" height="10.6" rx="1.6" ${S} stroke-width="1.8"/><path d="M1.8 18.6h20.4" ${S} stroke-width="2"/>`,
    bolt: '<path d="M13.6 1.8 4.6 13.4h6.2L9.6 22.2l9.4-12.4h-6.3z"/>',
    stop: '<rect x="5" y="5" width="14" height="14" rx="2.4"/>',
    bang: `<path d="M12 4.5v10M12 19.4v.1" ${S} stroke-width="3.4"/>`,
    battery0: batteryIcon(0), battery25: batteryIcon(25), battery50: batteryIcon(50), battery75: batteryIcon(75), battery100: batteryIcon(100), batteryBolt: batteryIcon(100, true),
    music: '<path d="M9 17.6V5.4c0-.6.4-1.1 1-1.2l8.6-1.8c.7-.1 1.4.4 1.4 1.2v11.8"/><ellipse cx="6.4" cy="17.8" rx="3" ry="2.4"/><ellipse cx="17.4" cy="15.6" rx="3" ry="2.4"/><path d="M9 8.2l11-2.3V3.6L9 5.9z"/>',
    tray: '<path d="M3 13.2 5.4 5.6C5.7 4.6 6.6 4 7.6 4h8.8c1 0 1.9.6 2.2 1.6l2.4 7.6V18c0 1.1-.9 2-2 2H5c-1.1 0-2-.9-2-2zm2.2-.2h4.1a2.7 2.7 0 0 0 5.4 0h4.1L16.7 6.4H7.3z"/><rect x="8" y="7.5" width="8" height="1.6" rx=".8"/><rect x="7.4" y="10" width="9.2" height="1.6" rx=".8"/>',
    photo: `<rect x="6" y="2.8" width="15.4" height="12.4" rx="2.2" ${S} stroke-width="1.7"/><path d="M3.8 7.2v10.6c0 1.2 1 2.2 2.2 2.2h12.4" ${S} stroke-width="1.7"/><path d="M8.4 13.2l3.4-3.8 2.4 2.4 1.7-1.6 3.1 3"/><circle cx="16.6" cy="6.6" r="1.4"/>`,
    branch: `<circle cx="6.5" cy="5" r="2.3" ${S} stroke-width="1.9"/><circle cx="6.5" cy="19" r="2.3" ${S} stroke-width="1.9"/><circle cx="17.5" cy="7.5" r="2.3" ${S} stroke-width="1.9"/><path d="M6.5 7.3v9.4M17.5 9.8c0 4.2-11 2.6-11 6.6" ${S} stroke-width="1.9"/>`,
  };
  const ic = (n, style = '') => `<svg class="ic" viewBox="0 0 24 24" fill="currentColor"${style ? ` style="${style}"` : ''}>${SYM[n]}</svg>`;
  // battery.0/25/50/75/100percent, or with the bolt when plugged in (Status.swift Battery.symbol).
  const batterySym = (pct, charging) => (charging ? 'batteryBolt' : pct < 13 ? 'battery0' : pct < 38 ? 'battery25' : pct < 63 ? 'battery50' : pct < 88 ? 'battery75' : 'battery100');
  const esc = (s) => String(s ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const mss = (sec) => `${Math.floor(sec / 60)}:${String(sec % 60).padStart(2, '0')}`;

  // ---- Geometry (Island.swift CardLayout) -------------------------------------------

  // The drawn island (no notch here): 186 x 32, 6 down. The bar adds a 76-wide lobe each side.
  const ISLAND = { w: 186, h: 32, top: 6 };
  const LOBE = 76;
  const BAR = { half: ISLAND.w / 2 + LOBE, top: 3.5, h: 36 };
  const FEET = ISLAND.top + ISLAND.h;
  const CARD = { half: 530, pad: 20, barPad: 30, gap: 12, margin: 5, tabsW: 520 };
  // The row under the tabs: 176 high, 330 on the mates page, 230 for settings.
  const BODY = { mates: 330, settings: 230 };
  const WALK = 22; // px a second
  const FRAME = { mates: 'guild', settings: 'settings' };
  // What each page holds: Extras.swift's default layout. An element whose file isn't there is left out,
  // and a page left empty has no tab.
  const LAYOUT = [
    { id: 'home', items: ['music', 'clock', 'battery', 'ai'] },
    { id: 'tray', items: ['tray'] },
    { id: 'wallpaper', items: ['wallpaper'] },
    { id: 'pomo', items: ['pomodoro'] },
    { id: 'git', items: ['git'] },
  ];
  // Element.info: each one's icon and name.
  const INFO = {
    music: ['music', '音樂'], clock: ['clock', '時鐘'], battery: ['battery75', '電量'], ai: ['sparkle', 'AI'], tray: ['tray', '托盤'],
    wallpaper: ['photo', '桌布'], pomodoro: ['timer', '番茄鐘'], git: ['branch', 'Git'], mates: ['people', '夥伴'],
  };
  const ext = (e) => window.IsleElements?.[e];
  const PAGES = [];
  const pagesNow = () => LAYOUT.map((p) => ({ ...p, els: p.items.filter((e) => MAKE[e] || ext(e)?.make) })).filter((p) => p.els.length);
  // Element.min, Element.grow, Element.spare.
  const MIN = { music: 300, battery: 180, pomodoro: 190, git: 300, mates: 520, clock: 240, tray: 240, ai: 250, wallpaper: 250 };
  const GROW = ['mates', 'git', 'ai', 'tray'];
  const SPARE = ['wallpaper', 'clock', 'pomodoro', 'battery', 'music'];

  const shell = $('shell');
  const tabsEl = $('tabs');
  const bodyEl = $('body');
  const walkersEl = $('walkers');

  let settings = null;
  let progress = null;
  let actors = [];
  let battery = null; // navigator.getBattery(), when this computer has one
  let hasBattery = null; // what the main process found (Windows); null = not asked
  let roomOpen = false;
  let open = false;
  let sticky = false; // opened from a menu: stays until the mouse has been in and out
  let entered = false;
  let closedAt = 0;
  let page = 'home';
  let message = null; // { text, until }
  let parts = [];
  let ignored = true;
  let liftUntil = 0;
  let rev = 0; // bumped when the looks themselves change (home-made characters, custom sheets)
  const views = new Map();

  const user = () => actors.find((a) => a.kind === 'user');
  const mid = () => window.innerWidth / 2;
  // Half the card: wide enough for the tabs left of the island, never past the window.
  const half = () => Math.min(Math.max(CARD.half, ISLAND.w / 2 + 12 + CARD.tabsW + CARD.barPad), window.innerWidth / 2 - 2);
  const cardTop = () => Math.max(1, ISLAND.top - CARD.margin);
  const bodyH = (id = page) => BODY[id] || 176;
  const cardH = (id = page) => FEET + CARD.gap + bodyH(id) + CARD.pad - cardTop();
  const bodyW = () => half() * 2 - CARD.pad * 2;
  const tabsW = () => half() - CARD.barPad - ISLAND.w / 2 - 12;
  const pomoColor = (f) => (f?.phase === 'break' ? 'var(--green)' : 'var(--accent-deep)');
  const pomoLeft = (f, now) => Math.max(0, Math.ceil((f.endsAt - now) / 1000));
  const LOCALE = 'zh-TW';
  const timeFmt = new Intl.DateTimeFormat(LOCALE, { hour: 'numeric', minute: '2-digit' });
  const dateFmt = new Intl.DateTimeFormat(LOCALE, { month: 'long', day: 'numeric', weekday: 'short' });
  // The bar's clock: the hour without 上午/下午.
  const barTime = (d) => timeFmt.formatToParts(d).filter((p) => p.type !== 'dayPeriod').map((p) => p.value).join('').trim();
  // The battery to show, or null for none (a desktop PC).
  const power = () => (hasBattery === false || !battery ? null : { pct: Math.round(battery.level * 100), charging: battery.charging });

  // ---- Pictures of the mates ---------------------------------------------------

  const tmp = document.createElement('canvas');
  const sil = document.createElement('canvas');
  const whole = () => Math.max(1, Math.round(window.devicePixelRatio || 1));
  // Device pixels per sprite pixel: whole, so the picture stays crisp, and rounded down, so a mate
  // is never taller than the space under the top of the screen (125 % -> 2, 150 % -> 3, 200 % -> 4).
  const unit = (k) => Math.max(1, Math.floor(2 * k * (window.devicePixelRatio || 1) + 1e-6));
  // The room-size figure, k times, with a one-pixel dark rim like the macOS island draws.
  function drawMate(canvas, actor, pose, frame, facing, k, now) {
    const dpr = window.devicePixelRatio || 1;
    const u = unit(k);
    const o = whole();
    const w = Sprites.MINI.W * u;
    const h = Sprites.MINI.H * u;
    if (canvas.width !== w + 2 * o || canvas.height !== h + 2 * o) {
      canvas.width = w + 2 * o;
      canvas.height = h + 2 * o;
    }
    // Every time: the display scaling can change while the canvas keeps its size.
    canvas.style.width = `${canvas.width / dpr}px`;
    canvas.style.height = `${canvas.height / dpr}px`;
    tmp.width = w;
    tmp.height = h;
    const t = tmp.getContext('2d');
    t.imageSmoothingEnabled = false;
    Common.drawMiniAt(t, u, 0, 0, actor, pose, frame, facing, now);
    sil.width = w;
    sil.height = h;
    const s = sil.getContext('2d');
    s.drawImage(tmp, 0, 0);
    s.globalCompositeOperation = 'source-in';
    s.fillStyle = '#1C1C1C';
    s.fillRect(0, 0, w, h);
    const g = canvas.getContext('2d');
    g.clearRect(0, 0, canvas.width, canvas.height);
    for (const [dx, dy] of [[o, 0], [-o, 0], [0, o], [0, -o]]) g.drawImage(sil, o + dx, o + dy);
    g.drawImage(tmp, o, o);
  }
  const mateSize = (k = 1) => {
    const dpr = window.devicePixelRatio || 1;
    const u = unit(k);
    return { w: (Sprites.MINI.W * u + 2 * whole()) / dpr, h: (Sprites.MINI.H * u + 2 * whole()) / dpr, rim: whole() / dpr };
  };

  // ---- Walkers ----------------------------------------------------------------

  function createView(actor, slot) {
    const el = document.createElement('div');
    el.className = 'walker';
    const pic = document.createElement('canvas');
    pic.className = 'pic';
    const bub = document.createElement('div');
    bub.className = 'bub hidden';
    const badge = document.createElement('div');
    badge.className = 'badge hidden';
    el.append(pic, bub, badge);
    walkersEl.append(el);
    // You and the residents keep to the left; AI partners take the right first, then alternate.
    const side = actor.kind === 'ai' ? (slot % 2 ? -1 : 1) : -1;
    const { w } = mateSize();
    const inner = BAR.half + w / 2 + 2;
    const v = { id: actor.id, actor, el, pic, bub, badge, side, slot, x: side * (inner + Math.min(190, Math.max(0, mid() - w / 2 - inner) + w)), target: null, pauseUntil: 0, facing: -side, key: '', badgeKey: '', say: '' };
    views.set(v.id, v);
    return v;
  }

  function syncActors() {
    const seen = new Set();
    let ai = 0;
    for (const a of actors) if (a.kind !== 'ai' || ++ai <= 6) seen.add(a.id);
    // Those who left go first, so a newcomer takes the place they stood in.
    for (const v of [...views.values()]) {
      if (seen.has(v.id)) continue;
      v.el.remove();
      views.delete(v.id);
    }
    for (const a of actors) {
      if (!seen.has(a.id)) continue;
      let v = views.get(a.id);
      if (!v) {
        const used = new Set([...views.values()].filter((o) => o.actor.kind === 'ai').map((o) => o.slot));
        let slot = 0;
        while (a.kind === 'ai' && used.has(slot)) slot++;
        v = createView(a, slot);
      }
      v.actor = a;
    }
  }

  function stepWalker(v, dt, now) {
    const a = v.actor;
    const size = mateSize();
    const inner = BAR.half + size.w / 2 + 2;
    // No further than the window goes (a narrow screen).
    const reach = Math.max(0, Math.min(a.kind === 'ai' ? 140 : 150, mid() - size.w / 2 - inner));
    let speed = WALK;
    if (a.state === 'leaving') {
      v.target = v.side * (inner + reach + 90);
      speed *= 1.5;
    } else if (a.state === 'wait') {
      v.target = v.side * (inner + 8 + Math.floor(v.slot / 2) * (size.w + 4));
      speed *= 1.6;
    } else if (a.state === 'done' || a.state === 'sleep') {
      v.target = null;
    } else if (v.target === null && now > v.pauseUntil) {
      // Somewhere nobody else on this side stands or is heading, so they don't walk into each other.
      const taken = [...views.values()].filter((o) => o !== v && o.side === v.side).map((o) => o.target ?? o.x);
      for (let tries = 0; tries < 8; tries++) {
        v.target = v.side * (inner + Math.min(4, reach) + Math.random() * Math.max(0, reach - 4));
        if (taken.every((t) => Math.abs(t - v.target) > size.w + 4)) break;
      }
    }
    let moving = false;
    if (v.target !== null) {
      const d = v.target - v.x;
      const step = speed * dt;
      if (Math.abs(d) <= step) {
        v.x = v.target;
        if (a.state !== 'wait' && a.state !== 'leaving') {
          v.target = null;
          v.pauseUntil = now + 1500 + Math.random() * 3500;
        }
      } else {
        v.x += Math.sign(d) * step;
        v.facing = Math.sign(d);
        moving = true;
      }
    }
    if (!moving && (a.state === 'wait' || a.state === 'done')) v.facing = -v.side;

    const { pose, frame } = Common.poseFor(a, { moving, dragging: false, now, atStation: false });
    const key = [a.skin, a.accessory, a.hue, pose, frame, v.facing, window.devicePixelRatio, rev].join('|');
    if (key !== v.key) {
      v.key = key;
      drawMate(v.pic, a, pose, frame, v.facing, 1, now);
    }
    const top = FEET - size.h + size.rim;
    v.el.style.transform = `translate(${Math.round(mid() + v.x - size.w / 2)}px, ${top}px)`;
    v.el.classList.toggle('hop', a.state === 'wait' && !moving);
    v.el.classList.toggle('gone', a.state === 'leaving' && Math.abs(v.x) > inner + reach + 40);

    const badge = a.state === 'wait' ? 'bang' : a.state === 'done' ? 'check' : '';
    if (badge !== v.badgeKey) {
      v.badgeKey = badge;
      v.badge.classList.toggle('hidden', !badge);
      v.badge.innerHTML = badge ? ic(badge, `color:var(--${badge === 'bang' ? 'yellow' : 'green'})`) : '';
    }
    // Above the head is above the top of the screen here, so the mark sits at the top edge, on the
    // shoulder away from the island.
    v.badge.style.top = `${Math.max(-6, 1 - top)}px`;
    v.badge.style.left = `${v.side > 0 ? size.w - 6 : -8}px`;
    v.say = Common.bubbleFor(a, now)?.text || '';
    if (!v.say && a.kind === 'user' && message && message.until > now) v.say = message.text;
    // On the side away from the island.
    const gap = size.w + (badge ? 12 : 4);
    v.bub.style.left = v.side > 0 ? `${gap}px` : '';
    v.bub.style.right = v.side > 0 ? '' : `${gap}px`;
  }

  // One bubble a side, or they pile up on each other: whoever waits for you first, then what you
  // say yourself, then whoever stands furthest out.
  function arrangeBubbles() {
    for (const side of [-1, 1]) {
      const rank = (v) => (v.actor.state === 'wait' ? 2000 : v.actor.kind === 'user' ? 1000 : 0) + Math.abs(v.x);
      const talkers = [...views.values()].filter((v) => v.side === side && v.say).sort((a, b) => rank(b) - rank(a));
      for (const v of views.values()) {
        if (v.side !== side) continue;
        const text = v === talkers[0] ? v.say : '';
        if (text !== v.bub.textContent) v.bub.textContent = text;
        v.bub.classList.toggle('hidden', !text);
      }
    }
  }

  // ---- Elements (Island.swift CardBody.element) -----------------------------------

  const plate = (cls, w) => {
    const el = document.createElement('div');
    el.className = `plate ${cls}`;
    el.style.width = `${Math.floor(w)}px`;
    return el;
  };
  const ring = (frac, color, size, sw) => {
    const r = (size - sw) / 2;
    const c = 2 * Math.PI * r;
    const f = Math.max(0, Math.min(1, frac));
    return `<svg viewBox="0 0 ${size} ${size}"><circle cx="${size / 2}" cy="${size / 2}" r="${r}" fill="none" stroke="rgba(0,0,0,.3)" stroke-width="${sw}"/>`
      + `<circle class="arc" cx="${size / 2}" cy="${size / 2}" r="${r}" fill="none" stroke="${color}" stroke-width="${sw}" stroke-linecap="round" stroke-dasharray="${c * f} ${c}"${f <= 0 ? ' opacity="0"' : ''}/></svg>`;
  };
  // PomodoroButton: start (light) or stop (dark).
  const pomoButton = (f) => (f
    ? `<div class="btn" data-go="1">${ic('stop')}停止</div>`
    : `<div class="btn light" data-go="1">${ic('timer')}開始 ${settings.pomodoro?.focus || 25} 分</div>`);
  // Text that can't be wider than its box shrinks, down to `least` of its size (minimumScaleFactor).
  const fitText = (el, least) => {
    el.style.transform = '';
    const box = el.parentElement.clientWidth;
    const k = el.scrollWidth > box && box > 0 ? Math.max(least, box / el.scrollWidth) : 1;
    if (k < 1) el.style.transform = `scale(${k})`;
  };

  const MAKE = {
    clock(w) {
      const compact = w < 330;
      const el = plate(`clock${compact ? ' compact' : ''}`, w);
      const pic = document.createElement('canvas');
      const box = document.createElement('div');
      box.className = 'box';
      el.append(pic, box);
      box.addEventListener('click', (e) => { if (e.target.closest('[data-go]')) desk.invoke('focus:toggle'); });
      let key = '';
      let text = '';
      return {
        el,
        update(now) {
          const me = user();
          if (me) {
            // Fits the height and leaves the time its room, in whole steps so it stays crisp.
            const k = Math.max(1, Math.min(4, Math.floor(((176 - 32) * 0.95) / (Sprites.MINI.H * 2)), Math.floor((compact ? 64 : 130) / (Sprites.MINI.W * 2))));
            const { pose, frame } = Common.poseFor(me, { moving: false, dragging: false, now, atStation: false });
            const kk = [me.skin, me.accessory, me.hue, pose, frame, k, window.devicePixelRatio, rev].join('|');
            if (kk !== key) {
              key = kk;
              drawMate(pic, me, pose, frame, 1, k, now);
            }
          }
          const d = new Date(now);
          const f = me?.focus;
          let html;
          if (message && message.until > now) html = `<div class="msg">${esc(message.text)}</div>`;
          else if (f) {
            // The pomodoro runs: the whole card turns into its countdown.
            const c = pomoColor(f);
            html = `<div class="countdown"><small style="color:${c}">${f.phase === 'break' ? '休息中' : '專注中'}</small>`
              + `<div class="digits num" style="color:${c}">${mss(pomoLeft(f, now))}</div>${pomoButton(f)}</div>`;
          } else html = `<div class="time num">${timeFmt.format(d)}</div><div class="date">${dateFmt.format(d)}</div>`;
          if (html !== text) {
            text = html;
            box.innerHTML = html;
            const t = box.querySelector('.time, .digits');
            if (t) fitText(t, t.classList.contains('time') ? 0.45 : 0.6);
          }
        },
      };
    },
    battery(w) {
      const el = plate('battery', w);
      let key = '';
      return {
        el,
        update() {
          const b = power();
          const k = b ? `${b.pct}|${b.charging}` : 'none';
          if (k === key) return;
          key = k;
          if (!b) {
            el.innerHTML = `<div class="none">${ic('battery100')}</div>`;
            return;
          }
          const tint = b.charging ? 'var(--green)' : b.pct <= 20 ? 'var(--red)' : 'rgba(145,219,105,.9)';
          el.innerHTML = `<div class="grid one"><div class="dev"><div class="ring">${ring(b.pct / 100, tint, 46, 5)}${ic('laptop')}</div>`
            + `<small class="num">${b.charging ? ic('bolt') : ''}${b.pct}%</small></div></div>`;
        },
      };
    },
    ai(w) {
      const compact = w < 400;
      const el = plate('ai', w);
      el.innerHTML = `<div class="head">${ic('sparkle')}AI<span class="sp"></span><div class="btn term" data-term="1">${ic('plus')}${ic('terminal')}終端</div></div><div class="list"></div>`;
      const list = el.querySelector('.list');
      el.querySelector('[data-term]').addEventListener('click', () => desk.invoke('isle:terminal'));
      const KIND = { think: 'working', work: 'working', wait: 'waiting' };
      const RANK = { waiting: 0, working: 1, done: 2 };
      const LABEL = { waiting: ['等你回覆', 'yellow'], working: ['做事中', 'orange'], done: ['做完了', 'green'] };
      const ICON = {
        working: '<span class="dots"><i></i><i></i><i></i></span>',
        waiting: ic('hand', 'color:var(--yellow)'),
        done: ic('check', 'color:var(--green)'),
      };
      let key = '';
      return {
        el,
        update(now) {
          const ago = (a) => {
            const m = Math.floor((now - (a.since || a.startedAt || now)) / 60000);
            return m < 1 ? '剛剛' : m < 60 ? `${m} 分` : `${Math.floor(m / 60)} 小時`;
          };
          // Waiting for you first, then working, then done; newer first within each.
          const rows = actors.filter((a) => a.kind === 'ai' && a.state !== 'leaving')
            .map((a) => ({ a, kind: KIND[a.state] || 'done' }))
            .sort((x, y) => RANK[x.kind] - RANK[y.kind] || (y.a.since || 0) - (x.a.since || 0));
          const k = rows.map(({ a, kind }) => [a.id, a.name, kind, a.label, ago(a)].join('~')).join('|') || 'none';
          if (k === key) return;
          key = k;
          if (!rows.length) {
            list.className = 'empty';
            list.textContent = '現在沒有在做事';
            return;
          }
          list.className = 'rows';
          list.innerHTML = rows.map(({ a, kind }) => {
            const [label, color] = LABEL[kind];
            const agent = a.agent ? `<span class="agent">${esc(a.agent)}</span>` : '';
            const note = kind === 'waiting' && a.label ? `<div class="note">${esc(a.label)}</div>` : '';
            return `<div class="row"><div class="line"><em>${ICON[kind]}</em>${agent}<b>${esc(a.name || 'AI')}</b><span class="sp"></span>`
              + `${compact ? '' : `<u style="color:var(--${color})">${label}</u>`}<i>${ago(a)}</i></div>${note}</div>`;
          }).join('');
        },
      };
    },
    pomodoro(w) {
      const small = w < 440;
      const el = plate(`pomo${small ? ' small' : ''}`, w);
      const size = small ? 102 : 150;
      const sw = small ? 8 : 10;
      const opt = (k, title, list) => `<div class="opt" data-row="${k}"><span>${title}</span>${list.map((n) => `<div class="cap" data-k="${k}" data-n="${n}">${n} 分</div>`).join('')}</div>`;
      el.innerHTML = `<div class="pring"><div><small></small><span class="num"></span></div></div>`
        + (small ? '<div class="go"></div>'
          : `<div class="opts">${opt('focus', '專注', [15, 25, 45, 60])}${opt('break', '休息', [5, 10, 15])}<div class="go-row"><div class="go"></div><div class="today"></div></div></div>`);
      const pring = el.querySelector('.pring');
      const label = el.querySelector('small');
      const digits = el.querySelector('.pring span');
      const go = el.querySelector('.go');
      const today = el.querySelector('.today');
      el.addEventListener('click', (e) => {
        if (e.target.closest('[data-go]')) return desk.invoke('focus:toggle');
        const cap = e.target.closest('.cap[data-k]');
        if (cap) desk.invoke('settings:set', { pomodoro: { ...settings.pomodoro, [cap.dataset.k]: Number(cap.dataset.n) } });
      });
      let key = '';
      return {
        el,
        update(now) {
          const f = user()?.focus;
          const pomo = settings.pomodoro || { focus: 25, break: 5 };
          const left = f ? pomoLeft(f, now) : pomo.focus * 60;
          const rounds = progress?.days?.[progress.today]?.rounds || 0;
          const k = [f?.phase, left, pomo.focus, pomo.break, rounds].join('|');
          if (k === key) return;
          const was = key;
          key = k;
          const c = pomoColor(f);
          // The ring fills as the time goes (0 when idle).
          const svg = pring.querySelector('svg');
          const html = ring(f ? 1 - (left * 1000) / f.total : 0, c, size, sw);
          if (svg) svg.outerHTML = html;
          else pring.insertAdjacentHTML('afterbegin', html);
          if (!was) pring.querySelector('.arc').style.transition = 'none';
          label.textContent = f ? (f.phase === 'break' ? '休息中' : '專注中') : small ? '番茄鐘' : '準備好了';
          label.style.color = f ? c : 'var(--dim)';
          digits.textContent = mss(left);
          digits.style.color = f ? c : '#fff';
          go.innerHTML = pomoButton(f);
          el.querySelectorAll('.opt').forEach((r) => r.classList.toggle('off', !!f));
          el.querySelectorAll('.cap[data-k]').forEach((cap) => {
            const on = pomo[cap.dataset.k] === Number(cap.dataset.n);
            cap.classList.toggle('sel', on);
            cap.style.background = on ? (cap.dataset.k === 'focus' ? 'var(--accent-deep)' : 'var(--green)') : '';
          });
          if (today) today.innerHTML = '<i></i>'.repeat(Math.min(rounds, 8)) + `<span>${rounds ? `今天 ${rounds} 輪` : '今天還沒做完一輪'}</span>`;
        },
      };
    },
  };

  // Element.widths: everyone at their narrowest; the clock goes wide (330) with 90 to spare; the
  // growers share the rest like water, the narrow ones filling up to the wider ones first.
  function widths(els, total) {
    const w = Object.fromEntries(els.map((e) => [e, MIN[e]]));
    let left = total - els.reduce((s, e) => s + MIN[e], 0) - CARD.gap * (els.length - 1);
    if (left <= 0) return w;
    let growers = els.filter((e) => GROW.includes(e));
    if (!growers.length) growers = [SPARE.find((e) => els.includes(e))].filter(Boolean);
    if (els.includes('clock') && !growers.includes('clock') && left >= 90) {
      w.clock = 330;
      left -= 90;
    }
    growers.sort((a, b) => MIN[a] - MIN[b]);
    const g = growers.map((e) => MIN[e]);
    for (let i = 0; i < g.length; i++) {
      const next = i + 1 < g.length ? g[i + 1] : Infinity;
      const room = (next - g[i]) * (i + 1);
      if (room >= left) {
        for (let j = 0; j <= i; j++) g[j] += left / (i + 1);
        break;
      }
      for (let j = 0; j <= i; j++) g[j] = next;
      left -= room;
    }
    growers.forEach((e, i) => { w[e] = g[i]; });
    return w;
  }

  // What an element in a file of its own gets (window.IsleElements[name].make(width, kit) returns
  // { el, update(now), destroy?() }; optional shown() and title() too).
  const kit = {
    ic, esc, mss, plate, ring, desk,
    addIcons: (map) => Object.assign(SYM, map),
    settings: () => settings,
    progress: () => progress,
    actors: () => actors,
    user,
    page: () => page,
    isOpen: () => open,
    go: (id) => go(id),
    refresh: () => setTimeout(build, 0),
    // The card opens on this element's page and stays while the mouse is on it (dropping files).
    show: (id) => { if (PAGES.some((p) => p.id === id)) go(id); setOpen(true); },
    // Clicks inside an element: not while the layout is being edited (Island.swift live()).
    live: (fn) => fn(),
    body: () => bodyH(),
  };
  let slotKey = '';

  function layout() {
    const s = document.documentElement.style;
    s.setProperty('--card-w', `${half() * 2}px`);
    s.setProperty('--h', `${cardH()}px`);
    s.setProperty('--body', `${bodyH()}px`);
    s.setProperty('--tabs-w', `${tabsW()}px`);
  }

  function build() {
    layout();
    bodyEl.querySelectorAll('.page.made').forEach((p) => p.remove());
    for (const p of parts) p.destroy?.();
    parts = [];
    PAGES.splice(0, PAGES.length, ...pagesNow());
    if (!PAGES.some((p) => p.id === page) && !FRAME[page]) page = PAGES[0]?.id || 'mates';
    const total = bodyW();
    for (const p of [...PAGES].reverse()) {
      // Music takes a place only while something plays, or when it is alone on its page.
      const els = p.els.filter((e) => e !== 'music' || musicSlot(p));
      // Too many for the width: the last ones wait (Element.fitting).
      while (els.length > 1 && els.reduce((sum, e) => sum + MIN[e], 0) + CARD.gap * (els.length - 1) > total) els.pop();
      const w = widths(els, total);
      const pg = document.createElement('div');
      pg.className = 'page made';
      pg.dataset.id = p.id;
      for (const e of els) {
        const part = MAKE[e] ? MAKE[e](w[e]) : ext(e).make(w[e], kit);
        pg.append(part.el);
        parts.push({ page: p.id, ...part });
      }
      bodyEl.prepend(pg);
    }
    for (const id of Object.keys(FRAME)) {
      if (bodyEl.querySelector(`.page[data-id="${id}"]`)) continue;
      const pg = document.createElement('div');
      pg.className = 'page';
      pg.dataset.id = id;
      pg.append(document.createElement('iframe'));
      bodyEl.append(pg);
    }
    go(page);
  }

  // ---- Tabs: one per page; [房間 | 夥伴] share a capsule; the gear last ------------------

  const musicSlot = (p) => !!ext('music')?.shown?.() || p.els.every((e) => e === 'music');
  // A page of one element is called by it (the pomodoro's says whether it runs, the tray how full it
  // is, Git how many repos have changes); a page of several shows their icons, up to four.
  const tabTitle = (p) => {
    if (p.els.length !== 1) return null;
    const e = p.els[0];
    if (e === 'pomodoro') {
      const f = user()?.focus;
      return f ? (f.phase === 'break' ? '番茄 休' : '番茄 專') : '番茄鐘';
    }
    return ext(e)?.title?.() || INFO[e]?.[1] || null;
  };
  const tabIcons = (p) => {
    const icons = p.els.map((e) => INFO[e]?.[0] || 'sparkle');
    return icons.length > 4 ? [...icons.slice(0, 3), `+${icons.length - 3}`] : icons;
  };
  // full: every one-element tab says its name; compact: only the chosen one; tight: none, packed.
  function tabRow(mode) {
    const compact = mode !== 'full';
    const tight = mode === 'tight';
    const t = tight ? ' tight' : '';
    const button = (on, icons, title, attrs, seg = '') => `<div class="tab${seg}${t}${on ? ' sel' : ''}" ${attrs}>${icons.map((i) => (i[0] === '+' ? `<span>${i}</span>` : ic(i))).join('')}`
      + `${title && !tight && (!compact || on) ? `<span class="t">${title}</span>` : ''}</div>`;
    return `<div class="row${t}">${PAGES.map((p) => button(page === p.id, tabIcons(p), tabTitle(p), `data-p="${p.id}"`)).join('')}`
      + `<div class="pair">${button(roomOpen, ['house'], compact ? null : '房間', 'data-room="1"', ' seg-l')}`
      + `${button(page === 'mates', ['people'], '夥伴', 'data-p="mates"', ' seg-r')}</div>`
      + `${button(page === 'settings', ['gear'], null, 'data-p="settings"')}</div>`;
  }
  let tabsKey = '';
  function drawTabs() {
    const k = [page, roomOpen, tabsW(), ...PAGES.map(tabTitle)].join('|');
    if (k === tabsKey) return;
    tabsKey = k;
    for (const mode of ['full', 'compact', 'tight']) {
      tabsEl.innerHTML = tabRow(mode);
      if (tabsEl.firstChild.offsetWidth <= tabsW()) break;
    }
  }

  // `arg`: the guild book's tab to turn to (e.g. 'gacha', 'equip:user').
  function go(id, arg) {
    const moved = id !== page;
    page = id;
    drawTabs();
    bodyEl.querySelectorAll('.page').forEach((p) => p.classList.toggle('on', p.dataset.id === id));
    // The card takes the new page's height at once.
    if (moved && open) {
      shell.classList.add('snap');
      requestAnimationFrame(() => requestAnimationFrame(() => shell.classList.remove('snap')));
    }
    layout();
    const frame = FRAME[id] && bodyEl.querySelector(`.page[data-id="${id}"] iframe`);
    if (!frame) return;
    if (!frame.getAttribute('src')) frame.src = `../${FRAME[id]}/index.html?docked=1${arg ? `&tab=${encodeURIComponent(arg)}` : ''}`;
    else if (arg) frame.contentWindow?.postMessage({ guildTab: arg }, '*');
  }

  tabsEl.addEventListener('click', (e) => {
    if (e.target.closest('[data-room]')) return desk.send('isle:room');
    const t = e.target.closest('[data-p]');
    if (t) go(t.dataset.p);
  });

  // ---- Opening and closing (IslandController.poll) ----------------------------------

  // A soft pop when the island speaks up (the Mac plays the system's Pop).
  let audio = null;
  function pop() {
    try {
      audio ||= new AudioContext();
      const t = audio.currentTime;
      const o = audio.createOscillator();
      const g = audio.createGain();
      o.type = 'sine';
      o.frequency.setValueAtTime(880, t);
      o.frequency.exponentialRampToValueAtTime(320, t + 0.09);
      g.gain.setValueAtTime(0.0001, t);
      g.gain.exponentialRampToValueAtTime(0.25, t + 0.008);
      g.gain.exponentialRampToValueAtTime(0.0001, t + 0.12);
      o.connect(g).connect(audio.destination);
      o.start(t);
      o.stop(t + 0.13);
    } catch { /* no sound then */ }
  }

  function setOpen(on) {
    if (on === open) return;
    // Closed for more than three minutes: back to the first page (rememberTabMinutes).
    if (on && !sticky && closedAt && Date.now() - closedAt > 180000) go('home');
    open = on;
    shell.classList.toggle('open', on);
    walkersEl.classList.toggle('away', on);
    if (on) poll();
    else {
      sticky = false;
      entered = false;
      closedAt = Date.now();
    }
  }
  // Clicks reach the card only while it is open and the pointer is on it; everything else passes
  // through to the windows underneath.
  function setIgnore(on) {
    if (on === ignored) return;
    ignored = on;
    // The embedded pages keep their own mouse events: while clicks pass through, they stand aside so
    // a pointer arriving straight over one is still seen here.
    document.body.classList.toggle('pass', on);
    desk.send('mouse:ignore', on);
  }
  const inCard = (x, y) => Math.abs(x - mid()) <= half() && y >= cardTop() && y <= cardTop() + cardH();
  // The lobes either side of the island (not the island itself) open it, and so do the mates.
  const onLobes = (x, y) => {
    const dx = Math.abs(x - mid());
    return dx > ISLAND.w / 2 && dx <= BAR.half && y >= ISLAND.top && y <= ISLAND.top + Math.min(ISLAND.h, 40);
  };
  const onMate = (x, y) => [...views.values()].some((v) => {
    if (v.el.classList.contains('gone')) return false;
    const r = v.pic.getBoundingClientRect();
    return x >= r.left - 4 && x <= r.right + 4 && y >= r.top - 4 && y <= r.bottom + 4;
  });
  // Over the island itself: it swells a little and stays so for 0.6 s.
  const onIsland = (x, y) => Math.abs(x - mid()) <= ISLAND.w / 2 + 4 && y >= ISLAND.top - 5 && y <= FEET + 4;

  function pointer(x, y) {
    const now = Date.now();
    if (onIsland(x, y)) liftUntil = now + 600;
    shell.classList.toggle('lift', !open && now < liftUntil);
    if (open) {
      const inside = inCard(x, y);
      if (inside) entered = true;
      const held = (message && message.until > now) || (sticky && !entered);
      if (!inside && !held) setOpen(false);
      setIgnore(!(open && inside));
    } else {
      if (onLobes(x, y) || onMate(x, y)) {
        entered = true;
        setOpen(true);
      }
      setIgnore(!(open && inCard(x, y)));
    }
  }
  document.addEventListener('mousemove', (e) => pointer(e.clientX, e.clientY));
  // While open, ask where the pointer is: mouse moves stop coming once it is over another window.
  let polling = false;
  async function poll() {
    if (polling) return;
    polling = true;
    while (open || Date.now() < liftUntil) {
      const p = await desk.invoke('isle:cursor').catch(() => null);
      if (p) pointer(p.x, p.y);
      await new Promise((r) => setTimeout(r, 50));
    }
    shell.classList.remove('lift');
    polling = false;
  }
  document.documentElement.addEventListener('mouseleave', () => poll());
  window.addEventListener('keydown', (e) => {
    if (e.key !== 'Escape') return;
    message = null;
    sticky = false;
    setOpen(false);
    setIgnore(true); // the next mouse move says where the pointer really is
  });
  window.addEventListener('resize', build);

  // ---- The loop -----------------------------------------------------------------

  let last = performance.now();
  let lobeKey = '';
  function frame(t) {
    const dt = Math.min(0.05, (t - last) / 1000);
    last = t;
    const now = Date.now();
    requestAnimationFrame(frame); // first: one bad frame must not stop the island for good
    for (const v of views.values()) stepWalker(v, dt, now);
    arrangeBubbles();
    if (open) for (const p of parts) if (p.page === page) p.update(now);
    // Music starting or stopping changes what the home page holds.
    const slots = PAGES.map((p) => p.els.includes('music') && musicSlot(p)).join();
    if (slots !== slotKey) {
      if (slotKey) build();
      slotKey = slots;
    }
    drawTabs();

    // The lobes: battery left, clock right (the pomodoro's countdown while it runs).
    const f = user()?.focus;
    const b = power();
    const right = f ? `${mss(pomoLeft(f, now))}|${f.phase}` : barTime(new Date(now));
    const key = `${b?.pct}|${b?.charging}|${right}`;
    if (key !== lobeKey) {
      lobeKey = key;
      const tint = b?.charging ? 'color:var(--green)' : b && b.pct <= 20 ? 'color:var(--red)' : 'color:rgba(255,255,255,.85)';
      $('lobe-left').innerHTML = b ? `${ic(batterySym(b.pct, b.charging), tint)}<span class="num">${b.pct}%</span>` : '';
      const color = f ? `color:${pomoColor(f)}` : '';
      $('lobe-right').innerHTML = f ? `<span style="display:flex;gap:3px;align-items:center;${color}">${ic(f.phase === 'break' ? 'cup' : 'timer')}${right.split('|')[0]}</span>` : right;
    }
  }

  // ---- Wiring -------------------------------------------------------------------

  desk.on('actors', (list) => {
    actors = list;
    syncActors();
  });
  desk.on('progress', (p) => { progress = p; });
  const useLooks = (s) => {
    Sprites.useCustoms(s.characters?.customs);
    Sprites.useDrawings(s.characters?.drawings);
    rev += 1;
  };
  desk.on('settings', (s) => {
    settings = s;
    useLooks(s);
  });
  desk.on('assets', (a) => {
    Common.loadSheets(a);
    rev += 1;
  });
  desk.on('fx', (f) => {
    if (f.type === 'toast' && f.text) message = { text: f.text, until: Date.now() + 4000 };
    // The pomodoro is done: the card opens and says so for 4 s (IslandController.say).
    if (f.type === 'announce' && f.text) {
      message = { text: f.text, until: Date.now() + 4000 };
      if (!PAGES[0].els.includes('clock') || page !== 'home') go('home');
      setOpen(true);
      pop();
    }
  });
  desk.on('power', (p) => { hasBattery = p.hasBattery; });
  desk.on('isle', (s) => {
    roomOpen = !!s.roomOpen;
    drawTabs();
  });
  // "Change character…" and friends: the card opens on that page and waits for the mouse.
  desk.on('dock:open', ({ pane, tab }) => {
    sticky = true;
    entered = false;
    go(pane === 'settings' ? 'settings' : 'mates', tab);
    setOpen(true);
  });

  // For DESKMATES_DEBUG_ISLE steps: open the card on a page and keep it open (as a menu would).
  window.isleDebug = {
    show(id) {
      sticky = true;
      entered = false;
      go(id);
      setOpen(true);
      return id;
    },
  };

  desk.invoke('init').then((init) => {
    settings = init.settings;
    progress = init.progress;
    actors = init.actors;
    hasBattery = init.power?.hasBattery ?? null;
    useLooks(settings);
    Common.loadSheets(init.assets);
    build();
    syncActors();
    requestAnimationFrame(frame);
    navigator.getBattery?.().then((bt) => {
      battery = bt;
    }).catch(() => {});
    // Widths depend on the font: measure the tabs again once it has loaded.
    document.fonts?.ready.then(() => { tabsKey = ''; drawTabs(); });
  });
})();
