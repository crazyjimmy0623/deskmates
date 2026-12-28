/* global desk, Sprites, Common, IsleLayout */
// The island: mates walk beside a black capsule at the top of the screen; touching it grows the
// capsule into a card of pages. A copy of the macOS one (mac/Sources/Deskmates/Card): CardLayout and
// the card's tabs and elements in Island.swift, widths in Layout.swift, the pomodoro in
// Pomodoro.swift, the lobes in Helpers.swift. When one changes, change the other.
(function () {
  const $ = (id) => document.getElementById(id);

  // ---- Icons: the SF Symbols the Mac uses (symbols.js, shared with the room window) ----
  const { SYM, ic } = window.Symbols;
  // battery.0/25/50/75/100percent, or with the bolt when plugged in (Status.swift Battery.symbol).
  const batterySym = (pct, charging) => (charging ? 'batteryBolt' : pct < 13 ? 'battery0' : pct < 38 ? 'battery25' : pct < 63 ? 'battery50' : pct < 88 ? 'battery75' : 'battery100');
  const { esc } = window.Glyphs;
  const mss = (sec) => `${Math.floor(sec / 60)}:${String(sec % 60).padStart(2, '0')}`;

  // ---- Geometry (Island.swift CardLayout) -------------------------------------------

  // The drawn island (no notch here): 186 x 32, 6 down. The bar adds a 76-wide lobe each side.
  const ISLAND = { w: 186, h: 32, top: 6 };
  const LOBE = 76;
  const BAR = { half: ISLAND.w / 2 + LOBE, top: 3.5, h: 36 };
  const FEET = ISLAND.top + ISLAND.h;
  // width: every page's, the settings' and while editing, so the tabs stay put and what you see while
  // editing is what you get. The elements grow to fill it.
  const CARD = { width: 1060, pad: 20, barPad: 30, gap: 12, margin: 5 };
  // The row under the tabs: 176 high, 330 on the mates page, 280 for settings (roomBody).
  const BODY = { mates: 330, settings: 280, route: 290 };
  let syncState = { available: false, on: false, status: 'idle' }; // 跨電腦同步 (its row is in the settings card)
  const WALK = 22; // px a second
  // What each page holds: Extras.swift's default layout. An element whose file isn't there is left out,
  // and a page left empty has no tab.
  const LAYOUT = [['music', 'clock', 'battery', 'ai'], ['tray', 'shortcuts', 'shot'], ['wallpaper'], ['pomodoro'], ['git'], ['mates']];
  // Element.info: each one's icon and name.
  const INFO = {
    music: ['music', '音樂', 'Music'], clock: ['clock', '時鐘', 'Clock'], battery: ['battery75', '電量', 'Battery'], ai: ['sparkle', 'AI', 'AI'], tray: ['tray', '托盤', 'Tray'],
    shortcuts: ['grid', '捷徑', 'Shortcuts'], shot: ['viewfinder', '截圖', 'Screenshot'],
    wallpaper: ['photo', '桌布', 'Wallpaper'], pomodoro: ['timer', '番茄鐘', 'Pomodoro'], git: ['branch', 'Git', 'Git'], mates: ['people', '夥伴', 'Mates'],
  };
  const ext = (e) => window.IsleElements?.[e];
  const PAGES = [];
  const available = (e) => (e !== 'mates' || matesOn()) && !!(MAKE[e] || ext(e)?.make);
  // The pages as saved (settings.island.layout, else the default), each with an id that stays put while
  // the app runs (a page keeps its id when its items don't change).
  let pagesModel = [];
  let layoutKey = '';
  let nextPage = 0;
  const newPageId = () => `p${nextPage++}`;
  function loadLayout() {
    const lists = Array.isArray(settings?.island?.layout) && settings.island.layout.length ? settings.island.layout : LAYOUT;
    const key = JSON.stringify(lists);
    if (key === layoutKey) return false;
    layoutKey = key;
    const old = [...pagesModel];
    pagesModel = lists.map((items) => {
      const i = old.findIndex((p) => JSON.stringify(p.items) === JSON.stringify(items));
      return { id: i >= 0 ? old.splice(i, 1)[0].id : newPageId(), items: [...items] };
    });
    return true;
  }
  // With something in the hand (hand, below): as they would be after letting go. A page it was the last of
  // stays, empty, till then: its tab doesn't go from under the hand.
  const pagesNow = () => (hand ? hand.draft : pagesModel).map((p) => ({ id: p.id, items: p.items, els: p.items.filter(available) }))
    .filter((p) => p.els.length || (hand && !p.items.length));
  const homeId = () => pagesNow()[0]?.id;
  // Element.min, Element.grow, Element.spare.
  const MIN = { music: 300, battery: 180, pomodoro: 190, git: 300, mates: 600, clock: 240, tray: 240, shortcuts: 210, shot: 250, ai: 250, wallpaper: 250 };
  const GROW = ['mates', 'git', 'ai', 'tray'];
  // A page with none that grow: the first of these on it takes the room left. Every element that isn't in GROW
  // is in here, so that one alone on its page fills it.
  const SPARE = ['wallpaper', 'clock', 'pomodoro', 'battery', 'music', 'shortcuts', 'shot'];

  const shell = $('shell');
  const orbMotion = createOrbMotion({ shell, rim: shell.querySelector('.orb-rim'), ink: shell.querySelector('.orb-ink'), content: shell.querySelector('.content') });
  // The orb card's glass: a snapshot of the screen behind the card (the main process takes it without
  // our own windows in it), blurred once here and pinned in place while the card moves over it.
  // Top right of the card (CardBody.unityChip): Unity compiling or in Play. Not when the card is too
  // narrow for it beside the island (the bubbles say it then).
  const statusEl = $('status');
  let unityNow = { compiling: false, playing: false };
  // Beside your mate (IslandController showBubble): 編譯中… for as long as it lasts, else what was just said.
  let unitySaid = null; // { text, until }
  const unityLine = (now) => (unityNow.compiling ? L('編譯中…', 'Compiling…') : unitySaid?.until > now ? unitySaid.text : null);
  function drawStatus() {
    const room = half() - ISLAND.w / 2 - 12 - CARD.barPad;
    const want = room < 150 ? '' : unityNow.compiling ? 'compiling' : unityNow.playing ? 'playing' : '';
    const chip = room < 150 || page === 'settings' ? '' : told.chip(); // a newer version (the settings have a row of their own)
    if (statusEl.dataset.k === want + chip) return;
    statusEl.dataset.k = want + chip;
    statusEl.innerHTML = (!want ? ''
      : want === 'compiling' ? `<div class="uchip">${ic('gear', 'color:var(--yellow)')}${esc(L('Unity 編譯中', 'Unity compiling'))}</div>`
        : `<div class="uchip">${ic('play', 'color:var(--green)')}${esc(L('Unity Play 中', 'Unity playing'))}</div>`) + chip;
  }
  statusEl.addEventListener('click', (e) => {
    const act = e.target.closest('[data-up]')?.dataset.up;
    if (act) desk.send('update', act);
  });
  const orbGlass = shell.querySelector('.orb-glass');
  const backdrop = orbGlass.querySelector('.orb-backdrop');
  let glassAt = null; // the snapshot's rectangle on the screen
  let glassWanted = 0;
  function placeBackdrop() {
    if (!glassAt) return;
    // The shell's top left, in the window: centred on mid() (translateX(-50%)), cardOffset + cardTop() down;
    // at the top of the screen (the bar's card) 1 down (.shell.open).
    backdrop.style.left = `${glassAt.x - window.screenX - (mid() - half())}px`;
    backdrop.style.top = `${glassAt.y - window.screenY - (orbCenter == null ? 1 : cardOffset + cardTop())}px`;
  }
  // Taken as the pointer reaches the ball (main starts it on hover, off its own thread: about 0.1 s),
  // so the card is glass from its first frames instead of a grey sheet that clears later. Until the
  // new one comes the last picture stays up (blurred, a moved window hardly shows); only the very
  // first opening starts on the dark sheet. A card opened by a click asks for its picture here.
  let glassTimer = 0;
  let glassGot = 0;
  function wantGlass() {
    if (!glassAt) orbGlass.classList.remove('ready');
    else orbGlass.classList.add('ready');
    glassWanted = Date.now();
    clearTimeout(glassTimer);
    glassTimer = setTimeout(() => {
      if (open && glassy() && !orbLeaveAt && Date.now() - glassGot > 1000) desk.send('orb:glass');
    }, orbMode ? 120 : 0);
  }
  async function showGlass(g) {
    // Opened, closed and opened again while it was being taken: an older picture may be stale.
    if (!glassWanted || !open) return;
    glassGot = Date.now();
    try {
      const bitmap = await createImageBitmap(new Blob([g.image], { type: 'image/jpeg' }));
      const blur = Math.max(4, Math.round(26 * bitmap.width / g.width)); // about 26 px on the screen
      backdrop.width = bitmap.width;
      backdrop.height = bitmap.height;
      const ctx = backdrop.getContext('2d');
      ctx.filter = `blur(${blur}px) saturate(1.7) brightness(0.92)`;
      // The picture reaches 40 px past the window (main), so the blur's soft rim falls outside the card.
      ctx.drawImage(bitmap, 0, 0);
      bitmap.close();
      backdrop.style.width = `${g.width}px`;
      backdrop.style.height = `${g.height}px`;
      glassAt = { x: g.x, y: g.y };
      placeBackdrop();
      if (open) orbGlass.classList.add('ready');
    } catch { /* stays the dark sheet */ }
  }
  const tabsEl = $('tabs');
  const bodyEl = $('body');
  const walkersEl = $('walkers');

  let settings = null;
  let windowsPlatform = false;
  let progress = null;
  let actors = [];
  let battery = null; // navigator.getBattery(), when this computer has one
  let peripherals = [];
  let hasBattery = null; // what the main process found (Windows); null = not asked
  let sysLang = 'zh'; // the system's language, for 跟系統
  let roomOpen = false;
  let open = false;
  let sticky = false; // opened from a menu: stays until the mouse has been in and out
  let pinned = false; // opened by the shortcut: stays until it is pressed again or the window loses focus
  let entered = false;
  let rested = null; // { x, y }: where the mouse last was on the open card
  let closedAt = 0;
  let page = '';
  let message = null; // { text, until }
  let parts = [];
  let ignored = true;
  let liftUntil = 0;
  let rev = 0; // bumped when the looks themselves change (home-made characters, custom sheets)
  const views = new Map();

  const user = () => actors.find((a) => a.kind === 'user');
  // 夥伴 off (settings.island.mates false): just the bar. Nobody walks beside the island, stands by the clock
  // or on the ball, the mates page has no tab and the room stays in. Everything is kept; on again, they come back.
  const matesOn = () => settings?.island?.mates !== false;
  // ClockMate.pick: who stands next to the clock (settings.island.clockMate: a resident's id, or
  // 'none'); you by default, and you again when that resident has moved out.
  const clockMate = () => {
    const want = settings?.island?.clockMate;
    if (want === 'none' || !matesOn()) return null;
    return (want && want !== 'user' && actors.find((a) => a.id === want && a.kind === 'resident')) || user();
  };
  // 'zh' or 'en': the settings' language, or the system's (跟系統).
  const lang = () => {
    const l = settings?.language || 'system';
    return l === 'system' ? sysLang : l;
  };
  let orbCenter = null;
  let orbAnchorY = 0;
  let cardOffset = 0;
  const mid = () => orbCenter == null ? innerWidth / 2 : Math.max(half() + 4, Math.min(innerWidth - half() - 4, orbCenter));
  // The card's width (CardLayout.fit; layout.js): CARD.width, at most 8 short of each screen edge. The tabs
  // sit left of the island, squeezed as far as they go (TAB_FITS) before the card grows for them or
  // they move to a row of their own under the island.
  const ROW_H = 26;
  const maxHalf = () => window.innerWidth / 2 - 8;
  let fitNow = { half: CARD.width / 2, below: false };
  const half = () => fitNow.half;
  const tabsBelow = () => fitNow.below;
  const cardTop = () => Math.max(1, ISLAND.top - CARD.margin);
  // A page with the mates on it is taller (Layout.height: who, characters, accessories).
  const bodyH = (id = page) => BODY[id] || (PAGES.find((p) => p.id === id)?.els.includes('mates') ? BODY.mates : 176);
  // Where the page row starts, in the card (the card's top is cardTop() down the window).
  const bodyTop = () => FEET + CARD.gap - cardTop() + (tabsBelow() ? ROW_H + CARD.gap : 0);
  const cardH = (id = page) => bodyTop() + bodyH(id) + (editing ? SHELF.gap + SHELF.h : 0) + CARD.pad;
  const bodyW = () => half() * 2 - CARD.pad * 2;
  const tabsW = () => (tabsBelow() ? bodyW() : half() - CARD.barPad - ISLAND.w / 2 - 12);
  const pomoColor = (f) => (f?.phase === 'break' ? 'var(--green)' : 'var(--accent-deep)');
  const pomoLeft = (f, now) => Math.max(0, Math.ceil((f.endsAt - now) / 1000));
  const fmts = {};
  const fmt = (kind) => {
    const loc = lang() === 'en' ? 'en-US' : 'zh-TW';
    fmts[loc + kind] ||= new Intl.DateTimeFormat(loc, kind === 'time' ? { hour: 'numeric', minute: '2-digit' } : { month: kind === 'date' && loc === 'en-US' ? 'short' : 'long', day: 'numeric', weekday: 'short' });
    return fmts[loc + kind];
  };
  const timeFmt = { format: (d) => fmt('time').format(d), formatToParts: (d) => fmt('time').formatToParts(d) };
  const dateFmt = { format: (d) => fmt('date').format(d) };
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
  // tilt: { deg, px, py } tipped over about (px, py) in art pixels of the box (Common.drawMiniTilted):
  // the canvas then has room all round (`M`), and is moved back by it, so the mate stays where it was.
  // room: { top, side } in mini pixels kept clear round the box for what sticks out of it (a party hat
  // stands ~8 above a head drawn at the top of the box, a bow or headphones a little past its sides);
  // it hangs outside the element's own size (negative margins), so the layout around it is unchanged.
  function drawMate(canvas, actor, pose, frame, facing, k, now, tilt = null, room = null) {
    const dpr = window.devicePixelRatio || 1;
    const u = unit(k);
    const o = whole();
    // Bunbun's tail and arms reach past the box: the canvas grows on both sides and stays centred.
    const spill = Sprites.spill(actor.skin) * u;
    const M = tilt ? Sprites.MINI.H * u : 0;
    const T = room ? room.top * u : 0;
    const S = room ? room.side * u : 0;
    const w = Sprites.MINI.W * u + 2 * spill + 2 * M + 2 * S;
    const h = Sprites.MINI.H * u + 2 * M + T;
    canvas.style.marginLeft = spill || S ? `${-(spill + S) / dpr}px` : '';
    canvas.style.marginRight = S ? `${-S / dpr}px` : '';
    canvas.style.marginTop = T ? `${-T / dpr}px` : '';
    canvas.style.translate = M ? `${-M / dpr}px ${-M / dpr}px` : '';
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
    if (tilt) Common.drawMiniTilted(t, u, spill + M + S, M + T, actor, pose, frame, facing, now, tilt.deg, tilt.px, tilt.py);
    else Common.drawMiniAt(t, u, spill + S, T, actor, pose, frame, facing, now);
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

  // ---- Walkers (Helpers.swift Walker, Island.swift stepWalkers/syncMates/updateTalk) ------
  // Everyone stands on the island's bottom edge and walks either side of it, passing behind it in the
  // middle (in front of it, fading once wholly in). Working: wander, stop, peek round the island's edge, look at the pointer. Waiting for you:
  // go just outside and hop. Just done: cheer 3 s outside, sit 40 s, walk back into the island.
  // New ones come out of the island; those who leave walk back into it.

  const rand = (a, b) => a + Math.random() * (b - a);
  // The island's half and its lobes: a mate is seen once some of it is outside this.
  let HALF = BAR.half; // wider while there is a newer version to tell of
  // The island saying that there is one (update.js): it grows to both sides, and the mates it reaches jump aside.
  const told = window.IsleUpdate.create({
    shell, esc, L: (zh, en) => L(zh, en), icon: (n) => ic(n), rest: LOBE,
    send: (act) => desk.send('update', act),
    open: () => { entered = true; setOpen(true); },
    clear: () => !open && !orbMode && !compact && !peel && !undock?.sent && !dragId && !handing && !unseen && !settling && !shell.matches('.swap-out, .swap-in') && !window.IsleShot?.picking(),
    over: () => !!pointerAt && onBar(pointerAt.x, pointerAt.y),
    orb: () => orbMode,
    alert: () => desk.send('orb:alert'),
    sound: () => pop(),
    resize(lobe, was, words) {
      const old = ISLAND.w / 2 + was;
      HALF = ISLAND.w / 2 + lobe;
      document.documentElement.style.setProperty('--lobe', `${words}px`);
      document.documentElement.style.setProperty('--bar', `${2 * HALF}px`);
      const w = mateSize().w;
      for (const v of HALF > old && !open ? views.values() : []) {
        if (v.leaving || v.up || v.air || v.id === dragId || Math.abs(v.x) + w / 2 <= old - 1 || Math.abs(v.x) - w / 2 >= HALF) continue;
        v.startle = 0.45;
        v.goal = sideOf(v) * (HALF + w / 2 + 6);
        v.fast = 2;
      }
      wake();
    },
  });
  const onBar = (x, y) => told.speaking && Math.abs(x - mid()) <= HALF + 4 && y >= 0 && y <= BAR.top + BAR.h + 4;
  const shownAt = (v, w) => Math.abs(v.x) + w / 2 > HALF - 2;
  let pointerAt = null; // { x, y } in the window, for mates to look at
  let settling = true; // just started: the island says nothing yet
  let updateSaid = false; // main has told of a newer version since (init's word is older)
  let dragId = null; // the mate held by the mouse (picked up from beside the island)
  let handing = null; // the one dragged off onto the room window (main carry.js): in the air on its sheet now
  const landings = new Map(); // id -> { x, dir }: back from the air (the room), standing there when next on the list

  // Taken up by the room's sheet: the picture stays where it was till the sheet draws them there (no gap between).
  const standIns = new Map(); // id -> its element
  function dropStandIn(id, el = standIns.get(id)) {
    el?.remove();
    if (standIns.get(id) === el) standIns.delete(id);
  }
  const sinks = new Map(); // id -> how much lower one with a tall hat stands (drawWalker), for where it lands
  function createView(actor) {
    dropStandIn(actor.id);
    const el = document.createElement('div');
    el.className = 'walker';
    const pic = document.createElement('canvas');
    pic.className = 'pic';
    const badge = document.createElement('canvas');
    badge.className = 'badge hidden';
    el.append(pic, badge);
    walkersEl.append(el);
    const v = {
      id: actor.id, actor, el, pic, badge, x: 0, dir: Math.random() < 0.5 ? 1 : -1, mode: 'walk', timer: rand(1, 4), goal: null, fast: 1,
      cheer: 0, rest: 0, startle: 0, peekClock: 0, leaving: false, arriving: true, state: 'working', since: Date.now(), asleep: false, key: '', badgeKey: '',
    };
    views.set(v.id, v);
    return v;
  }

  // Just done (within 15 s): cheer. A session done long ago doesn't jump when the app opens.
  const cheers = (state, since) => (state === 'done' && Date.now() - since < 15000 ? 3 : 0);
  function setState(v, s) {
    if (s === v.state) return;
    v.state = s;
    v.since = Date.now();
    v.mode = 'walk';
    v.goal = null;
    v.timer = rand(2, 5);
    v.cheer = cheers(s, v.since);
    v.rest = 0;
  }

  function syncActors() {
    let ai = 0;
    // Only the ones by the island (main carry.js `place`): not the ones in the room or in the air between.
    const list = matesOn() ? actors.filter((a) => (a.place ?? 'isle') === 'isle' && (a.kind !== 'ai' || ++ai <= 6)) : []; // off: all walk back in
    for (const a of list) {
      let v = views.get(a.id);
      if (!v && a.state === 'leaving') continue; // already gone back in
      if (!v) {
        v = createView(a);
        // Back from the air: standing where they came down, not walking out of the island.
        if (landings.has(a.id)) {
          const at = landings.get(a.id);
          Object.assign(v, { x: at.x, dir: at.dir || v.dir, arriving: false, mode: 'idle', timer: rand(0.8, 2.6), tell: true });
        }
      }
      landings.delete(a.id);
      v.actor = a;
      v.asleep = a.state === 'sleep';
      if (a.state === 'leaving') v.leaving = true;
      else {
        if (v.leaving) v.arriving = true; // half way back in and staying after all: fades out of it again
        v.leaving = false;
        setState(v, a.state === 'wait' ? 'waiting' : a.state === 'done' ? 'done' : 'working');
      }
    }
    // Not on the list any more: walk back into the island.
    for (const v of views.values()) if (!list.some((a) => a.id === v.id)) v.leaving = true;
  }

  // Walk towards target; true once there.
  function walkTo(v, target, dt, fast = 1) {
    const d = target - v.x;
    if (Math.abs(d) < 1) {
      v.x = target;
      return true;
    }
    v.dir = d > 0 ? 1 : -1;
    v.x += v.dir * Math.min(Math.abs(d), WALK * fast * dt);
    v.mode = 'walk';
    return false;
  }
  const sideOf = (v) => (v.x < 0 || (v.x === 0 && v.dir < 0) ? -1 : 1);
  const face = (v, look) => { if (look !== null && Math.abs(look - v.x) > 4) v.dir = look > v.x ? 1 : -1; };
  function startWalk(v) {
    v.mode = 'walk';
    v.timer = rand(2, 6);
    if (Math.random() < 0.5) v.dir = -v.dir;
  }
  function wander(v, dt, inner, outer, w, look) {
    v.timer -= dt;
    if (v.mode === 'walk') {
      v.x += v.dir * WALK * dt;
      if (v.x > outer) { v.x = outer; v.dir = -1; } else if (v.x < -outer) { v.x = -outer; v.dir = 1; }
      if (v.timer > 0) return;
      if (Math.abs(v.x) < inner) { v.timer = 0.5; return; }
      if (Math.random() < 0.4) {
        v.mode = 'idle';
        v.timer = rand(1, 3);
      } else {
        v.goal = sideOf(v) * (inner - w * 0.55); // most of the body behind the island, the head out
        v.timer = 1;
      }
    } else if (v.mode === 'peek') {
      v.peekClock += dt;
      const spot = sideOf(v) * (inner - w * 0.55);
      v.x = v.peekClock % 2.6 > 2.0 ? spot - sideOf(v) * w * 0.3 : spot;
      v.dir = sideOf(v);
      if (v.timer <= 0) startWalk(v);
    } else if (v.mode === 'idle') {
      face(v, look);
      if (v.timer <= 0 || Math.abs(v.x) < inner) startWalk(v);
    } else startWalk(v);
  }

  // One step; false once a leaver is back inside the island.
  function stepMate(v, dt, inner, outer, w, slot, sleeping, look) {
    if (v.id === dragId || v.air) { v.mode = 'held'; v.goal = null; return true; } // held up, or falling back (carryStep moves them)
    if (v.knockUntil || v.slide) { v.mode = 'idle'; v.goal = null; return true; } // knocked over, or sliding (carryStep)
    if (v.leaving) return !walkTo(v, 0, dt, 1.5);
    if (v.startle > 0) {
      v.startle -= dt;
      v.mode = 'startle';
      return true;
    }
    // A bug to fight (fx 'bug'): stands where it is, facing it, till it's caught.
    if (v.fightUntil > Date.now()) {
      v.mode = 'fight';
      v.goal = null;
      v.dir = v.fightSide || v.dir;
      return true;
    }
    // You typing (Common.input): yours stops just outside the island and types along on its little
    // keyboard, a key a press, till you've stopped two seconds (Walker.step typing on the Mac).
    if (v.actor.kind === 'user' && !v.asleep && Common.typing()) {
      v.goal = null;
      if (Math.abs(v.x) < inner + 4) walkTo(v, sideOf(v) * (inner + 8), dt, 1.6);
      else { v.mode = 'type'; v.fast = 1; }
      return true;
    }
    if (v.mode === 'type') startWalk(v);
    if (sleeping) { // away from the keyboard, focusing, or waiting for Unity: stand just outside
      v.goal = null;
      if (Math.abs(v.x) < inner + 4) walkTo(v, sideOf(v) * (inner + 8), dt, v.fast);
      else { v.mode = 'idle'; v.fast = 1; face(v, look); }
      return true;
    }
    if (v.goal !== null && v.mode !== 'peek') {
      if (walkTo(v, v.goal, dt, v.fast)) {
        v.goal = null;
        v.fast = 1;
        if (v.mode === 'walk' && v.state === 'working' && Math.abs(v.x) < inner) {
          v.mode = 'peek';
          v.timer = rand(3, 7);
          v.peekClock = 0;
        }
      }
      return true;
    }
    if (v.state === 'waiting') {
      const spot = (slot % 2 === 0 ? -1 : 1) * (inner + 8 + Math.floor(slot / 2) * (w + 4));
      if (walkTo(v, spot, dt, 1.6)) v.mode = 'hop';
    } else if (v.state === 'done') {
      if (v.cheer > 0) {
        if (Math.abs(v.x) < inner + 4) walkTo(v, sideOf(v) * (inner + 8), dt, 1.6);
        else {
          v.mode = 'cheer';
          v.cheer -= dt;
          if (v.cheer <= 0) v.rest = 40;
        }
      } else if (v.rest > 0) {
        v.rest -= dt;
        if (Math.abs(v.x) < inner + 4) walkTo(v, sideOf(v) * (inner + 8), dt);
        else { v.mode = 'idle'; face(v, look); }
      } else if (walkTo(v, 0, dt)) v.mode = 'idle';
    } else wander(v, dt, inner, outer, w, look);
    return true;
  }

  // The 12 x 12 pixel marks above an AI: yellow "!" while it waits, green tick while it cheers.
  // Yours, while a level-up's free pull waits: a pink present with a dark ribbon ('e').
  const MARKS = { bang: ['o', 'o', 'o', '.', 'o'], check: ['....o', '...o.', 'o.o..', '.o...'], gift: ['.o.o.', 'ooeoo', 'eeeee', 'ooeoo', 'ooeoo'] };
  const MARK_COLOR = { bang: '#FBB954', check: '#91DB69', gift: '#ff8fb1' };
  function drawMark(canvas, kind) {
    const rows = MARKS[kind].flatMap((r) => { const wide = [...r].map((c) => c + c).join(''); return [wide, wide]; });
    const dpr = window.devicePixelRatio || 1;
    const u = Math.max(1, Math.round(dpr));
    const w = rows[0].length + 2;
    const h = rows.length + 2;
    canvas.width = w * u;
    canvas.height = h * u;
    canvas.style.width = `${(w * u) / dpr}px`;
    canvas.style.height = `${(h * u) / dpr}px`;
    const g = canvas.getContext('2d');
    g.clearRect(0, 0, canvas.width, canvas.height);
    const cells = [];
    rows.forEach((r, y) => [...r].forEach((c, x) => { if (c !== '.') cells.push([x + 1, y + 1]); }));
    g.fillStyle = '#1C1C1C'; // a dark rim first, so the mark shows on light windows too
    for (const [x, y] of cells) for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) g.fillRect((x + dx) * u, (y + dy) * u, u, u);
    g.fillStyle = MARK_COLOR[kind];
    for (const [x, y] of cells) g.fillRect(x * u, y * u, u, u);
    g.fillStyle = '#1C1C1C';
    rows.forEach((r, y) => [...r].forEach((c, x) => { if (c === 'e') g.fillRect((x + 1) * u, (y + 1) * u, u, u); }));
  }

  // What an AI says (Island.swift aiLine/doing): "Edit · Island.swift" -> "改 Island.swift".
  const VERB = {
    Edit: ['改', 'Editing'], Write: ['改', 'Editing'], MultiEdit: ['改', 'Editing'], NotebookEdit: ['改', 'Editing'], Read: ['看', 'Reading'], NotebookRead: ['看', 'Reading'],
    Grep: ['找', 'Searching'], Glob: ['找', 'Searching'], LS: ['找', 'Searching'], ToolSearch: ['找', 'Searching'], Bash: ['跑', 'Running'], PowerShell: ['跑', 'Running'],
    WebFetch: ['查', 'Looking up'], WebSearch: ['查', 'Looking up'], Agent: ['派小幫手', 'Delegating'], Task: ['派小幫手', 'Delegating'],
    TodoWrite: ['排待辦', 'Planning'], AskUserQuestion: ['問你', 'Asking you'],
  };
  const doing = (label) => {
    const [tool, ...rest] = String(label).split(' · ');
    const verb = VERB[tool] ? kit.L(...VERB[tool]) : tool;
    return rest.length ? `${verb} ${rest.join(' · ')}` : verb;
  };
  function aiLine(a, now) {
    if (a.say && a.say.until > now) return a.say.text;
    if (a.state === 'wait') return `🔔 ${a.label ? kit.L('等你允許：', 'Needs your OK: ') + doing(a.label) : kit.L('在等你', 'Waiting for you')}`;
    if (a.state === 'work') return a.label ? `${a.icon || '🛠️'} ${doing(a.label)}` : '';
    if (a.state === 'done') return kit.L('✅ 做完了', '✅ Done');
    return '';
  }
  // One AI talks at a time: a new line for 3.5 s, otherwise the one waiting for you. Lines over 60
  // characters are cut (a whole sentence fits).
  const talk = { id: null, text: '', until: 0, lines: new Map() };
  // A mate picked up says something of its own for a moment (swung, thrown, landed): over its usual bubble.
  let quip = null;
  const quipFor = (v, zh, en, ms) => { quip = { id: v.id, text: kit.L(zh, en), until: Date.now() + ms }; };
  function updateTalk(now) {
    let fresh = null;
    let waiting = null;
    const alive = new Set();
    for (const v of views.values()) {
      const a = v.actor;
      if (a.kind !== 'ai' || v.leaving) continue;
      alive.add(v.id);
      if (!shownAt(v, mateSize().w)) continue;
      const line = aiLine(a, now);
      if (!line) { talk.lines.delete(v.id); continue; }
      const t = { id: v.id, text: [...line].length > 60 ? `${[...line].slice(0, 59).join('')}…` : line };
      if (a.state === 'wait' && !waiting) waiting = t;
      if (talk.lines.get(v.id) !== line) { fresh = t; talk.lines.set(v.id, line); }
    }
    for (const id of talk.lines.keys()) if (!alive.has(id)) talk.lines.delete(id);
    if (fresh) Object.assign(talk, fresh, { until: now + 3500 });
    else if (!(talk.id && now < talk.until && alive.has(talk.id))) Object.assign(talk, waiting || { id: null, text: '' });
  }

  // The computer in use toward its next coin (Common.earnClock): the bar under your mate's feet.
  const earnStep = Common.earnClock();
  let earnFill = null;
  function stepWalkers(dt, now) {
    earnFill = earnStep(progress, user(), dt);
    const size = mateSize();
    placeCritters(size, now);
    const w = size.w;
    const inner = HALF + w / 2 + 2;
    // As far as the screen's edge (the window is the screen's width), never less than 40 out.
    const outer = Math.max(inner + 40, Math.min(mid(), window.innerWidth - mid()) - w / 2 - 6);
    if (dragId && !views.has(dragId)) dragId = null;
    // The pointer near the island: those standing turn to look.
    const p = pointerAt;
    const look = p && p.y < FEET + 90 && Math.abs(p.x - mid()) < HALF + 260 ? p.x - mid() : null;
    // Focusing: everyone stands still outside (the ones waiting or done still hop, to tell you).
    const quiet = (settings?.island?.pomodoroQuiet ?? true) && user()?.focus?.phase === 'focus';
    let slot = 0;
    for (const v of [...views.values()]) {
      carryStep(v, dt, size, outer);
      if (!v.dy) v.x = Math.min(Math.max(v.x, -outer), outer); // a narrower screen pulls everyone back in
      const waiting = v.state === 'waiting' && !v.leaving;
      const hush = quiet && v.state === 'working' && !v.leaving;
      const busy = v.actor.kind === 'user' && !!unityLine(now); // waiting for Unity: stands there saying so
      if (!stepMate(v, dt, inner, outer, w, waiting ? slot : 0, v.asleep || hush || busy, look)) {
        v.el.remove();
        views.delete(v.id);
        continue;
      }
      if (waiting) slot += 1;
      drawWalker(v, size, now);
    }
    drawTrails(now);
    updateTalk(now);
    placeBubbles(size);
  }

  // Picked up, a mate hangs from the pointer by the head the way the drop follows it: a little behind,
  // swinging on the way (the faster the hand, the further out), and let go, it flies on with the hand's
  // speed, falls back onto the island's edge, bounces once and lands. Over the island while up.
  const GRAVITY = 2600; // px/s²
  const SPRING = 75; // 1/s²: back up to the edge in about 0.4 s
  const DAMP = 12; // 1/s: a little past the edge, not a bounce off the screen
  const HOLD = 7; // the pointer holds them this far down the head
  const restTop = (size) => FEET - size.h + size.rim;
  // A hat or halo up past the top of the screen where they stand: that mate stands as much lower.
  const restOf = (v, size) => restTop(size) + (v.sink || 0);
  function carryStep(v, dt, size, outer) {
    const held = v.id === dragId && pointerAt;
    if (!held && !v.air && !v.dy && !v.ang && !v.angV && !v.knockUntil && !v.slide) return;
    const px = v.x, pdy = v.dy || 0;
    const left = -(mid() - size.w / 2), right = window.innerWidth - mid() - size.w / 2;
    const low = window.innerHeight - size.h - restOf(v, size) - 4;
    // Never up past the top of the screen: the top of what is drawn (a hat, a halo) stays on it.
    // (Never below where they stand, though: a drawing under 3 off the top stands as it is (drawWalker),
    // and a floor above 0 there kept them from ever landing.)
    const high = Math.min(0, Math.max(-size.h * 0.5, 1 - restOf(v, size) - (v.ink || 0)));
    if (held) {
      const k = 1 - Math.exp(-dt * 24); // close behind the hand
      v.x += (Math.min(Math.max(pointerAt.x - mid(), left), right) - v.x) * k;
      v.dy = pdy + (Math.min(Math.max(pointerAt.y - HOLD - restOf(v, size), high), low) - pdy) * k;
      // The hand's speed, smoothed: what a throw takes with it.
      const s = 1 - Math.exp(-dt * 18);
      v.vx = (v.vx || 0) + ((v.x - px) / dt - (v.vx || 0)) * s;
      v.vy = (v.vy || 0) + ((v.dy - pdy) / dt - (v.vy || 0)) * s;
    } else if (v.air) {
      // Let go under the edge they stand on, they spring back up to it as if on a band, a little past it
      // and back; let go above it (it is the screen's top: hardly ever), they drop back onto it.
      const ay = v.dy > 0 ? -SPRING * v.dy - DAMP * v.vy : GRAVITY - DAMP * v.vy * 0.3;
      v.vy += ay * dt;
      v.vx *= Math.exp(-0.8 * dt); // a little air in the way
      v.x += v.vx * dt;
      v.dy += v.vy * dt;
      if (v.x > outer) { v.x = outer; v.vx = -Math.abs(v.vx) * 0.5; bump(v); } else if (v.x < -outer) { v.x = -outer; v.vx = Math.abs(v.vx) * 0.5; bump(v); }
      if (v.dy < high) { v.dy = high; v.vy = Math.max(v.vy, 0); } // not off the top of the screen
      if (Math.abs(v.dy) < 1.5 && Math.abs(v.vy) < 70) {
        v.dy = 0;
        v.air = false;
        // Still going sideways: they slide on along the edge (below), the speed they came down with.
        v.slide = Math.abs(v.vx) > 60 ? v.vx : 0;
        v.vx = 0;
        v.vy = 0;
        v.startle = 0.45; // a little jolt on landing, then off they go
        v.mode = 'idle';
        v.timer = rand(1, 2);
        v.dir = v.x < 0 ? 1 : -1;
        // Thrown, or swung hard: knocked over by the landing, over the way they were going; up again
        // a moment later (the fall below).
        if (v.dizzy) {
          v.startle = 0;
          v.knockUntil = Date.now() + 1500;
          v.fallSide = v.flingDir || 1;
          v.fall = 0;
          v.fallV = v.fallSide * 120;
          quipFor(v, '唉唷！', 'Oof!', 1400);
        } else if (v.thrown) quipFor(v, '再一次！', 'Again!', 1600);
        v.thrown = false;
        v.dizzy = false;
      }
    }
    // Swung hard while held: they say so (not again for a while).
    if (held && Math.abs(v.vx || 0) > 1100 && Date.now() - (v.whoaAt || 0) > 2500) {
      v.whoaAt = Date.now();
      quipFor(v, '哇啊啊！', 'Whoa!', 1100);
    }
    // The swing: a pendulum hung from the head, pushed by the hand going sideways, settling in about
    // a second once it stops (on the ground it stands straight again).
    // Held: a real pendulum under the hand (Common.swing), swinging on a while after the hand stops.
    // Let go: from wherever it was, a lean with the way it flies, upright on the ground.
    if (held) {
      v.sw = v.sw || { a: ((v.ang || 0) * Math.PI) / 180 };
      v.ang = Common.swing(v.sw, v.x, dt);
      v.angV = (v.sw.w * 180) / Math.PI;
    } else {
      v.sw = null;
      const goal = v.air ? Math.min(25, Math.max(-25, (v.vx || 0) * 0.02)) : 0;
      v.ang = v.ang || 0;
      v.angV = (v.angV || 0) + ((goal - v.ang) * 150 - v.angV * (v.air ? 7 : 14)) * dt;
      v.ang += v.angV * dt;
    }
    if (!held && !v.air && Math.abs(v.ang) < 0.3 && Math.abs(v.angV) < 2) { v.ang = 0; v.angV = 0; }
    // Knocked over: tips over about the foot on that side, faster and faster (gravity), bumps on the
    // ground, lies there, then gets up again (drawn turned whole pixels: drawWalker's tilt).
    if (v.knockUntil && !held && !v.air) {
      const down = Date.now() < v.knockUntil;
      ({ a: v.fall, w: v.fallV } = Common.topple(v.fall, v.fallV, v.fallSide, dt, down));
      if (!down && !v.fall) { v.knockUntil = 0; v.fallV = 0; v.startle = 0.3; v.mode = 'idle'; v.timer = rand(1, 2); }
    } else if (v.knockUntil && (held || v.air)) { v.knockUntil = 0; v.fall = 0; v.fallV = 0; } // picked up again
    // Sliding along the edge after landing: friction slows them (lying down, more of it), the screen's
    // side bounces them back, and they knock into the others (collide).
    if (v.slide && !held && !v.air) {
      const fr = (v.knockUntil ? 1500 : 1000) * dt;
      v.slide = Math.abs(v.slide) <= fr ? 0 : v.slide - Math.sign(v.slide) * fr;
      v.x += v.slide * dt;
      if (v.x > outer) { v.x = outer; v.slide = -Math.abs(v.slide) * 0.45; bump(v); } else if (v.x < -outer) { v.x = -outer; v.slide = Math.abs(v.slide) * 0.45; bump(v); }
    }
    if (held || v.air || v.slide) collide(v, size);
    if (!held && !v.air) v.dy = 0;
    const up = held || v.air;
    if (up !== !!v.up) { v.up = up; (up ? liftEl : walkersEl).append(v.el); }
  }
  // Off the screen's side hard: a thump.
  function bump(v) {
    const sp = Math.abs(v.vx || v.slide || 0);
    if (sp > 500 && Date.now() - (v.bumpAt || 0) > 800) { v.bumpAt = Date.now(); quipFor(v, '咚！', 'Bonk!', 900); }
  }
  // Running into another mate outside the island (both on the screen, near the same height): they
  // bounce off each other like two balls of the same weight, a little of it lost; hit hard, the one hit
  // is knocked over the way it was pushed. Held, the hand pushes them along.
  function knockOver(o, side, ms = 1300) {
    if (o.knockUntil) return;
    Object.assign(o, { knockUntil: Date.now() + ms, fallSide: side, fall: 0, fallV: side * 150, startle: 0 });
  }
  function collide(v, size) {
    const held = v.id === dragId;
    const reach = size.w * 0.7;
    if (!shownAt(v, size.w)) return;
    const u1 = held || v.air ? v.vx || 0 : v.slide || 0;
    for (const o of views.values()) {
      if (o === v || o.leaving || o.id === dragId || !shownAt(o, size.w)) continue;
      const dx = o.x - v.x;
      if (Math.abs(dx) >= reach || Math.abs((o.dy || 0) - (v.dy || 0)) > size.h * 0.6) continue;
      const side = Math.sign(dx) || 1;
      const u2 = o.air ? o.vx || 0 : o.slide || 0;
      if ((u1 - u2) * side <= 0) continue; // already moving apart
      const e = 0.6, m = (u1 + u2) / 2, d = (u1 - u2) / 2;
      const v1 = held ? u1 : m - e * d, v2 = held ? u1 * 1.1 : m + e * d;
      if (!held) { if (v.air) v.vx = v1; else v.slide = v1; }
      if (o.air) o.vx = v2; else o.slide = v2;
      o.goal = null;
      // Apart again, so they don't hit twice.
      o.x = v.x + side * reach;
      const hard = Math.abs(u1 - u2);
      if (hard > 450) {
        if (o.air) { o.dizzy = true; o.flingDir = Math.sign(v2) || side; } // over once it lands
        else knockOver(o, Math.sign(v2) || side);
        quipFor(o, '哎呀！', 'Ow!', 1200);
      } else if (hard > 200) o.startle = 0.3;
      wake();
    }
  }

  // Play pressed (music.js kick): the mate beside the clock dances and says "🎶 HIT IT!" in the time's
  // place for a moment (the card is open, it is where play was pressed). MusicShow.hit on the Mac.
  const HIT_MS = 2600;
  let hitUntil = 0;
  window.addEventListener('isle:hitit', () => {
    if (!matesOn()) return;
    hitUntil = Date.now() + HIT_MS;
    wake();
  });
  const liftEl = document.createElement('div');
  liftEl.id = 'lifted';
  document.body.append(liftEl);
  const airborne = () => [...views.values()].some((v) => v.air || v.ang || v.knockUntil || v.slide || v.trail?.length);

  // The first row of a canvas with anything on it, in its pixels.
  function inkTop(c) {
    if (!c.width || !c.height) return 0;
    const d = c.getContext('2d').getImageData(0, 0, c.width, c.height).data;
    for (let y = 0; y < c.height; y++) for (let x = 0; x < c.width; x++) if (d[(y * c.width + x) * 4 + 3] > 8) return y;
    return 0;
  }

  // Carried or flying fast: a trail of afterimages in their colour behind them, fading in a quarter
  // of a second (one every 30 ms). Drawn in whole pixels like them, under the mates that are up.
  const TRAIL_MS = Common.TRAIL.ms;
  const trailCv = document.createElement('canvas');
  trailCv.id = 'trail';
  let trailOn = false;
  function trailOf(v, x, y, pose, frame, now) {
    v.trail = v.trail || [];
    const last = v.trail[v.trail.length - 1];
    const fast = Math.hypot(v.vx || 0, v.vy || 0) > 280 || Math.abs(v.slide || 0) > 280 || (v.fall && Math.abs(v.fallV || 0) > 200)
      || (v.up && Math.abs(v.angV || 0) > 400); // swinging round fast under a still hand
    if ((v.up || v.fall || v.slide) && fast && (!last || now - last.t >= Common.TRAIL.every)) {
      v.trail.push({ x, y, t: now, pose, frame, dir: v.dir, tilt: v.tilt });
      if (v.trail.length > Common.TRAIL.keep) v.trail.shift();
    }
    while (v.trail.length && now - v.trail[0].t > TRAIL_MS) v.trail.shift();
  }
  function drawTrails(now) {
    const any = [...views.values()].some((v) => v.trail?.length);
    if (!any && !trailOn) return;
    const dpr = window.devicePixelRatio || 1;
    const W = Math.round(innerWidth * dpr), H = Math.round(innerHeight * dpr);
    if (!trailCv.isConnected) liftEl.prepend(trailCv);
    if (trailCv.width !== W || trailCv.height !== H) {
      trailCv.width = W; trailCv.height = H;
      trailCv.style.width = `${innerWidth}px`; trailCv.style.height = `${innerHeight}px`;
    }
    const g = trailCv.getContext('2d');
    g.clearRect(0, 0, W, H);
    trailOn = any;
    if (!any) return;
    const u = unit(1);
    for (const v of views.values()) {
      if (!v.trail?.length) continue;
      const tint = Common.colorOf(v.actor).main;
      v.trail.forEach((s, i) => {
        if (i === v.trail.length - 1) return; // the newest is where they are
        const k = 1 - (now - s.t) / TRAIL_MS;
        if (k <= 0) return;
        g.globalAlpha = 0.5 * k * k;
        const t = s.tilt;
        Common.drawMiniTinted(g, u, Math.round(s.x * dpr), Math.round(s.y * dpr), v.actor, s.pose, s.frame, s.dir, now, tint, t?.deg || 0, t?.px || 0, t?.py || 0);
      });
    }
    g.globalAlpha = 1;
  }

  function drawWalker(v, size, now) {
    const a = v.actor;
    // Drawn in front of the island, walking over it and across its middle as usual. Only one going back
    // in for good (leaving) or just come out (arriving) fades: once all of it is in, the further in the
    // fainter (WalkingLayer.seen).
    const DEEP = size.w * 0.8;
    const out = Math.abs(v.x) + size.w / 2 - (HALF - 2);
    const clamp = (k) => Math.max(0, Math.min(1, k));
    const deep = v.up || !(v.leaving || v.arriving) ? 1 : clamp((out + DEEP) / DEEP);
    if (v.arriving && deep >= 1 && !v.leaving) v.arriving = false;
    // The island is saying something: whoever crosses it is gone by the time it reaches the words.
    const fade = v.up ? 1 : Math.min(deep, 1 - (1 - clamp((out - size.w * 0.35) / (size.w * 0.5))) * told.hush);
    v.el.classList.toggle('hidden', fade <= 0);
    if (fade <= 0) return;
    // Asleep, walking, happy (done, waiting), else breathing (Helpers.swift matePose); hanging while up.
    const state = v.asleep ? 'sleep' : v.mode === 'cheer' || v.mode === 'hop' ? 'done' : 'idle';
    let { pose, frame } = Common.poseFor({ ...a, state }, { moving: v.mode === 'walk' && !v.asleep, dragging: !!v.up, now, atStation: false });
    // Tipped: swinging from the head while held, or knocked over about a foot (carryStep). Turned in
    // whole pixels (Common.drawMiniTilted), never the picture rotated.
    if (v.mode === 'fight' && !v.up) { pose = 'command'; frame = Math.floor(now / 200) % 2; }
    if (v.mode === 'type' && !v.up) { pose = 'keys'; frame = Common.input.count % 4; }
    const special = v.air ? 'throw' : v.knockUntil ? (Date.now() < v.knockUntil ? 'fall' : 'rise') : v.mode === 'hop' ? 'jump' : null;
    if (special && Sprites.hasMotion(a.skin, special)) pose = special;
    else if (!special && pose === 'rest' && Sprites.hasMotion(a.skin, 'dance') && ext('music')?.playing?.()) pose = 'dance';
    const tilt = Sprites.hasMotion(a.skin, pose) && (pose === special || pose === 'dangle') ? null : v.fall ? { deg: v.fall, px: 14 + Math.sign(v.fall) * 7, py: Sprites.MINI.H * 2 }
      : Math.abs(v.ang || 0) >= 3 ? { deg: v.ang, px: 14, py: 12 } : null;
    v.tilt = tilt;
    const key = [a.skin, a.accessory, a.hue, pose, frame, v.dir, window.devicePixelRatio, rev, Sprites.tick(a.skin, now, pose, a.id),
      tilt ? `${Math.round(tilt.deg / 6)}@${tilt.px},${tilt.py}` : ''].join('|');
    if (key !== v.key) {
      v.key = key;
      drawMate(v.pic, a, pose, frame, v.dir, 1, now, tilt);
      // How far down the canvas the drawing starts (a halo starts high): the top of the screen keeps
      // all of it (carryStep), and standing, so does the edge they stand on (restOf).
      const look = [a.skin, a.accessory, window.devicePixelRatio, rev].join('|');
      if (!tilt && look !== v.inkKey) {
        v.inkKey = look;
        v.ink = inkTop(v.pic) / (window.devicePixelRatio || 1);
        // (Under 3 off it, the top of a head: left as it is.)
        const over = -(restTop(size) + v.ink);
        v.sink = over > 3 ? Math.ceil(over + 1) : 0;
        sinks.set(v.id, v.sink);
      }
    }
    const top = restOf(v, size) + (v.dy || 0) + (v.mode === 'startle' ? -5 : 0);
    const at = `translate(${Math.round(mid() + v.x - size.w / 2)}px, ${Math.round(top)}px)`;
    if (at !== v.at) { v.at = at; v.el.style.transform = at; stirred = true; }
    const op = fade >= 1 ? '' : fade.toFixed(2);
    if (op !== v.fade) { v.fade = op; v.el.style.opacity = op; v.el.classList.toggle('faded', fade < 0.5); }
    // Back from the air and drawn here: the sheet's can go once this is on the screen.
    if (v.tell) { v.tell = false; requestAnimationFrame(() => requestAnimationFrame(() => desk.send('carry', { op: 'stood', id: v.id }))); }
    if (a.kind === 'user') drawEarnBar(v, size, top);
    trailOf(v, mid() + v.x - size.w / 2 + size.rim, top + size.rim, pose, frame, now);
    // AI partners: "!" while waiting, a tick while cheering. Above the head is off the top of the
    // screen here, so the mark sits at the top edge on the shoulder away from the island.
    const mark = a.kind === 'ai' ? (v.state === 'waiting' ? 'bang' : v.mode === 'cheer' ? 'check' : '')
      : a.kind === 'user' && progress?.gifts?.length ? 'gift' : '';
    if (mark !== v.badgeKey) {
      v.badgeKey = mark;
      v.badge.classList.toggle('hidden', !mark);
      if (mark) drawMark(v.badge, mark);
    }
    if (mark) {
      // The present hops a little every three seconds.
      const beat = (now / 1000) % 3;
      v.badge.style.translate = mark === 'gift' && beat < 0.3 ? `0 ${(-3 * Math.sin((beat / 0.3) * Math.PI)).toFixed(1)}px` : '';
      v.badge.style.top = `${Math.max(0, 1 - top)}px`;
      v.badge.style.left = `${sideOf(v) > 0 ? size.w - 4 : -parseFloat(v.badge.style.width) + 4}px`;
    }
  }

  // Your mate: under its feet (over its head is the screen's top), the bar to the next coin; faint
  // unless the mouse is near. Not while held, flying, asleep (you're away) or with the mates off.
  function drawEarnBar(v, size, top) {
    if (!v.earnbar) {
      v.earnbar = document.createElement('i');
      v.earnbar.className = 'earnbar hidden';
      v.earnbar.innerHTML = '<b></b>';
      v.el.append(v.earnbar);
    }
    const on = earnFill !== null && matesOn() && !v.up && !v.air && !v.asleep && !v.knockUntil;
    const key = on ? `${Math.round(earnFill * 112)}|${Math.round(size.w)}|${Math.round(size.h)}` : '';
    if (key !== v.earnKey) {
      v.earnKey = key;
      v.earnbar.classList.toggle('hidden', !on);
      if (on) {
        v.earnbar.style.left = `${Math.round((size.w - 28) / 2)}px`;
        v.earnbar.style.top = `${Math.round(size.h + 1)}px`;
        v.earnbar.firstChild.style.width = `${(earnFill * 100).toFixed(1)}%`;
      }
    }
    const p = pointerAt;
    const near = !!p && Math.abs(p.x - (mid() + v.x)) < 90 && Math.abs(p.y - (top + size.h / 2)) < 80;
    if (near !== v.earnNear) { v.earnNear = near; v.earnbar.classList.toggle('near', near); }
    tickBar(v.earnbar, on);
  }
  // Each press of yours flashes the bar's end, and it stays clear while you type (Common.input): you
  // see the time you're putting in go in. (The room window's bar: window.js placeEarnBar.)
  function tickBar(bar, on) {
    const now = Date.now();
    const tick = on && now - Common.input.at < 160;
    const typing = on && Common.typing(now);
    if (tick !== bar.tick) { bar.tick = tick; bar.classList.toggle('tick', tick); }
    if (typing !== bar.typing) { bar.typing = typing; bar.classList.toggle('typing', typing); }
  }
  // ---- Bugs and parcels on the island's edge (fx.js 'bug' / 'chest'; the room draws its own) ----
  // A bug: beside the mate it came for, on the side away from the island; the mate stands and fights it
  // ('command') till it's caught, then the coin pops up (gainAt). A parcel: on the ground beside its mate,
  // where it dropped, until it's clicked open (its coins pop up the same way) or goes.
  const critters = new Map(); // id -> { kind, v, x, side, el, frame }
  // A parcel whose mate is in the room is there with them (room.js layParcels), not here.
  const parcelAway = (c) => actors.some((a) => a.id === c.actorId && a.place === 'room');
  const stillParcel = matchMedia('(prefers-reduced-motion: reduce)');
  function drawCritter(c, frame) {
    const u = unit(1);
    const fx = Sprites.FX[c.kind];
    const dpr = window.devicePixelRatio || 1;
    const el = c.el;
    if (el.width !== fx.w * u) {
      el.width = fx.w * u;
      el.height = fx.h * u;
      el.style.width = `${el.width / dpr}px`;
      el.style.height = `${el.height / dpr}px`;
    }
    const g = el.getContext('2d');
    g.imageSmoothingEnabled = false;
    g.clearRect(0, 0, el.width, el.height);
    Sprites.drawFx(g, u, c.kind, frame, c.kind === 'bug' ? -c.side : 1);
    c.frame = frame;
  }
  function addCritter(id, kind, v, x, side) {
    const el = document.createElement('canvas');
    el.className = `critter ${kind}`;
    walkersEl.append(el);
    const c = { kind, v, x, side, el, frame: -1, born: Date.now() };
    critters.set(id, c);
    drawCritter(c, 0);
    return c;
  }
  function dropCritter(id) {
    critters.get(id)?.el.remove();
    critters.delete(id);
  }
  function bugAt(f) {
    const v = views.get(f.actorId);
    if (!matesOn() || !v) return;
    const side = v.x < 0 ? -1 : 1;
    Object.assign(v, { fightUntil: Date.now() + f.duration, fightSide: side });
    addCritter(f.id, 'bug', v, 0, side);
    setTimeout(() => dropCritter(f.id), f.duration + 100);
  }
  function parcelAt(f) {
    if (!matesOn()) return;
    const v = views.get(f.actorId) || [...views.values()].find((x) => x.actor.kind === 'user');
    const size = mateSize();
    const side = v && v.x < 0 ? -1 : 1;
    // (A step further out than a bug would be, so the two never stand on each other.)
    const x = v && shownAt(v, size.w) ? v.x + side * (size.w / 2 + 50) : side * (HALF + 56);
    const c = addCritter(f.id, 'chest', v, x, side);
    c.actorId = f.actorId;
    c.el.title = L('打開包裹', 'Open the parcel');
    c.el.addEventListener('click', () => desk.invoke('chest:open', f.id));
  }
  // Every frame: the bug by its mate (its legs going), the parcel where it dropped; both on the ground the mates stand on.
  function placeCritters(size, now) {
    for (const c of critters.values()) {
      const fx = Sprites.FX[c.kind];
      const u = unit(1) / (window.devicePixelRatio || 1);
      const w = fx.w * u, h = fx.h * u;
      let x;
      if (c.kind === 'bug') {
        const v = c.v;
        const seen = v && !v.el.classList.contains('hidden') && shownAt(v, size.w) && !v.up && !v.air;
        c.el.classList.toggle('hidden', !seen);
        if (!seen) continue;
        x = mid() + v.x + c.side * (size.w / 2 + w / 2 - 2) - w / 2;
        const frame = Math.floor(now / 200) % 2;
        if (frame !== c.frame) drawCritter(c, frame);
      } else {
        const away = parcelAway(c);
        c.el.classList.toggle('hidden', away);
        if (away) continue;
        x = mid() + c.x - w / 2;
      }
      // A parcel: now and then a little hop and a gold glow, to say "click me" (Common.beckon; not under the pointer).
      let hop = 0;
      if (c.kind === 'chest') {
        const g = c.el.matches(':hover') ? 0 : Common.beckon(Date.now() - c.born - 1200);
        c.el.style.filter = g > 0.01 ? `brightness(${1 + 0.25 * g}) drop-shadow(0 0 ${4 * g}px rgba(255,210,63,${0.85 * g}))` : '';
        if (!stillParcel.matches) hop = Math.round(3 * g);
      }
      c.el.style.transform = `translate(${Math.round(x)}px, ${Math.round(restTop(size) + size.h - size.rim - h) - hop}px)`;
    }
  }
  const onParcel = (x, y) => [...critters.values()].some((c) => {
    if (c.kind !== 'chest' || parcelAway(c)) return false;
    const r = c.el.getBoundingClientRect();
    return x >= r.left - 2 && x <= r.right + 2 && y >= r.top - 2 && y <= r.bottom + 2;
  });

  // A gain (progress.js 'coins'): "+3", the coin, what for, rising beside the head of the mate it went
  // to, on the side away from the island (Common.gainHtml). Only for one seen beside the island.
  function gainAt(f) {
    const v = views.get(f.actorId);
    const size = mateSize();
    // (Only the ones by the island: the ones in the room or the air between have no view here.)
    if (!matesOn() || !v || v.el.classList.contains('hidden') || !shownAt(v, size.w)) return;
    const el = document.createElement('div');
    el.className = 'gain';
    el.innerHTML = Common.gainHtml(f, L, esc);
    const left = v.x < 0;
    const top = FEET - size.h + size.rim + (v.sink || 0) + (v.dy || 0);
    // Two at once (a job done and its tool use): the later one a line lower (above is the screen's top).
    const now = Date.now();
    v.gains = (v.gains || []).filter((t) => now - t < 700);
    el.style.top = `${Math.round(Math.max(top + 2, ISLAND.top + 4) + 16 * v.gains.length)}px`;
    v.gains.push(now);
    el.style.left = `${Math.round(mid() + v.x + (left ? -size.w / 2 - 2 : size.w / 2 + 2))}px`;
    el.style.setProperty('--gx', left ? '-100%' : '0%');
    walkersEl.append(el);
    setTimeout(() => el.remove(), 1500);
    if (f.amount > 0) coinsIn(f.amount, mid() + v.x, parseFloat(el.style.top) + 8, left);
  }

  // ---- Coins into the island (the wallet) ----
  // A gain's coins (up to 5) hop from the mate into the island's near end, one after another; under that
  // end a drop of the island comes down with your coins counting up to the new total, and goes back in
  // a moment after the last lands (CrowdScreen wallet on the Mac).
  const wallet = document.createElement('div');
  wallet.className = 'wallet';
  wallet.innerHTML = '<div><i class="gain-coin"></i><b></b></div>';
  walkersEl.append(wallet);
  const purse = { from: 0, to: 0, t0: 0, t1: 0, until: 0, shown: '' };
  const FLY_MS = 520;
  function coinsIn(amount, x0, y0, left) {
    const n = Math.min(5, amount);
    const x1 = mid() + (left ? -1 : 1) * (HALF - 40);
    const y1 = BAR.top + BAR.h / 2;
    for (let i = 0; i < n; i++) {
      const c = document.createElement('i');
      c.className = 'coin-fly';
      c.style.left = `${Math.round(x0)}px`;
      c.style.top = `${Math.round(y0)}px`;
      c.style.setProperty('--dx', `${Math.round(x1 - x0)}px`);
      c.style.setProperty('--dy', `${Math.round(y1 - y0)}px`);
      const inner = document.createElement('i');
      c.style.animationDelay = inner.style.animationDelay = `${220 + i * 90}ms`;
      c.append(inner);
      walkersEl.append(c);
      setTimeout(() => c.remove(), 220 + i * 90 + FLY_MS + 50);
    }
    // The drop counts from what it showed (or the total less these) up to the total, as they land.
    const now = Date.now();
    const total = progress?.coins ?? 0;
    const showing = now < purse.until;
    purse.from = showing ? Math.round(purseValue(now)) : Math.max(0, total - amount);
    purse.to = total;
    purse.t0 = now + 220 + FLY_MS;
    purse.t1 = purse.t0 + (n - 1) * 90 + 200;
    purse.until = purse.t1 + 1600;
    wallet.style.left = `${Math.round(x1)}px`;
    wallet.style.top = `${Math.round(BAR.top + BAR.h)}px`;
    busyAt = purse.until; // the island keeps drawing every frame till the drop is back in
  }
  function purseValue(now) {
    const k = Math.max(0, Math.min(1, (now - purse.t0) / Math.max(1, purse.t1 - purse.t0)));
    return purse.from + (purse.to - purse.from) * k;
  }
  // Every frame: the drop down from the first coin in till a moment after the last; the count rolling.
  function stepWallet(now) {
    const on = now >= purse.t0 && now < purse.until && matesOn();
    wallet.classList.toggle('on', on);
    if (!on) return;
    // The total may come in after the coins (progress after 'coins'): count up to it.
    if (progress && progress.coins > purse.to && now < purse.t1) purse.to = progress.coins;
    const text = String(Math.round(purseValue(now)));
    if (text !== purse.shown) { purse.shown = text; wallet.querySelector('b').textContent = text; }
  }

  // The talking AI's bubble, and yours (what you say: the pomodoro, a toast), on the side away from
  // the island, never above the island's top + 7.
  const bubbles = [document.createElement('div'), document.createElement('div')];
  bubbles.forEach((b) => { b.className = 'bub hidden'; walkersEl.append(b); });
  const bubbleOf = bubbles.map((bubble) => ({ bubble, line: null, who: null }));
  const bubbling = () => bubbleOf.some((h) => h.line && !h.line.still);
  function placeBubbles(size) {
    const now = Date.now();
    const me = [...views.values()].find((v) => v.actor.kind === 'user');
    const q = quip && quip.until > now ? quip : null;
    const qv = q && views.get(q.id);
    const mine = me && (qv === me ? q.text : window.IsleShot?.line() || unityLine(now) || (message && message.until > now ? message.text : Common.bubbleFor(me.actor, now)?.text));
    const lines = [[me, mine], qv && qv !== me ? [qv, q.text] : [views.get(talk.id), talk.text]];
    let first = null; // where the first of the two is: [from, to] across
    lines.forEach(([who, text], i) => {
      const h = bubbleOf[i], b = h.bubble;
      const on = !!(who && text && (shownAt(who, size.w) || who.up));
      if (on) h.who = who;
      // Popping out letter by letter, changing and closing as in the room (Common.setBubble); kept where
      // it was while it closes.
      const v = h.who && views.get(h.who.id);
      const live = !!v && Common.setBubble(h, on ? { text } : null, 'bub', now);
      b.classList.toggle('hidden', !live);
      if (!live) return;
      const fx = mid() + v.x - size.w / 2;
      // On the side away from the island; by the screen's edge, the other side.
      const bw = b.offsetWidth;
      let left = v.x < 0;
      if (left && fx - 4 - bw < 4) left = false;
      else if (!left && fx + size.w + 4 + bw > window.innerWidth - 4) left = true;
      const top = FEET - size.h + size.rim + (v.sink || 0) + (v.dy || 0);
      // Beside each other they would be written over one another: the second a line lower.
      const from = left ? fx - 4 - bw : fx + size.w + 4;
      const under = first && from < first[1] && from + bw > first[0];
      first ||= [from, from + bw];
      b.style.top = `${Math.max(top + 2, ISLAND.top + 7) + (under ? 17 : 0)}px`;
      b.style.left = left ? '' : `${Math.round(fx + size.w + 4)}px`;
      b.style.right = left ? `${Math.round(window.innerWidth - fx + 4)}px` : '';
      b.style.transformOrigin = left ? '100% 50%' : '0% 50%'; // out of the head's side
    });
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
    ? `<div class="act" data-go="1">${ic('stop')}${L('停止', 'Stop')}</div>`
    : `<div class="act pri" data-go="1">${ic('timer')}${L(`開始 ${settings.pomodoro?.focus || 25} 分`, `Start ${settings.pomodoro?.focus || 25} min`)}</div>`);
  // Text that can't be wider than its box shrinks, down to `least` of its size (minimumScaleFactor).
  const fitText = (el, least) => {
    el.style.transform = '';
    const box = el.parentElement.clientWidth;
    const k = el.scrollWidth > box && box > 0 ? Math.max(least, box / el.scrollWidth) : 1;
    if (k < 1) el.style.transform = `scale(${k})`;
  };

  const MAKE = {
    clock(w) {
      const el = plate('clock', w);
      let compact;
      const shape = (n) => { // alone and wide: in the middle
        compact = n < 330;
        el.classList.toggle('compact', compact);
        el.classList.toggle('centered', n >= 640);
      };
      shape(w);
      const pic = document.createElement('canvas');
      const box = document.createElement('div');
      box.className = 'box';
      el.append(pic, box);
      box.addEventListener('click', (e) => {
        if (e.target.closest('[data-go]')) desk.invoke('focus:toggle');
        else if (e.target.closest('[data-route]')) kit.live(() => go('route'));
        else if (e.target.closest('[data-gift]')) kit.live(() => go('mates', 'gacha'));
      });
      // Under the date (LevelLine): the level and a bar to the next one; a present (gift.fill) while a
      // level-up's free pull waits. The level opens the unlock route.
      const levelLine = () => {
        const p = progress;
        if (!matesOn() || !p?.level || !ext('route')) return '';
        const span = p.levelCeil - p.levelFloor;
        const got = p.xp - p.levelFloor;
        const fill = span > 0 ? Math.max(0, Math.min(100, (got / span) * 100)) : 100;
        const left = Math.max(0, Math.ceil(span - got));
        return `<div class="lvline"><span class="lvgo" data-route="1" title="${esc(L(`還差 ${left} 經驗升級。點開看解鎖路線`, `${left} XP to the next level. Click for the unlock route`))}">`
          + `<b>Lv ${p.level}</b><i class="xp"><b style="width:${fill.toFixed(1)}%"></b></i>`
          + '</span>'
          + (p.gifts?.length ? `<span class="lvgift" data-gift="1" title="${esc(L('升級禮物：到招募免費抽一次', 'Level-up gift: a free pull at Recruit'))}">${ic('gift')}</span>` : '')
          + '</div>';
      };
      // Right-click (ClockMateMenu): who stands next to the clock — you, a resident, or nobody.
      el.addEventListener('contextmenu', async (e) => {
        e.preventDefault();
        e.stopPropagation();
        if (!matesOn()) return;
        const want = settings.island?.clockMate;
        const now = want === 'none' ? 'none' : clockMate()?.id;
        const me = user();
        const items = [{ header: true, label: L('時間旁邊放', 'Next to the clock') },
          { id: 'user', label: me?.name || L('你', 'You'), checked: now !== 'none' && (!now || now === me?.id) },
          ...actors.filter((a) => a.kind === 'resident' && a.state !== 'leaving').map((a) => ({ id: a.id, label: a.name || a.id, checked: now === a.id })),
          { id: 'none', label: L('不放角色', 'Nobody'), checked: now === 'none' }];
        const pick = await desk.invoke('isle:menu', { items }).catch(() => null);
        if (pick) setIsland({ clockMate: pick === 'user' ? null : pick });
      });
      let key = '';
      let text = '';
      return {
        el,
        update(now) {
          const me = clockMate();
          const hit = hitUntil > now; // play just pressed: dancing to it, 🎶 HIT IT! where the time is
          pic.classList.toggle('hidden', !me);
          pic.classList.toggle('hit', hit);
          if (me) {
            // Fits the height and leaves the time its room, in whole steps so it stays crisp.
            const k = Math.max(1, Math.min(4, Math.floor(((176 - 32) * 0.95) / (Sprites.MINI.H * 2)), Math.floor((compact ? 64 : 130) / (Sprites.MINI.W * 2))));
            let { pose, frame } = Common.poseFor(hit ? { ...me, state: 'done' } : me, { moving: false, dragging: false, now, atStation: false });
            if (hit && Sprites.hasMotion(me.skin, 'dance')) pose = 'dance';
            const kk = [me.skin, me.accessory, me.hue, pose, frame, k, window.devicePixelRatio, rev, Sprites.tick(me.skin, now, pose, 'clock:' + me.id)].join('|');
            if (kk !== key) {
              key = kk;
              // (With room for a hat above and a bow or headphones at the sides: the canvas is no wider
              // in the row, the extra hangs over the gap and the padding.)
              drawMate(pic, { ...me, id: 'clock:' + me.id }, pose, frame, 1, k, now, null, { top: 8, side: 3 });
            }
          }
          const d = new Date(now);
          const f = user()?.focus;
          let html;
          if (hit) html = `<div class="msg hit">${Glyphs.html('🎶 HIT IT!')}</div>`;
          else if (message && message.until > now) html = `<div class="msg">${Glyphs.html(message.text)}</div>`;
          else if (f) {
            // The pomodoro runs: the whole card turns into its countdown.
            const c = pomoColor(f);
            html = `<div class="countdown"><small style="color:${c}">${f.phase === 'break' ? L('休息中', 'Break') : L('專注中', 'Focus')}</small>`
              + `<div class="digits num" style="color:${c}">${mss(pomoLeft(f, now))}</div>${pomoButton(f)}</div>`;
          } else html = `<div class="time num">${timeFmt.format(d)}</div><div class="date">${dateFmt.format(d)}</div>${levelLine()}`;
          if (html !== text) {
            text = html;
            box.innerHTML = html;
            const t = box.querySelector('.time, .digits');
            if (t) fitText(t, t.classList.contains('time') ? 0.45 : 0.6);
            // More than three lines of it: smaller, so that its end (done, or what is asked) is there too.
            const m = box.querySelector('.msg:not(.hit)');
            if (m) m.classList.toggle('long', m.scrollHeight > m.clientHeight + 1);
          }
        },
        resize(n) { shape(n); key = text = ''; return true; },
      };
    },
    battery(w) {
      const el = plate('battery', w);
      let key = '';
      return {
        el,
        resize(n) { w = n; key = ''; return true; },
        update() {
          const b = power();
          // Wide (batteryGrid): a row of big rings with their names, as many as go in (seven on a page of its own).
          const big = w >= 480;
          const room = w - 40;
          const devices = [...(b ? [{ ...b, name: L('本機', 'PC'), local: true }] : []), ...peripherals].slice(0, big ? Math.max(4, Math.floor(room / 130)) : undefined);
          const k = JSON.stringify(devices);
          if (k === key) return;
          key = k;
          el.classList.toggle('big', big);
          if (!devices.length) {
            el.innerHTML = `<div class="none">${ic('battery100')}</div>`;
            return;
          }
          el.innerHTML = `<div class="${big ? 'line-up' : `grid devices${devices.length === 1 ? ' one' : ''}`}" style="--dev-w:${Math.min(room / devices.length, 180)}px">` + devices.map(d => {
            const tint = d.charging ? 'var(--green)' : d.pct <= 20 ? 'var(--red)' : 'rgba(145,219,105,.9)';
            return `<div class="dev" title="${esc(d.name)}"><div class="ring">${big ? ring(d.pct / 100, tint, 80, 8) : ring(d.pct / 100, tint, 46, 5)}${ic(d.local ? 'laptop' : 'battery75')}</div>`
              + `<small>${d.charging ? ic('bolt') : ''}${d.pct}%</small><span class="dev-name">${esc(d.name)}</span></div>`;
          }).join('') + '</div>';
        },
      };
    },
    ai(w) {
      const el = plate('ai', w);
      el.innerHTML = `<div class="head">${ic('sparkle')}AI<span class="sp"></span><span class="hk"></span><span class="terms"></span></div><div class="serr hidden"></div><div class="snote hidden"></div><div class="list"></div>`;
      const list = el.querySelector('.list');
      const head = el.querySelector('.head');
      const hk = el.querySelector('.hk');
      const terms = el.querySelector('.terms');
      const err = el.querySelector('.serr');
      const note = el.querySelector('.snote');
      // 開新終端, on the island's display. Only while the shortcuts block, which has the terminals (as on
      // the Mac), is on no page: a layout of your own keeps its button.
      const termsElsewhere = () => pagesModel.some((p) => p.items.includes('shortcuts'));
      const termButton = () => (termsElsewhere() ? ''
        : `<div class="act term" data-term title="${esc(L('開新的終端機，放到最大', 'New terminal, maximized'))}">${ic('plus')}${ic('terminal')}${L('終端', 'Terminal')}</div>`);
      const flip = (fn) => kit.live(() => fn().then(() => { key = ''; }));
      el.addEventListener('click', (e) => {
        const t = e.target.closest('[data-hook],[data-agent],[data-term],[data-focus]');
        if (!t) return;
        if (t.dataset.hook) flip(flipHook);
        else if (t.dataset.agent) flip(() => flipAgent(t.dataset.agent));
        else if (t.dataset.term !== undefined) desk.invoke('isle:terminal', null, null);
        else if (t.dataset.focus && !editing) {
          // 點一下跳到那個 Claude 的視窗 (IslandController.focus): the card closes, its window comes forward.
          sticky = false;
          pinned = false;
          setOpen(false);
          desk.invoke('ai:focus', t.dataset.focus);
        }
      });
      // Right-click the title: where the switches have no room, they are turned on and off from here.
      head.addEventListener('contextmenu', async (e) => {
        e.preventDefault();
        e.stopPropagation();
        const item = (id, on, name) => ({ id, label: on ? L(`關掉 ${name} 狀態`, `Turn ${name} status off`) : L(`打開 ${name} 狀態`, `Turn ${name} status on`) });
        const pick = await desk.invoke('isle:menu', { items: [item('hook', hookOn, 'Claude'), item('codex', agentsOn.codex, 'Codex'), item('agy', agentsOn.agy, 'Antigravity')] }).catch(() => null);
        if (pick === 'hook') flip(flipHook);
        else if (pick === 'codex' || pick === 'agy') flip(() => flipAgent(pick));
      });
      // The switches (ClaudeHookChip, AgentHookChip) and the terminal buttons: full names if they fit,
      // then short ones, then only Claude's icon, then only the buttons (ViewThatFits).
      const drawChips = () => {
        const claudeTip = hookOn ? L('島看得到每個 Claude 在做什麼。按一下關掉', 'The island shows what each Claude is doing. Click to turn off')
          : L('關著：島看不到 Claude 在做什麼。按一下打開', "Off: the island can't see what Claude is doing. Click to turn on");
        const agent = (k, short) => {
          const name = k === 'codex' ? 'Codex' : 'Antigravity';
          const tip = agentsOn[k] ? L(`島看得到 ${name} 在做什麼。按一下關掉`, `The island shows what ${name} is doing. Click to turn off`)
            : L(`關著：島看不到 ${name} 在做什麼。按一下打開`, `Off: the island can't see what ${name} is doing. Click to turn on`);
          return chip('radio', short ? (k === 'codex' ? 'Codex' : 'Agy') : L(`${name} 狀態`, `${name} status`), agentsOn[k], tip, `data-agent="${k}"`);
        };
        terms.innerHTML = termButton();
        const tries = [
          () => chip('activity', L('Claude 狀態', 'Claude status'), hookOn, claudeTip, 'data-hook="1"') + agent('codex') + agent('agy'),
          () => chip('activity', 'Claude', hookOn, claudeTip, 'data-hook="1"') + agent('codex', true) + agent('agy', true),
          () => chip('activity', null, hookOn, claudeTip, 'data-hook="1"'),
          () => '',
        ];
        for (const t of tries) {
          hk.innerHTML = t();
          if (head.scrollWidth <= head.clientWidth + 0.5) break;
        }
      };
      const KIND = { think: 'working', work: 'working', wait: 'waiting' };
      const RANK = { waiting: 0, working: 1, done: 2 };
      const LABEL = { waiting: [['等你回覆', 'waiting'], 'yellow'], working: [['做事中', 'working'], 'orange'], done: [['做完了', 'done'], 'green'] };
      const ICON = {
        working: '<span class="dots"><i></i><i></i><i></i></span>',
        waiting: ic('hand', 'color:var(--yellow)'),
        done: ic('check', 'color:var(--green)'),
      };
      // GPT / Gemini reviews running (main: agent-watch.js): a row of their own while they run.
      const REVIEW = { gpt: ['radio', 'var(--green)', ['GPT 複查', 'GPT review']], gemini: ['sparkles', '#73a6ff', ['Gemini 複查', 'Gemini review']] };
      const FOCUSABLE = new Set(['claude', 'codex', 'agy']);
      let key = '';
      return {
        el,
        resize(n) { w = n; key = ''; return true; },
        update(now) {
          const ago = (a) => {
            const m = Math.floor((now - (a.since || a.startedAt || now)) / 60000);
            return m < 1 ? L('剛剛', 'now') : m < 60 ? L(`${m} 分`, `${m}m`) : L(`${Math.floor(m / 60)} 小時`, `${Math.floor(m / 60)}h`);
          };
          const ai = actors.filter((a) => a.kind === 'ai' && a.state !== 'leaving');
          // Waiting for you first, then working, then done; newer first within each.
          const rows = ai.filter((a) => !REVIEW[a.source])
            .map((a) => ({ a, kind: KIND[a.state] || 'done' }))
            .sort((x, y) => RANK[x.kind] - RANK[y.kind] || (y.a.since || 0) - (x.a.since || 0));
          const reviews = Object.keys(REVIEW).filter((k) => ai.some((a) => a.source === k && KIND[a.state] === 'working'));
          const k = [hookOn, hookError, agentNote, JSON.stringify(agentsOn), termsElsewhere(), lang(), reviews.join(',')].join('~')
            + (rows.map(({ a, kind }) => [a.id, a.name, kind, a.label, ago(a)].join('~')).join('|') || 'none');
          if (k === key) return;
          key = k;
          drawChips();
          err.textContent = hookError;
          err.classList.toggle('hidden', !hookError);
          note.textContent = agentNote;
          note.classList.toggle('hidden', !agentNote);
          if (!rows.length && !reviews.length) {
            // Nobody at work. With Claude 狀態 off: say so, and a button to turn it on.
            list.className = hookOn ? 'empty' : 'empty off';
            list.innerHTML = hookOn ? esc(L('現在沒有在做事', 'Nothing running'))
              : `<div>${esc(L('Claude 狀態關著，島看不到 Claude 在做什麼', "Claude status is off, so the island can't see what Claude is doing"))}</div><div class="act pri" data-hook="1">${L('打開', 'Turn on')}</div>`;
            return;
          }
          list.className = 'rows';
          list.innerHTML = rows.map(({ a, kind }) => {
            const [words, color] = LABEL[kind];
            const label = L(...words);
            // Whose it is, when it isn't Claude's: Codex, Antigravity.
            const who = a.agent || { codex: 'Codex', agy: 'Antigravity' }[a.source];
            const agent = who ? `<span class="agent">${esc(who)}</span>` : '';
            const tip = kind === 'waiting' && a.label ? `<div class="note">${esc(a.label)}</div>` : '';
            const go = FOCUSABLE.has(a.source) ? ` data-focus="${esc(a.id)}" title="${esc(L('跳到它的視窗', 'Go to its window'))}"` : '';
            return `<div class="row${go ? ' go' : ''}"${go}><div class="line"><em>${ICON[kind]}</em>${agent}<b>${esc(a.name || 'AI')}</b><span class="sp"></span>`
              + `${w < 400 ? '' : `<u style="color:var(--${color})">${label}</u>`}<i>${ago(a)}</i></div>${tip}</div>`;
          }).join('') + reviews.map((r) => {
            const [icon, color, words] = REVIEW[r];
            return `<div class="row review"><div class="line"><em>${ic(icon, `color:${color}`)}</em><b>${esc(L(...words))}</b><span class="sp"></span><i>${L('跑著', 'running')}</i></div></div>`;
          }).join('');
        },
      };
    },
    pomodoro(w) {
      const small = w < 440;
      const el = plate(`pomo${small ? ' small' : w >= 640 ? ' centered' : ''}`, w);
      const size = small ? 102 : 150;
      const sw = small ? 8 : 10;
      const opt = (k, title, list) => `<div class="opt" data-row="${k}"><span>${title}</span>${list.map((n) => `<div class="cap" data-k="${k}" data-n="${n}">${L(`${n} 分`, `${n} min`)}</div>`).join('')}</div>`;
      el.innerHTML = `<div class="pring"><div><small></small><span class="num"></span></div></div>`
        + (small ? '<div class="go"></div><div class="quiet corner"></div>'
          : `<div class="opts">${opt('focus', L('專注', 'Focus'), [15, 25, 45, 60])}${opt('break', L('休息', 'Break'), [5, 10, 15])}<div class="go-row"><div class="go"></div><div class="today"></div></div><div class="quiet"></div></div>`);
      const pring = el.querySelector('.pring');
      const label = el.querySelector('small');
      const digits = el.querySelector('.pring span');
      const go = el.querySelector('.go');
      const today = el.querySelector('.today');
      const quiet = el.querySelector('.quiet');
      el.addEventListener('click', (e) => {
        if (e.target.closest('[data-quiet]')) return kit.live(() => setIsland({ pomodoroQuiet: !(settings.island?.pomodoroQuiet ?? true) }));
        if (e.target.closest('[data-go]')) return desk.invoke('focus:toggle');
        const cap = e.target.closest('.cap[data-k]');
        if (cap) desk.invoke('settings:set', { pomodoro: { ...settings.pomodoro, [cap.dataset.k]: Number(cap.dataset.n) } });
      });
      let key = '';
      return {
        el,
        // (Small and big hold different things: from one to the other it is made anew.)
        resize(n) { el.classList.toggle('centered', n >= 640); return n < 440 === small; },
        update(now) {
          const f = user()?.focus;
          const pomo = settings.pomodoro || { focus: 25, break: 5 };
          const left = f ? pomoLeft(f, now) : pomo.focus * 60;
          const rounds = progress?.days?.[progress.today]?.rounds || 0;
          const hush = settings.island?.pomodoroQuiet ?? true;
          const k = [f?.phase, left, pomo.focus, pomo.break, rounds, hush, lang()].join('|');
          if (k === key) return;
          // QuietChip: while you focus, the mates by the island stand still.
          quiet.innerHTML = chip('moon', small ? null : L('專注時小人安靜', 'Mates keep quiet while you focus'), hush,
            hush ? L('專注中小人站著不亂跑。按一下關掉', 'Mates stand still while you focus. Click to turn off') : L('專注中小人照常走動。按一下打開', 'Mates wander as usual while you focus. Click to turn on'), 'data-quiet="1"');
          const was = key;
          key = k;
          const c = pomoColor(f);
          // The ring fills as the time goes (0 when idle).
          const svg = pring.querySelector('svg');
          const html = ring(f ? 1 - (left * 1000) / f.total : 0, c, size, sw);
          if (svg) svg.outerHTML = html;
          else pring.insertAdjacentHTML('afterbegin', html);
          if (!was) pring.querySelector('.arc').style.transition = 'none';
          label.textContent = f ? (f.phase === 'break' ? L('休息中', 'Break') : L('專注中', 'Focus')) : small ? L('番茄鐘', 'Pomodoro') : L('準備好了', 'Ready');
          label.style.color = f ? c : 'var(--label-2)';
          digits.textContent = mss(left);
          digits.style.color = f ? c : '#fff';
          go.innerHTML = pomoButton(f);
          el.querySelectorAll('.opt').forEach((r) => r.classList.toggle('off', !!f));
          el.querySelectorAll('.cap[data-k]').forEach((cap) => {
            const on = pomo[cap.dataset.k] === Number(cap.dataset.n);
            cap.classList.toggle('sel', on);
          });
          if (today) today.innerHTML = '<i></i>'.repeat(Math.min(rounds, 8)) + `<span>${rounds ? L(`今天 ${rounds} 輪`, `${rounds} today`) : L('今天還沒做完一輪', 'None finished today')}</span>`;
        },
      };
    },
  };

  // ---- Settings (Settings.swift SettingsPage) ------------------------------------------
  const L = (zh, en) => kit.L(zh, en);
  // Two columns in one plate, nothing more (as the Mac's card): features, layout, theme colour |
  // language, screens without a notch, the shortcut, then where the finer settings live and Done.
  // Every change is saved at once.

  const { THEMES, isHex, hsbOf } = Common;
  let themePreview = null; // the hue pad while it is being dragged: shown at once, saved on release
  const theme = () => Common.themeOf(themePreview || settings?.island?.theme);
  // HuePad: left to right the hue, top to bottom how strong (0.2 … 0.85), brightness always full.
  const PAD = { lo: 0.2, hi: 0.85 };
  const padColor = (x, y) => {
    const h = Math.min(x, 0.999) * 6;
    const s = PAD.lo + (PAD.hi - PAD.lo) * y;
    const k = 1 - Math.abs((h % 2) - 1);
    const c = [[1, k, 0], [k, 1, 0], [0, 1, k], [0, k, 1], [k, 0, 1], [1, 0, k]][Math.floor(h)];
    return `#${c.map((v) => Math.round((1 - s + s * v) * 255).toString(16).padStart(2, '0')).join('')}`;
  };
  let padPressed = null; // { hex, x, y }: the dot stays where it was pressed (hex -> place is a little off)
  const padPlace = (hex) => {
    if (padPressed?.hex === hex) return padPressed;
    const c = hsbOf(hex);
    return { x: c.h, y: (Math.min(Math.max(c.s, PAD.lo), PAD.hi) - PAD.lo) / (PAD.hi - PAD.lo) };
  };
  function applyLook() {
    Common.applyTheme(themePreview || settings?.island?.theme);
    shell.classList.toggle('notch', settings?.island?.islandStyle === 'notch');
    // The card's background (設定卡「卡片背景」): how dark a veil lies over the blurred desktop.
    document.body.classList.toggle('card-frost', settings?.island?.cardBack === 'frost');
    document.body.classList.toggle('card-dark', settings?.island?.cardBack === 'dark');
  }
  const setIsland = (patch) => desk.invoke('settings:set', { island: { ...settings.island, ...patch } });
  // 'ctrl+alt+space' -> 'Ctrl+Alt+Space'.
  const prettyKey = (s) => s.split('+').map((k) => ({ ctrl: 'Ctrl', alt: 'Alt', shift: 'Shift', win: 'Win', space: 'Space' }[k] || k.toUpperCase())).join('+');
  let recording = false;
  // Claude 狀態 (ClaudeHook): its switch lives on the AI element now, not in the settings card.
  let hookOn = false;
  let hookError = '';
  async function flipHook() {
    const st = await desk.invoke(hookOn ? 'hooks:uninstall' : 'hooks:install').catch((err) => ({ error: String(err) }));
    hookError = st?.error || '';
    if (!st?.error) hookOn = !!st?.installed;
  }
  // FeatureChip: a feature's own little switch, on its own element. Lit = on; a click flips it.
  const chip = (icon, title, on, tip, attrs) => `<div class="fchip${on ? ' on' : ''}" title="${esc(tip)}" ${attrs}>${ic(icon)}${title ? `<span>${esc(title)}</span>` : ''}</div>`;
  let agentsOn = { codex: false, agy: false }; // Codex / Antigravity hooks (agent-hooks.js)
  let agentNote = '';
  let agentsReal = null; // the switches as they are, while the showreel draws them lit
  async function flipAgent(agent) {
    const on = !agentsOn[agent];
    const st = await desk.invoke('agents:set', agent, on).catch((err) => ({ error: String(err) }));
    hookError = st?.error || '';
    if (!st?.error) agentsOn = { ...agentsOn, [agent]: !!st?.installed };
    agentNote = st?.error || !on ? ''
      : agent === 'codex' ? L('下次打開 Codex 時，它會問要不要信任新的 hook：在 /hooks 裡按信任', 'Next time you open Codex it asks about the new hooks: trust them in /hooks')
        : L('重開 Antigravity 之後生效', 'Takes effect after restarting Antigravity');
  }
  // 跨電腦同步 (Settings.swift SettingsUI.sync): syncState (up by BODY) comes from main; the code itself never comes here.
  let syncNote = '';
  let syncBusy = false;
  const SYNC_EN = {
    '這個版本沒有同步': 'This version has no sync', '等一下再試': 'Try again in a moment', '存檔太大，同步不了': 'The save is too big to sync',
    '連不上同步伺服器，等一下再試': "Can't reach the sync server. Try again later", '同步碼是 20 個字，再看一次有沒有打錯': 'A sync code is 20 characters. Check it again',
    '找不到這個同步碼': 'No save has this code', '同步伺服器現在怪怪的，等一下再試': 'The sync server is acting up. Try again later',
    '這個同步碼打不開那份存檔': "This code doesn't open that save", '那份存檔讀不懂': "Couldn't read that save",
    '另一台電腦的 Deskmates 比較新，先更新這一台': 'Your other computer runs a newer Deskmates. Update this one',
    '另一台電腦的 Deskmates 比較舊，先更新那一台': 'Your other computer runs an older Deskmates. Update that one',
    '這台的存檔備份不了，先不換': "Couldn't back up this save, so it wasn't replaced", '還沒有同步碼': 'No code yet',
  };
  const syncLine = () => {
    if (syncNote) return syncNote;
    if (syncBusy) return L('連線中…', 'Connecting…');
    if (!syncState.on) return L('另一台有同步碼了？複製它，再按「貼上」（這台會換成那份進度）', 'Have a code already? Copy it, then press Paste (this PC takes that save)');
    if (syncState.status === 'offline') return L('連不上同步伺服器，等一下會再試', "Can't reach the sync server. Trying again later");
    if (syncState.status === 'newer') return L('另一台電腦的 Deskmates 比較新，先更新這一台', 'Your other computer runs a newer Deskmates. Update this one');
    if (syncState.status === 'full') return L('存檔太大，同步不了', 'The save is too big to sync');
    return L('同步中：每台的金幣、收藏、房子、角色都一樣', 'Syncing: coins, collection, room and characters match everywhere');
  };
  async function syncDo(what) {
    if (syncBusy && what !== 'leave') return;
    syncBusy = what !== 'copy' && what !== 'leave';
    syncNote = '';
    const r = await desk.invoke('sync:isle', what).catch((err) => ({ error: String(err) }));
    syncBusy = false;
    syncState = await desk.invoke('sync:state').catch(() => syncState);
    if (r?.error) syncNote = L(r.error, SYNC_EN[r.error] || r.error);
    else if (what === 'create') syncNote = L('同步碼複製好了：到另一台電腦貼上', 'Sync code copied: paste it on your other computer');
    else if (what === 'paste') syncNote = L('連上了，進度換成同步碼那一份', 'Connected: this PC now has that save');
    else if (what === 'copy') syncNote = L('同步碼複製好了。它是存檔的鑰匙，不要給別人', 'Sync code copied. It is the key to your save: keep it to yourself');
    else if (what === 'leave') syncNote = L('停止同步了，這台的進度留著', 'Stopped syncing. This PC keeps what it has');
  }
  desk.on('sync', (s) => { if (s) syncState = s; });
  desk.invoke('sync:state').then((s) => { if (s) syncState = s; layout(); }).catch(() => {});
  let settingsFile = 'deskmates.json'; // the save's name, from init; a click shows it in Explorer
  let version = '';
  let autostart = null; // 開機時啟動, asked of main at start and after the settings were shown
  const readAutostart = () => desk.invoke('autostart:get').then((on) => { autostart = !!on; layout(); }).catch(() => {});
  let hotkeyTaken = false; // another program has the card's shortcut: pressing it does nothing here
  const readHotkey = () => desk.invoke('hotkey:taken').then((on) => { hotkeyTaken = !!on; layout(); }).catch(() => {});
  // The section on show (Settings.swift SettingsSection): stays as it was the next time the card opens.
  let section = 'general';
  const SECTIONS = [
    ['general', 'sliders', '一般', 'General'],
    ['appearance', 'palette', '外觀與版面', 'Appearance'],
    ['performance', 'gauge', '效能', 'Performance'],
    ['connections', 'link', '連接與同步', 'Connections'],
    ['data', 'drive', '資料管理', 'Data'],
  ];

  // Settings.swift SettingsPage: the sections down the left, Quit under them; on the right the
  // section's name and Done, then its rows on a plate of their own (an icon and a name on the left,
  // the choices on the right), a line between each, and a note under some.
  function makeSettings(w) {
    const el = plate('settings', w);
    let key = '';
    let shown = false; // rendered since the card last closed
    // 恢復初始設定 (MaintenanceGuide.swift), in the box's place while it is asked: what to keep, then once more with
    // the choices written out and a box to tick. Folding the card away is Cancel. { save, wallpaper, settings: kept or
    // not, sure: on the second step, seen: ticked, busy, error }
    let resetPlan = null;
    const pill = (text, on, attrs) => `<div class="cap${on ? ' on' : ''}" ${attrs}>${text}</div>`;
    // A button that does something (not a choice): white words.
    const act = (text, attrs) => `<div class="act" ${attrs}>${text}</div>`;
    const row = (icon, zh, en, controls, tip) => `<div class="srow"${tip ? ` title="${esc(tip)}"` : ''}><div class="slab">${ic(icon)}<span>${L(zh, en)}</span></div><div class="sctl">${controls}</div></div>`;
    const note = (text, error) => `<div class="snote2${error ? ' err' : ''}">${esc(text)}</div>`;
    // A row of 房間流暢度 picks for one key of settings.island (data-fps="key:pick", '' the usual one).
    const fpsPills = (isl, key, usual, picks) => picks.map((p) => pill(p === '0' ? L('暫停', 'Pause') : p === 'max' ? L('最高', 'Max') : `${p} FPS`,
      (isl[key] ?? usual) === p, `data-fps="${key}:${p === usual ? '' : p}"`)).join('');
    const FPS_ALL = ['0', '30', '60', 'max'];
    const SEP = '<div class="ssep"></div>';
    // The hue pad's dot: where it was pressed, else where the saved colour sits.
    const padDot = () => {
      const hex = isHex(settings.island?.theme) ? settings.island.theme : null;
      const dot = el.querySelector('.hpad b');
      if (!dot) return;
      dot.classList.toggle('hidden', !hex && !themePreview);
      const cur = themePreview || hex;
      if (!cur) return;
      const at = padPlace(cur);
      dot.style.left = `clamp(7px, ${at.x * 100}%, calc(100% - 7px))`;
      dot.style.top = `clamp(7px, ${at.y * 100}%, calc(100% - 7px))`;
      dot.style.background = theme()[3];
    };
    const sections = {
      general(s, isl) {
        return row('globe', '語言', 'Language', pill(L('跟隨系統', 'System'), (s.language || 'system') === 'system', 'data-lang="system"') + pill('中文', s.language === 'zh', 'data-lang="zh"') + pill('English', s.language === 'en', 'data-lang="en"'))
          + SEP + row('people', '夥伴與房間', 'Mates and room', pill(L('顯示夥伴', 'Show mates'), isl.mates !== false, 'data-mates="1"') + pill(L('只用工具列', 'Bar only'), isl.mates === false, 'data-mates="0"'),
            isl.mates === false ? L('島邊、時鐘旁和圓球上都不放小人，也沒有夥伴頁和房間', 'No mates by the island, the clock or the ball; no mates page or room') : L('島邊走動的小人、夥伴頁和房間', 'Mates by the island, the mates page and the room'))
          // Windows: the island folds into a ball you can put anywhere, or stays a bar at the top.
          + (windowsPlatform ? SEP + row('capsule', '收合時', 'When closed', pill(L('圓球，隨處擺放', 'A ball, anywhere'), isl.launcher !== 'edge', 'data-launcher="orb"') + pill(L('螢幕上緣', 'Screen edge'), isl.launcher === 'edge', 'data-launcher="edge"')) : '')
          + SEP + (orbMode
            ? row('capsule', '展開圓球', 'Open the ball', pill(L('滑入', 'Hover'), isl.orbTrigger !== 'click', 'data-trigger="hover"') + pill(L('點一下', 'Click'), isl.orbTrigger === 'click', 'data-trigger="click"'), L('按住圓球即可拖曳到其他位置。', 'Click and drag the ball to move it.'))
            : row('display', '動態島位置', 'Island display', pill(L('主螢幕', 'Main'), isl.islandScreen !== 'mouse', 'data-screen=""') + pill(L('跟著滑鼠', 'Follow pointer'), isl.islandScreen === 'mouse', 'data-screen="mouse"')))
          + SEP + row('command', '展開卡片', 'Open the card', pill(recording ? L('按下新的組合鍵…', 'Press a shortcut…') : (isl.hotkey ?? 'ctrl+alt+space') ? prettyKey(isl.hotkey ?? 'ctrl+alt+space') : L('設定快捷鍵', 'Set shortcut'), recording, 'data-rec="1"')
            + ((isl.hotkey ?? 'x') ? pill(L('關閉快捷鍵', 'Disable'), false, 'data-keyoff="1"') : ''))
          + (hotkeyTaken && !recording ? note(L('這組鍵被別的程式用走了，按了沒有反應。點它換一組', 'Another program uses this shortcut, so it does nothing here. Click it to pick another'), true) : '')
          + (windowsPlatform && autostart !== null ? SEP + row('laptop', '開機時啟動', 'Open at login', pill(L('開啟', 'On'), autostart, 'data-auto="1"') + pill(L('關閉', 'Off'), !autostart, 'data-auto="0"')) : '');
      },
      appearance(s, isl) {
        const custom = isHex(themePreview || isl.theme);
        return row('layers', '卡片與分頁', 'Cards and tabs', act(L('編輯版面', 'Edit layout'), 'data-edit="1"'), L('也可以長按卡片上任何一塊', 'Or long-press anything on the card'))
          // The bar at the top of the screen: an island, or flush with the edge like a notch.
          + (!orbMode ? SEP + row('capsule', windowsPlatform ? '上緣的樣子' : '沒有瀏海的螢幕', windowsPlatform ? 'At the screen edge' : 'Displays without a notch', pill(L('動態島', 'Island'), isl.islandStyle !== 'notch', 'data-style=""') + pill(L('瀏海', 'Notch'), isl.islandStyle === 'notch', 'data-style="notch"')) : '')
          // A busy wallpaper: a darker veil over the glass makes the words easier to read.
          + SEP + row('contrast', '卡片背景', 'Card background', pill(L('清透', 'Clear'), !isl.cardBack, 'data-back=""') + pill(L('霧面', 'Frosted'), isl.cardBack === 'frost', 'data-back="frost"') + pill(L('深色', 'Dark'), isl.cardBack === 'dark', 'data-back="dark"'))
          + SEP + row('palette', '主題色', 'Theme color', THEMES.map((t) => `<div class="swatch${!custom && t[0] === theme()[0] ? ' on' : ''}" data-theme="${t[0]}" title="${L(t[1], t[2])}"><i style="background:${t[3]}"></i></div>`).join(''))
          // Your own: left and right the colour, up and down how strong.
          + row('eyedropper', '自訂顏色', 'Custom color', `<div class="hpad${custom ? ' on' : ''}" title="${L('左右選顏色，上下選濃淡', 'Left and right for the colour, up and down for how strong')}"><b class="hidden"></b></div>`);
      },
      // The room's frames a second: usually, and on battery, with an app full screen, away (room.js fps; the
      // Mac's SettingsPage.performance). Smooth for a room watched on a second screen, easy on a laptop or a game.
      performance(s, isl) {
        if (isl.mates === false) return note(L('只用工具列時沒有房間。', 'There is no room with the bar only.'));
        return row('gauge', '房間流暢度', 'Room frame rate', fpsPills(isl, 'roomFps', '60', ['30', '60', 'max']))
          + note(L('平常用這個；抓角色、蓋房子時一律跟螢幕一樣快。', 'Used most of the time. Carrying a mate or building always runs as fast as the display.'))
          + SEP + row('battery50', '用電池時', 'On battery', fpsPills(isl, 'roomFpsBattery', '30', FPS_ALL))
          + SEP + row('fullscreen', '有 App 全螢幕時', 'An app is full screen', fpsPills(isl, 'roomFpsFull', '60', FPS_ALL))
          + note(L('例如在另一個螢幕玩遊戲、看影片，或終端機開全螢幕。', 'Like a game, a video or a full-screen terminal on another display.'))
          + SEP + row('zzz', '離開電腦 5 分鐘', 'Away for 5 minutes', fpsPills(isl, 'roomFpsAway', '30', FPS_ALL))
          + note(L('同時符合好幾種情況時用最低的那個。選暫停時，滑鼠移到房間上會先用 30 動。',
            'When more than one applies, the lowest wins. Paused, the room still moves at 30 with the pointer on it.'));
      },
      connections() {
        return row('sparkle', '顯示 AI 工作狀態', 'AI activity', pill('Claude Code', hookOn, 'data-hook="1"') + pill('Codex', agentsOn.codex, 'data-agent="codex"') + pill('Antigravity', agentsOn.agy, 'data-agent="agy"'))
          + note(hookError || agentNote || L('點選要連接的工具，再點一次就能中斷連接。', 'Click a tool to connect or disconnect it.'), !!hookError)
          + (syncState.available
            ? SEP + row('sync', '跨電腦同步', 'Sync across computers', syncState.on
              ? act(L('複製同步碼', 'Copy code'), `data-sync="copy"${syncBusy ? ' data-off="1"' : ''}`) + act(L('停止同步', 'Stop syncing'), 'data-sync="leave"')
              : act(L('產生同步碼', 'Create code'), `data-sync="create"${syncBusy ? ' data-off="1"' : ''}`) + act(L('貼上同步碼', 'Paste code'), `data-sync="paste"${syncBusy ? ' data-off="1"' : ''}`))
              + note(syncLine())
            : '');
      },
      data(s) {
        // Developer test (settings.devTools in the settings file): a bug or a parcel right now.
        return (s.devTools === true ? row('sparkle', '開發者測試', 'Developer test', act(L('來一隻蟲', 'Send a bug'), 'data-fxtest="bug"') + act(L('送個包裹', 'Send a parcel'), 'data-fxtest="chest"')) + SEP : '')
          + ((r) => (r ? r + SEP : ''))(told.row(row, act, pill))
          + row('folder', '在檔案總管顯示', 'Show in File Explorer', act(esc(settingsFile), 'data-reveal="1"'))
          + (windowsPlatform ? SEP + row('restart', '恢復初始設定', 'Reset Deskmates', act(L('選擇保留項目', 'Choose what to keep'), 'data-reset="ask"'))
            + note(L('下一步可選擇保留存檔和桌布。雲端存檔不受影響。', 'Choose what to keep before confirming. Cloud saves are unaffected.'))
            + SEP + row('trash', '解除安裝', 'Uninstall', act(L('打開「應用程式」設定', 'Open Apps settings'), 'data-uninstall="1"'))
            + note(L('在清單裡找到 Deskmates 再按解除安裝。AI 連接會一起移除；存檔會留著，重新安裝後接著玩。', 'Find Deskmates in the list and uninstall it. The AI connections go with it; your save stays for when you come back.')) : '');
      },
    };
    const RESET = [['save', 'people', '角色、房間與遊戲進度', 'Characters, room and progress'], ['wallpaper', 'photo', '桌布與輪播設定', 'Wallpapers and rotation'], ['settings', 'sliders', '個人設定與版面', 'Preferences and layout']];
    const resetHead = (p) => `<span class="sname">${p.sure ? L('確認變更', 'Review changes') : L('要保留哪些資料？', 'What do you want to keep?')}</span><span class="sp"></span>`
      + (p.sure ? act(L('上一步', 'Back'), `data-reset="back"${p.busy ? ' data-off="1"' : ''}`) + `<div class="act stop" data-reset="go"${p.seen && !p.busy ? '' : ' data-off="1"'}>${L('重設並重新啟動', 'Reset and restart')}</div>`
        : act(L('取消', 'Cancel'), 'data-reset="cancel"') + `<div class="act pri" data-reset="next">${L('下一步', 'Continue')}</div>`);
    const resetBody = (p) => RESET.map(([k, icon, zh, en]) => row(icon, zh, en, p.sure
      ? `<span class="skeep${p[k] ? ' on' : ''}">${p[k] ? L('保留', 'Keep') : L('移除', 'Remove')}</span>`
      : pill(L('保留', 'Keep'), p[k], `data-keep="${k}:1"`) + pill(L('移除', 'Remove'), !p[k], `data-keep="${k}:"`))).join(SEP) + SEP
      + (p.sure ? `<div class="srow stick" data-reset="seen"><div class="slab"><i class="${p.seen ? 'on' : ''}">${p.seen ? ic('check') : ''}</i><span>${L('我已確認要保留和移除的項目', 'I reviewed what to keep and remove')}</span></div></div>` : '<div class="sgap"></div>')
      + (p.error ? note(p.error, true) : '')
      + note(p.sure ? L('未保留的檔案和現在存檔的副本會移到資源回收筒。同步和 AI 連接會中斷，快取會清除，然後 Deskmates 重新啟動。',
        'Unselected files and a copy of your save go to the Recycle Bin. Sync and AI connections stop, caches are cleared, and Deskmates restarts.')
        : L('只影響這台電腦，雲端存檔會保留。同步和 AI 連接會中斷。未保留的檔案會移到資源回收筒。', 'Only this PC is affected. Cloud saves stay intact. Sync and AI connections will stop. Unselected files will move to the Recycle Bin.')
        + (p.wallpaper ? '' : L('桌布會換回你原本的。', ' Your own wallpaper comes back.')));
    function stepReset(what) {
      if (what === 'ask') resetPlan = { save: true, wallpaper: true, settings: false };
      else if (what === 'cancel') resetPlan = null;
      else if (what === 'next') resetPlan.sure = true;
      else if (what === 'back') resetPlan = { ...resetPlan, sure: false, seen: false, error: '' };
      else if (what === 'seen') resetPlan.seen = !resetPlan.seen;
      else if (what === 'go') {
        const plan = resetPlan;
        Object.assign(plan, { busy: true, error: '' });
        // Done, Deskmates closes and opens again: an answer only matters when it is what went wrong.
        const { save, wallpaper, settings: own } = plan;
        desk.invoke('app:reset', { save, wallpaper, settings: own }).catch((err) => ({ error: String(err) })).then((r) => {
          if (!r?.error) return;
          Object.assign(plan, { busy: false, error: r.error });
          key = '';
          layout();
        });
      }
    }
    function render() {
      const s = settings;
      const isl = s.island || {};
      const name = SECTIONS.find((x) => x[0] === section);
      el.innerHTML = '<div class="snav">'
        + SECTIONS.map(([id, icon, zh, en]) => `<div class="sitem${id === section ? ' on' : ''}" data-sec="${id}">${ic(icon)}<span>${L(zh, en)}</span></div>`).join('')
        + `<div class="sp"></div><div class="sitem quit" data-quit="1">${ic('power')}<span>${L('結束 Deskmates', 'Quit Deskmates')}</span></div></div>`
        + '<div class="sdiv"></div><div class="smain">'
        + `<div class="shead">${resetPlan ? resetHead(resetPlan) : `<span class="sname">${L(name[2], name[3])}</span>${section === 'data' && version ? `<span class="sver">Deskmates ${esc(version)}</span>` : ''}<span class="sp"></span><div class="act pri" data-done="1">${L('完成', 'Done')}</div>`}</div>`
        + `<div class="sbox">${resetPlan ? resetBody(resetPlan) : sections[section](s, isl)}</div></div>`;
      padDot();
    }
    // Dragging on the pad: the look follows at once; letting go saves it.
    el.addEventListener('pointerdown', (e) => {
      const pad = e.target.closest('.hpad');
      if (!pad || e.button !== 0) return;
      e.preventDefault();
      pad.setPointerCapture(e.pointerId);
      const at = (ev) => {
        const r = pad.getBoundingClientRect();
        const x = Math.min(1, Math.max(0, (ev.clientX - r.left) / Math.max(1, r.width)));
        const y = Math.min(1, Math.max(0, (ev.clientY - r.top) / Math.max(1, r.height)));
        const hex = padColor(x, y);
        padPressed = { hex, x, y };
        themePreview = hex;
        applyLook();
        el.querySelectorAll('.swatch').forEach((s) => s.classList.remove('on'));
        pad.classList.add('on');
        padDot();
        return hex;
      };
      at(e);
      const move = (ev) => at(ev);
      const up = (ev) => {
        pad.removeEventListener('pointermove', move);
        pad.removeEventListener('pointerup', up);
        pad.removeEventListener('pointercancel', up);
        const hex = at(ev);
        setIsland({ theme: hex }).finally(() => { themePreview = null; });
      };
      pad.addEventListener('pointermove', move);
      pad.addEventListener('pointerup', up);
      pad.addEventListener('pointercancel', up);
    });
    el.addEventListener('click', async (e) => {
      const t = e.target.closest('[data-sec],[data-quit],[data-trigger],[data-launcher],[data-hook],[data-agent],[data-theme],[data-lang],[data-style],[data-screen],[data-rec],[data-keyoff],[data-auto],[data-done],[data-edit],[data-reveal],[data-fxtest],[data-uninstall],[data-sync],[data-mates],[data-back],[data-fps],[data-reset],[data-keep],[data-up]');
      if (!t || t.dataset.off) return;
      const d = t.dataset;
      if (d.rec) { recording = !recording; key = ''; return; }
      recording = false;
      if (d.sec) { section = d.sec; resetPlan = null; }
      else if (d.quit) desk.invoke('app:quit');
      else if (d.mates) setIsland({ mates: d.mates === '1' });
      else if (d.launcher) setIsland({ launcher: d.launcher });
      else if (d.trigger) setIsland({ orbTrigger: d.trigger });
      else if (d.hook) await flipHook();
      else if (d.agent) await flipAgent(d.agent);
      else if (d.theme) setIsland({ theme: d.theme === 'amber' ? null : d.theme });
      else if (d.screen !== undefined) setIsland({ islandScreen: d.screen || null });
      else if (d.lang) desk.invoke('settings:set', { language: d.lang });
      else if (d.style !== undefined) setIsland({ islandStyle: d.style || null });
      else if (d.back !== undefined) setIsland({ cardBack: d.back || null });
      else if (d.fps) {
        const [k, v] = d.fps.split(':');
        setIsland({ [k]: v || null });
      }
      else if (d.keyoff) { setIsland({ hotkey: '' }); readHotkey(); }
      else if (d.auto) autostart = await desk.invoke('autostart:set', d.auto === '1').then(() => desk.invoke('autostart:get')).catch(() => autostart);
      else if (d.reveal) desk.invoke('settings:reveal');
      else if (d.up) desk.send('update', d.up);
      else if (d.fxtest) desk.invoke('fx:test', d.fxtest);
      else if (d.uninstall) { desk.invoke('app:uninstall'); sticky = false; setOpen(false); }
      else if (d.reset) stepReset(d.reset);
      else if (d.keep) {
        const [k, v] = d.keep.split(':');
        resetPlan[k] = !!v;
      }
      else if (d.sync) syncDo(d.sync).then(() => { key = ''; layout(); });
      else if (d.edit) editLayout();
      else if (d.done) { sticky = false; message = null; setOpen(false); }
      key = '';
      layout();
    });
    return {
      el,
      update() {
        if (themePreview) return; // dragging on the pad: don't rebuild under the pointer
        const k = [section, told.state(), JSON.stringify(settings.island), orbMode, settings.language, recording, hotkeyTaken, autostart, hookOn, hookError, JSON.stringify(agentsOn), agentNote, settingsFile, lang(), JSON.stringify(syncState), syncNote, syncBusy, JSON.stringify(resetPlan)].join('|');
        if (k === key) return;
        key = k;
        shown = true;
        render();
      },
      reset() {
        recording = false; syncNote = ''; key = '';
        if (!resetPlan?.busy) resetPlan = null; // (being done: what went wrong is there when it opens again)
        // Read again after the page was up (it may have been switched in Windows' own settings since).
        if (windowsPlatform && shown) readAutostart();
        if (shown) readHotkey();
        shown = false;
      },
    };
  }
  // 編輯版面 (Layout.swift): see the layout editor below.
  function editLayout() { if (typeof startEdit === 'function') startEdit(); }

  // ---- Editing the layout (Layout.swift) --------------------------------------------
  // Like a phone's home screen: long-press a tab or an element (0.45 s) and everything wiggles, with
  // a red cross top-left to take it off, and it can be dragged at once. While something is in the hand the
  // card is already as it would be after letting go (layout.js Lift): an element makes room for itself on
  // this page, turns to another after a rest on its tab, becomes a page of its own between two tabs, comes
  // off below the page; a page, by its tab, goes into another, or changes places between two. Saved on
  // letting go, as settings.island.layout ([[element, ...], ...]). What isn't placed waits in a shelf
  // below; 完成 ends it.

  const SHELF = { gap: 10, h: 34 };
  let editing = false;
  let reelHold = false; // the recorded tour keeps the card open while it edits
  let note = ''; // the shelf's reminder (no room there)
  let drag = null; // what is pressed: { kind: 'e' | 't' | 's', name, el, x0, y0 }
  let hand = null; // picked up: a layout.js Lift, from the press moving to the release
  let press = null; // a long-press in progress
  let swallow = null; // the click catcher for the release of that long-press
  let draggedAt = 0; // when the last drag was let go
  const editLayer = document.createElement('div');
  editLayer.className = 'editlayer';
  const shelf = document.createElement('div');
  shelf.className = 'shelf hidden';
  document.querySelector('.content').append(editLayer, shelf);

  const need = (items) => items.reduce((s, e) => s + (MIN[e] || 250), 0) + CARD.gap * Math.max(0, items.length - 1);
  // Whether they go on one page (those not to be seen now too: they may be back).
  const fits = (items) => need(items) <= Math.min(CARD.width, maxHalf() * 2) - CARD.pad * 2;
  const curPage = () => pagesNow().find((p) => p.id === page);
  const offShelf = () => Object.keys(INFO).filter((e) => available(e) && !pagesNow().some((p) => p.items.includes(e)));
  // Already built from this: the settings coming back with it do not build the card again (that would cut
  // short what is moving on it).
  function keepLayout(pages) {
    pagesModel = pages;
    layoutKey = JSON.stringify(pagesModel.map((p) => p.items));
    setIsland({ layout: pagesModel.map((p) => p.items) });
  }
  // The pages become `pages`, seen happening when the card is open (relay). go: the page to show after
  // it. still: at once, nothing moving. ms: how long it takes.
  function saveLayout(pages, { go: to = null, still = false, ms } = {}) {
    const next = pages.filter((p) => p.items.length);
    const set = () => {
      keepLayout(next);
      if (to != null && pagesModel.some((p) => p.id === to)) page = to;
      build(true);
      drawEdit();
    };
    if (still || !open || !document.startViewTransition) {
      set();
      return;
    }
    // What is shown now and will still be shown: on the page shown after it.
    const shown = (next.find((p) => p.id === to) || next.find((p) => p.id === page) || next[0])?.items || [];
    relay(set, { ms, stay: [...bodyEl.querySelectorAll('.page.on > [data-e]')].map((el) => el.dataset.e).filter((e) => shown.includes(e)) });
  }

  function startEdit() {
    if (editing) return;
    if (page === 'settings' || page === 'mates' || page === 'route') go(pagesNow()[0]?.id || 'settings');
    note = '';
    sticky = true;
    entered = true;
    setOpen(true);
    glide(() => {
      editing = true;
      shell.classList.add('editing');
      build(true); // (music has a place while editing, playing or not)
      drawEdit();
    });
  }
  function endEdit() {
    if (!editing) return;
    if (hand) putDown(); // folded away halfway: put down where it is seen to be
    dropGhost();
    drag = null;
    note = '';
    glide(() => {
      editing = false;
      shell.classList.remove('editing');
      build(true);
      drawEdit();
    });
  }

  // A change of what the card holds, seen happening, nothing switched at once: an element taken off, put
  // back, the pages rearranged by the recorded tour, music starting (a view transition:
  // what has the same name before and after glides from where and how big it was to where and how big
  // it is, the old look fading into the new one). While something is in the hand it is glide() instead
  // (below), which can be sent another way halfway. Named: the card, every tab and what is in it, every
  // element of the page and, in the ones that stay, each thing in them (the clock's mate, its time
  // and its date, the pomodoro's ring and its button...), so an element laying itself out again for
  // its new width is seen doing it. The plate of one that stays is drawn as a plain box getting wider
  // or narrower (a picture of it stretched would bend its corners and fade through a darker moment).
  // One that goes flies into where it went, shrinking into it: the tab of the page it is on now, else
  // its chip on the shelf under the card. One that comes flies out of where it was and grows into its
  // place: that page's tab, its chip on the shelf. One change still under way when the next starts is
  // finished at once.
  // What is named in an element that has more than one layout (the same thing has the same name in
  // each); in the others, what is directly in it.
  const MOVE_IN = {
    clock: ['canvas', '.time', '.date', '.msg', '.countdown'],
    battery: ['.ring', 'small', '.dev-name'],
    pomodoro: ['.pring', '.go', '.quiet.corner', '.quiet:not(.corner)', '.opt', '.today'],
    shot: ['.shot-head .t', '.shot-delay', '.shot-tile', '.shot-tile > svg', '.shot-tile > span', '.shot-rec'],
  };
  // Text named by itself is as wide as what it says, not as its row (else the picture of it is
  // squeezed to the new row's width and the letters do not stay on each other).
  const MOVE_HUG = '.time, .date';
  const MOVE_MS = 460;
  let moving = null;
  // While a change is on its way the tabs, the pages and the shelf are not drawn again by anything
  // else: what is named would be thrown away for new ones with no name, and jump. (From the names
  // given to the picture taken of them, a frame; then from the change made to the end of it.)
  let relayWait = false;
  // apply: makes the change. stay: the elements shown now that will still be shown after it (what is
  // in them is named).
  function relay(apply, { stay = [], ms = MOVE_MS } = {}) {
    relayEnd();
    const pageEl = () => bodyEl.querySelector('.page.on');
    const EASE = 'cubic-bezier(0.65, 0, 0.35, 1)';
    const GO = Math.round(ms * 0.62), COME = Math.round(ms * 0.68), LATE = ms - COME;
    const ident = (s) => String(s).replace(/[^a-zA-Z0-9_-]/g, '_');
    const tabRect = (id) => tabsEl.querySelector(`.tab[data-p="${id}"]`)?.getBoundingClientRect() || null;
    const chipRect = (e) => (editing ? shelf.querySelector(`.chip-off[data-s="${e}"]`)?.getBoundingClientRect() : null) || null;
    const named = [];
    const hugged = [];
    const unname = () => {
      for (const el of named) el.style.viewTransitionName = '';
      for (const el of hugged) el.style.justifySelf = '';
      named.length = 0;
      hugged.length = 0;
    };
    // Names what is on the card now. `inside(e)`: whether the things in element e are named too.
    const mark = (inside) => {
      const names = new Set();
      const put = (el, n) => {
        if (names.has(n)) return;
        names.add(n);
        el.style.viewTransitionName = n;
        named.push(el);
      };
      put(shell, 'isle-shell');
      for (const t of tabsEl.querySelectorAll('.tab')) {
        const id = ident(t.dataset.p || (t.dataset.room ? 'room' : 'plus'));
        put(t, `tab-${id}`);
        const pg = !t.dataset.room && PAGES.find((p) => p.id === t.dataset.p);
        const icons = pg ? tabIcons(pg) : [];
        [...t.children].forEach((c, i) => put(c, `tabi-${id}-${ident(i < icons.length ? icons[i] : c.className || i)}`));
      }
      // The shelf under the card: a chip making room for another slides over, not fades from one place to the other.
      if (editing) for (const c of shelf.children) put(c, c.dataset.s ? `chip-${ident(c.dataset.s)}` : `shelf-${ident(c.classList[0] || c.tagName)}`);
      const map = new Map();
      pageEl()?.querySelectorAll(':scope > [data-e]').forEach((el) => map.set(el.dataset.e, { el, r: el.getBoundingClientRect(), k: el.offsetWidth ? el.getBoundingClientRect().width / el.offsetWidth : 1 }));
      for (const [e, w] of map) {
        const id = ident(e);
        put(w.el, `el-${id}`);
        if (!inside(e)) continue;
        // All it shows is named: its plate can be drawn as a box.
        w.box = !!MOVE_IN[e] || [...w.el.childNodes].every((n) => n.nodeType === 1 || !n.textContent.trim());
        if (MOVE_IN[e]) {
          MOVE_IN[e].forEach((sel, i) => w.el.querySelectorAll(sel).forEach((c, j) => {
            if (c.matches(MOVE_HUG)) { c.style.justifySelf = 'start'; hugged.push(c); }
            put(c, `el-${id}-p${i}${j ? `-${j}` : ''}`);
          }));
          continue;
        }
        const seen = {};
        for (const c of w.el.children) {
          const k = ident(c.classList[0] || c.tagName.toLowerCase());
          seen[k] = (seen[k] || 0) + 1;
          put(c, `el-${id}-${k}${seen[k] > 1 ? seen[k] : ''}`);
        }
      }
      return { map, names };
    };
    // Nothing wiggles on the way, and the crosses wait.
    shell.classList.add('moving');
    relayWait = true;
    const wasPage = page;
    const wasPages = pagesModel;
    const before = mark((e) => stay.includes(e));
    // The tabs and the shelf's chips as they are now (before the change takes them away).
    const wasTabs = new Map([...tabsEl.querySelectorAll('.tab[data-p]')].map((t) => [t.dataset.p, t.getBoundingClientRect()]));
    const wasChips = new Map(editing ? [...shelf.querySelectorAll('.chip-off')].map((c) => [c.dataset.s, c.getBoundingClientRect()]) : []);
    const style = document.createElement('style');
    const anims = [];
    const goes = new Map(); // element -> { r: the rect it flies into, tab: the page whose tab that is }
    const comes = new Map(); // element -> the same, for what it flies out of
    let after = null;
    let stilled = [];
    const vt = document.startViewTransition(() => {
      unname();
      // (Ended before its change was made, by the next one: made all the same, and nothing else.)
      const waited = relayWait;
      relayWait = false;
      me.made = true;
      if (me.over) { apply(); relayWait = waited; return; }
      // The card takes its new width at once: the transition is what shows it getting there.
      shell.classList.add('snap');
      apply();
      tabsKey = '';
      drawTabs();
      stilled = [...bodyEl.querySelectorAll('.page')];
      for (const p of stilled) p.style.transition = 'none';
      // What the new ones show (the time, the button) is there before they are named, not a frame later.
      const now = Date.now();
      for (const p of parts) if (p.page === page) p.update(now);
      after = mark((e) => before.map.has(e));
      relayWait = true;
      const here = String(page);
      for (const e of before.map.keys()) {
        if (after.map.has(e)) continue;
        const to = pagesModel.find((p) => String(p.id) !== here && p.items.includes(e));
        const tab = to && tabRect(to.id) ? String(to.id) : null;
        const chip = tab == null ? chipRect(e) : null;
        goes.set(e, tab != null ? { r: tabRect(tab), tab } : chip ? { r: chip } : { r: tabRect(here), tab: here });
      }
      for (const e of after.map.keys()) {
        if (before.map.has(e)) continue;
        const was = wasPages.find((p) => String(p.id) !== String(wasPage) && p.items.includes(e));
        const tab = was && wasTabs.has(String(was.id)) ? String(was.id) : null;
        const chip = tab == null ? wasChips.get(e) : null;
        comes.set(e, chip ? { r: chip } : tab != null ? { r: wasTabs.get(tab), tab } : { r: wasTabs.get(here) || null, tab: here });
      }
      const css = [
        // A click on the way lands on what is under it (the next cross), not on the pictures.
        '::view-transition { pointer-events: none; }',
        `::view-transition-group(*) { animation-duration: ${ms}ms; animation-timing-function: ${EASE}; }`,
        // The old and the new picture of a thing are both exactly as big as it is on the way (not as
        // tall as their own shape makes them: one made wider would hang out under the card).
        `::view-transition-old(*), ::view-transition-new(*) { animation-duration: ${ms}ms; animation-timing-function: ease-in-out; height: 100%; object-fit: fill; }`,
        // The shelf's line of words (whole, or cut short where the chips leave it less room): its
        // letters keep their size, and the old saying is gone before the new one comes (one over the
        // other would be the same words twice, a little apart).
        '::view-transition-old(shelf-shelf-tip), ::view-transition-new(shelf-shelf-tip) { object-fit: none; object-position: 0 50%; }',
        `::view-transition-old(shelf-shelf-tip) { animation-duration: ${Math.round(ms * 0.3)}ms; }`,
        `::view-transition-new(shelf-shelf-tip) { animation-duration: ${Math.round(ms * 0.4)}ms; animation-delay: ${Math.round(ms * 0.6)}ms; animation-fill-mode: both; }`,
        // Everything else (the mates by the island, the desktop) is as it is, live.
        '::view-transition-old(root) { display: none; }',
        '::view-transition-new(root) { animation: none; opacity: 1; mix-blend-mode: normal; }',
      ];
      for (const e of goes.keys()) css.push(`::view-transition-group(el-${ident(e)}) { transform-origin: 0 0; z-index: 3; }`, `::view-transition-old(el-${ident(e)}) { animation: none; opacity: 1; }`);
      for (const e of comes.keys()) css.push(`::view-transition-group(el-${ident(e)}) { transform-origin: 0 0; z-index: 2; }`, `::view-transition-new(el-${ident(e)}) { animation: none; opacity: 1; }`);
      // The plate of one that stays: a box, the same all the way.
      for (const [e, w] of after.map) {
        const was = before.map.get(e);
        if (!was?.box || !w.box) continue;
        const cs = getComputedStyle(w.el);
        css.push(`::view-transition-group(el-${ident(e)}) { background: ${cs.backgroundColor}; border-radius: ${cs.borderRadius}; box-shadow: ${cs.boxShadow}; }`,
          `::view-transition-image-pair(el-${ident(e)}) { display: none; }`);
      }
      // In an element that stays: what it no longer has goes early, what it has new comes late.
      for (const n of before.names) if (!after.names.has(n) && /^(el-.+-|tabi-|chip-)/.test(n)) css.push(`::view-transition-old(${n}) { animation-duration: ${Math.round(ms * 0.35)}ms; }`);
      for (const n of after.names) if (!before.names.has(n) && /^(el-.+-|tabi-|chip-)/.test(n)) css.push(`::view-transition-new(${n}) { animation-duration: ${Math.round(ms * 0.45)}ms; animation-delay: ${Math.round(ms * 0.55)}ms; animation-fill-mode: both; }`);
      style.textContent = css.join('\n');
      document.head.append(style);
    });
    const root = document.documentElement;
    const run = (name, frames, opts) => anims.push(root.animate(frames, { pseudoElement: name, ...opts }));
    // The tab an element went into or came out of gives a little hop.
    const hop = (id, delay) => {
      if (id == null) return;
      for (const n of after.names) {
        if (n !== `tab-${ident(id)}` && !n.startsWith(`tabi-${ident(id)}-`)) continue;
        run(`::view-transition-image-pair(${n})`, [{ scale: 1 }, { scale: 1.24, offset: 0.35 }, { scale: 1 }], { duration: Math.min(400, Math.round(ms * 0.6)), delay, easing: 'cubic-bezier(0.3, 1.6, 0.5, 1)' });
      }
    };
    // From rect r to fit in t (middle on middle, as wide as it): where its top left is, how small.
    // Nowhere to fit: a little smaller, in place.
    const into = (r, t) => {
      if (!t || !t.width) return { x: r.left + r.width * 0.1, y: r.top + r.height * 0.1, k: 0.8 };
      const k = Math.max(0.08, Math.min(1, t.width / r.width));
      return { x: t.left + t.width / 2 - (r.width * k) / 2, y: t.top + t.height / 2 - (r.height * k) / 2, k };
    };
    const at = (x, y, k) => `translate(${x.toFixed(1)}px, ${y.toFixed(1)}px) scale(${k.toFixed(3)})`;
    vt.ready.then(() => {
      if (me.over) return;
      for (const [e, t] of goes) {
        const { r, k } = before.map.get(e);
        const to = into(r, t.r);
        run(`::view-transition-group(el-${ident(e)})`, [{ transform: at(r.left, r.top, k), opacity: 1 }, { opacity: 1, offset: 0.6 }, { transform: at(to.x, to.y, to.k), opacity: 0 }],
          { duration: GO, easing: EASE, fill: 'both' });
        hop(t.tab, Math.round(GO * 0.8));
      }
      for (const [e, t] of comes) {
        const w = after.map.get(e);
        const start = into(w.r, t.r);
        run(`::view-transition-group(el-${ident(e)})`, [{ transform: at(start.x, start.y, start.k), opacity: 0 }, { opacity: 1, offset: 0.4 }, { transform: at(w.r.left, w.r.top, 1), opacity: 1 }],
          { duration: COME, delay: LATE, easing: EASE, fill: 'both' });
        hop(t.tab, Math.max(0, LATE - 120));
      }
    }).catch(() => {});
    // Over: nothing of it is left on the card (an animation left on a name would hold the next thing
    // of that name where this one ended).
    const me = {
      vt,
      made: false, // the change itself (a frame after it is asked for)
      over: false,
      done() {
        if (me.over) return;
        me.over = true;
        for (const a of anims) a.cancel();
        style.remove();
        unname();
        shell.classList.remove('snap', 'moving');
        for (const p of stilled) p.style.transition = '';
        if (moving !== me) return;
        // What waited for it.
        moving = null;
        relayWait = false;
        drawTabs();
        if (editing) drawEdit();
      },
    };
    moving = me;
    vt.finished.catch(() => {}).then(() => me.done());
  }
  // One still under way: at its end, now.
  function relayEnd() {
    const m = moving;
    m?.vt.skipTransition();
    m?.done();
  }
  // The recorded tour: this page's elements become `items` (2 beats apart, about 1 s: each change in 0.88 s).
  function morph(items, ms = 880) {
    const cur = curPage();
    if (!cur) return false;
    saveLayout(pagesModel.map((p) => (p.id === cur.id ? { ...p, items: [...items] } : p)), { ms });
    return true;
  }

  // ---- What moves while something is in the hand (and the tabs, always) ----
  // Everything slides from where it is drawn now, halfway to somewhere else too, to where the change puts it:
  // the elements shown, the tabs, the shelf's chips. Laid out at its new place at once and moved back by
  // `translate`; as it gets wider or narrower the margin after it makes up for it, so what is beside it is
  // laid out where it will be all along.
  const GLIDE = { duration: 320, easing: 'cubic-bezier(0.3, 0.9, 0.3, 1)' };
  const gliding = new WeakMap(); // element -> { run: its Animation, to: { x, w } }
  const tiles = () => new Map([
    ...[...bodyEl.querySelectorAll('.page.on > [data-e]')].map((el) => [`e.${el.dataset.e}`, el]),
    ...[...tabsEl.querySelectorAll('.row > *')].map((el) => [`t.${el.dataset.k}`, el]),
    ...[...shelf.querySelectorAll('[data-s]')].map((el) => [`s.${el.dataset.s}`, el]),
  ]);
  // Where it is drawn, in its row (without the wiggle: that is `transform`).
  const drawnAt = (el) => {
    const s = getComputedStyle(el);
    return { x: el.offsetLeft + (parseFloat(s.translate) || 0), w: parseFloat(s.width) || 0 };
  };
  // Where it is laid out, on the page: { left, top, width, height }.
  function boxOf(el) {
    const r = el.closest('.body, .tabs, .shelf').getBoundingClientRect();
    const { x, w } = gliding.get(el)?.to || drawnAt(el);
    return { left: r.left + x, top: r.top + el.offsetTop, width: w, height: el.offsetHeight };
  }
  // What goes fades here, under the rest.
  const going = document.createElement('div');
  going.className = 'going';
  tabsEl.before(going);
  function fadeOut(el, r, ms) {
    const o = going.getBoundingClientRect();
    Object.assign(el.style, { position: 'absolute', margin: 0, left: `${r.left - o.left}px`, top: `${r.top - o.top}px`, width: `${r.width}px`, height: `${r.height}px` });
    going.append(el);
    el.animate([{}, { opacity: 0 }], { duration: ms, easing: 'ease-out', fill: 'forwards' }).finished.catch(() => {}).then(() => el.remove());
  }
  // An element as it looks now, to be shown somewhere else for a moment.
  function copyOf(el) {
    const copy = el.cloneNode(true);
    const to = [copy, ...copy.querySelectorAll('*')];
    [el, ...el.querySelectorAll('*')].forEach((a, i) => {
      if (a.tagName === 'CANVAS' && a.width && a.height) to[i].getContext('2d').drawImage(a, 0, 0);
      if (a.scrollLeft || a.scrollTop) requestAnimationFrame(() => to[i].scrollTo(a.scrollLeft, a.scrollTop));
    });
    return copy;
  }
  // turning: `change` shows another page. That one comes up whole, laid out as it will be; this one goes as it was.
  let inGlide = false;
  function glide(change, turning = false) {
    if (!open || inGlide) { change(); return; } // (part of a bigger change: that one has it)
    const was = new Map([...tiles()].map(([k, el]) => [k, { el, ...drawnAt(el), box: k[0] === 's' ? null : boxOf(el) }]));
    const old = turning && bodyEl.querySelector('.page.on');
    if (old) {
      const r = bodyEl.getBoundingClientRect();
      const copy = copyOf(old);
      copy.classList.remove('on');
      fadeOut(copy, { left: r.left, top: r.top, width: r.width, height: r.height }, 100);
      old.style.transition = 'none'; // the page itself, without what left it, is gone at once: the two would show through each other
    }
    inGlide = true;
    try { change(); } finally { inGlide = false; }
    if (old && getComputedStyle(old).opacity) old.style.transition = '';
    // What the elements show (the time, the button) is there with them, not a frame later.
    const time = Date.now();
    for (const p of parts) if (p.page === page) p.update(time);
    const now = tiles();
    for (const el of now.values()) gliding.get(el)?.run.cancel();
    const to = new Map([...now].map(([k, el]) => [k, drawnAt(el)]));
    for (const [k, el] of now) {
      const a = was.get(k), b = to.get(k);
      if (turning && k[0] === 'e') continue;
      if (!a) { el.animate([{ opacity: 0, scale: 0.9 }, {}], { duration: 200, easing: 'ease-out' }); continue; }
      if (Math.abs(a.x - b.x) < 0.5 && Math.abs(a.w - b.w) < 0.5) continue;
      const run = el.animate([{ translate: `${a.x - b.x}px`, width: `${a.w}px`, marginRight: `${b.w - a.w}px` }, { translate: '0px', width: `${b.w}px`, marginRight: '0px' }], GLIDE);
      const entry = { run, to: b };
      gliding.set(el, entry);
      run.finished.catch(() => {}).then(() => { if (gliding.get(el) === entry) gliding.delete(el); });
    }
    for (const [k, a] of was) {
      if (now.has(k) || !a.box || (turning && k[0] === 'e')) continue;
      fadeOut(k[0] === 'e' ? copyOf(a.el) : a.el, { ...a.box, left: a.box.left - (gliding.get(a.el)?.to.x ?? a.x) + a.x, width: a.w }, 140);
    }
  }

  // ---- In the hand ----
  // It is drawn over the card, apart from the page: turning to another page, the place it had there is gone.
  // The whole element over a page; else a small capsule under the pointer, so as not to hide the tabs.
  // Let go, it glides into its place.
  let ghost = null; // { el, box, items, whole, name, gx, gy, part, w }
  // The place it will have: a dashed outline. Empty while the hand holds the whole element, else the element, faint.
  function drawSpot() {
    const on = !ghost || (ghost.whole && !hand?.joining) ? [] : ghost.items; // (a page only changing places: nothing on the page shown is marked)
    for (const { el } of parts) {
      const here = on.includes(el.dataset.e);
      el.classList.toggle('spot', here);
      el.classList.toggle('bare', here && ghost.el.classList.contains('full'));
      const rim = el.querySelector(':scope > .spot-rim');
      if (here && !rim) el.insertAdjacentHTML('beforeend', '<svg class="spot-rim"><rect/></svg>');
      if (!here) rim?.remove();
    }
  }
  function moveGhost(x, y) {
    ghost.el.style.translate = `${x}px ${y}px`;
    // Hanging below the pointer over the tabs, so that how they make room can be seen; nearly under it further down.
    ghost.el.style.setProperty('--dy', `${28 - 22 * Math.min(Math.max((y - cardOffset - 40) / 80, 0), 1)}px`);
  }
  function drawGhost() {
    ghost.el.classList.toggle('full', !!hand.full);
    const p = !ghost.whole && parts.find((q) => q.key === ghost.name && q.page === page);
    if (p && (ghost.part !== p.el || ghost.w !== p.w)) {
      ghost.part = p.el;
      ghost.w = p.w;
      const copy = copyOf(p.el);
      copy.classList.remove('spot', 'bare');
      copy.querySelector(':scope > .spot-rim')?.remove();
      Object.assign(ghost.box.style, { width: `${boxOf(p.el).width}px`, height: `${p.el.offsetHeight}px` });
      ghost.box.replaceChildren(copy);
    }
    drawSpot();
  }
  function dropGhost() {
    if (!ghost) return;
    ghost.el.remove();
    ghost = null;
    drawSpot();
    shell.classList.remove('holding', 'landing');
    drawEdit();
  }

  const HINTS = () => ({
    join: L('放開：整頁併進這一頁', 'Release to merge it into this page'),
    off: L('放開：拿掉', 'Release to remove'),
    'there-full': L('那一頁放不下了', 'No room on that page'),
    'here-full': L('這一頁放不下了，拖到最上面那排變成新的一頁', 'No room on this page. Drag it to the top row to make a new page'),
    'all-full': L('這一頁放不下那麼多', 'This page has no room for all of it'),
  });
  const handEnv = {
    row(x, y) {
      const tr = tabsEl.getBoundingClientRect();
      if (y >= tr.top - 14 && y <= tr.bottom + 14 && x >= tr.left - 8 && x <= tr.left + tabsW() + 8) return 'tabs';
      const r = bodyEl.getBoundingClientRect();
      if (y > r.top + bodyH() + 6) return 'below';
      return x >= r.left - 8 && x <= r.right + 8 && y >= r.top && y <= r.top + bodyH() ? 'page' : null;
    },
    tabs: () => [...tabsEl.querySelectorAll('.row > *')].filter((el) => PAGES.some((p) => p.id === el.dataset.k)).map((el) => {
      const r = boxOf(el);
      return { id: el.dataset.k, left: r.left, right: r.left + r.width };
    }),
    slot: (x) => [...bodyEl.querySelectorAll('.page.on > [data-e]')].filter((el) => {
      const r = boxOf(el);
      return !hand.items.includes(el.dataset.e) && r.left + r.width / 2 < x;
    }).length,
    fits,
    visible: available,
    changed() {
      const key = JSON.stringify([hand.show, hand.draft]);
      if (key !== hand.drawn) {
        hand.drawn = key;
        const turning = hand.show !== null && hand.show !== page;
        glide(() => {
          if (turning) snapShell();
          page = hand.show ?? page;
          build(true);
          drawEdit();
        }, turning);
      }
      drawTabs();
      drawGhost();
      drawEdit();
    },
  };

  function pickUp(d) {
    // A change still on its way is finished first (asked for this very frame: with the next move).
    if (moving && !moving.made) return;
    relayEnd();
    dropGhost();
    const cur = curPage();
    const shown = pagesNow();
    const whole = d.kind === 't';
    const items = whole ? pagesModel.find((p) => p.id === d.name)?.items : [d.name];
    if (!items) return;
    let target = { kind: 'off' };
    let [gx, gy] = [0.5, 0.5]; // where the hand has hold of it
    if (whole) target = { kind: 'fresh', before: shown[shown.findIndex((p) => p.id === d.name) + 1]?.id ?? null };
    else if (cur?.els.includes(d.name)) {
      target = { kind: 'page', id: cur.id, slot: cur.els.indexOf(d.name) };
      const r = boxOf(bodyEl.querySelector(`.page.on > [data-e="${d.name}"]`));
      gx = Math.min(Math.max((d.x0 - r.left) / r.width, 0), 1);
      gy = Math.min(Math.max((d.y0 - r.top) / r.height, 0), 1);
    }
    note = '';
    const full = target.kind === 'page';
    const el = document.createElement('div');
    el.className = full ? 'held full' : 'held'; // (as it lies there, from the first moment)
    el.style.setProperty('--gx', gx);
    el.style.setProperty('--gy', gy);
    const seen = items.filter(available);
    el.innerHTML = `<div class="held-block"></div><div class="cap on held-pill">${seen.map((e) => ic(INFO[e][0])).join('')}${seen.length === 1 ? `<span>${L(INFO[seen[0]][1], INFO[seen[0]][2])}</span>` : ''}</div>`;
    document.body.append(el);
    ghost = { el, box: el.firstChild, items, whole, name: d.name, gx, gy, part: null, w: 0 };
    // How wide each tab is: one that is emptied stays so, or the ones after it would come up under the hand.
    tabWidths = new Map([...tabsEl.querySelectorAll('.row > *')].map((t) => [t.dataset.k, boxOf(t).width]));
    hand = new IsleLayout.Lift({ items, base: pagesModel, fresh: whole ? d.name : newPageId(), show: cur?.id ?? null, whole, target, full }, handEnv);
    shell.classList.add('holding');
    drawTabs();
    drawGhost();
    drawEdit();
  }

  // Let go: saved, and what was in the hand glides into its place (taken off, or a whole page: what it is made
  // of is in its place already, the capsule just goes).
  function putDown() {
    const l = hand;
    const pages = l.release();
    hand = null;
    draggedAt = performance.now();
    glide(() => {
      if (JSON.stringify(pages) !== JSON.stringify(l.base)) keepLayout(pages);
      build(true);
      drawEdit();
    }, !pages.some((p) => p.id === page));
    const g = ghost;
    shell.classList.add('landing');
    const slot = !l.whole && l.target.kind !== 'off' && bodyEl.querySelector(`.page.on > [data-e="${g.name}"]`);
    g.el.classList.add('landing');
    if (slot) {
      const r = boxOf(slot);
      g.el.classList.add('full');
      g.el.style.translate = `${r.left + g.gx * r.width}px ${r.top + g.gy * r.height}px`;
    }
    drawSpot();
    setTimeout(() => { if (ghost === g) dropGhost(); }, slot ? 300 : 180);
  }

  // The crosses, the wiggle, the shelf.
  function drawEdit() {
    if (relayWait) return;
    editLayer.innerHTML = '';
    shelf.classList.toggle('hidden', !editing);
    if (!editing) return;
    const content = document.querySelector('.content').getBoundingClientRect();
    const cross = (el, act) => {
      const r = boxOf(el);
      const b = document.createElement('div');
      b.className = 'xbadge';
      b.innerHTML = ic('xmark');
      b.style.left = `${r.left - content.left - 6}px`;
      b.style.top = `${r.top - content.top - 6}px`;
      // It wiggles as the corner it is on does: round the middle of the element.
      b.style.transformOrigin = `${r.width / 2 + 6}px ${r.height / 2 + 6}px`;
      for (const v of ['--phase', '--amp']) b.style.setProperty(v, el.style.getPropertyValue(v));
      b.addEventListener('pointerdown', (ev) => ev.stopPropagation());
      b.addEventListener('click', (ev) => { ev.stopPropagation(); note = ''; act(); });
      editLayer.append(b);
    };
    // How far: the small ones more, the big ones less (EditTile amp).
    const wiggle = (el, phase, amp) => { el.style.setProperty('--phase', `${-phase % 0.3}s`); el.style.setProperty('--amp', `${amp}deg`); };
    const shown = pagesNow();
    const last = shown.length === 1 && curPage()?.els.length === 1;
    bodyEl.querySelectorAll('.page.on > [data-e]').forEach((el, i) => {
      wiggle(el, i * 2.3, el.dataset.e === 'mates' ? 0.3 : 0.55);
      if (!last) cross(el, () => saveLayout(IsleLayout.lift([el.dataset.e], { kind: 'off' }, null, pagesModel, available)));
    });
    [...tabsEl.querySelectorAll('.row > *')].filter((el) => shown.some((p) => p.id === el.dataset.k)).forEach((el, i) => {
      const id = el.dataset.k;
      wiggle(el, i * 1.9, el.matches('.pair') ? 1.5 : 2.2);
      if (shown.length > 1) cross(el, () => saveLayout(pagesModel.map((p) => (p.id === id ? { ...p, items: p.items.filter((e) => !available(e)) } : p))));
    });
    // All on one clock, whenever they were put up: a tab drawn again, a cross, does not start over.
    for (const a of document.getAnimations()) if (a.animationName === 'wiggle') a.startTime = 0;
    const off = offShelf();
    const hint = hand?.hint ? HINTS()[hand.hint] : '';
    const tip = hint || note || L('拖到分頁上：搬去那一頁；拖到兩顆中間：自己一頁', 'Drag onto a tab to move it there, or between two tabs for a page of its own');
    shelf.style.top = `${bodyTop() + bodyH() + SHELF.gap}px`;
    // The same chips: only the words change.
    const chipsKey = `${off.join()}|${L('', 'en')}`;
    if (shelf.dataset.chips !== chipsKey) {
      shelf.dataset.chips = chipsKey;
      shelf.innerHTML = `${off.length ? `<span class="shelf-t">${L('還沒放的', 'Not placed')}</span>` : ''}`
        + off.map((e) => `<div class="chip-off" data-s="${e}" title="${L(INFO[e][1], INFO[e][2])}">${ic('plusFill', 'color:var(--green)')}${ic(INFO[e][0])}<span>${L(INFO[e][1], INFO[e][2])}</span></div>`).join('')
        + `<span class="shelf-tip"></span><div class="act pri" data-end="1">${L('完成', 'Done')}</div>`;
      // Too many for their names: only the icons.
      shelf.classList.remove('tight');
      shelf.classList.toggle('tight', shelf.scrollWidth > shelf.clientWidth);
    }
    const tipEl = shelf.querySelector('.shelf-tip');
    tipEl.textContent = tip;
    tipEl.classList.toggle('warn', !!(hint || note));
    // The one in the hand and on no page yet: its chip stays, faint.
    for (const c of shelf.querySelectorAll('.chip-off')) c.classList.toggle('lifted', !!hand && hand.items.includes(c.dataset.s));
  }
  shelf.addEventListener('click', (e) => { if (e.target.closest('[data-end]')) endEdit(); });

  // Pointer handling: long-press to start, drag to move, tap a tab to turn to it, tap a shelf chip to add it.
  const grab = (target) => {
    const t = target.closest('.tabs .row > *');
    if (t && PAGES.some((p) => p.id === t.dataset.k)) return { kind: 't', name: t.dataset.k };
    const s = target.closest('.chip-off');
    if (s) return { kind: 's', name: s.dataset.s };
    const el = target.closest('.page.on > [data-e]');
    if (el) return { kind: 'e', name: el.dataset.e };
    return null;
  };
  document.addEventListener('pointerdown', (e) => {
    if (e.button !== 0 || e.target.closest('.xbadge, [data-end], input')) return;
    const g = grab(e.target);
    if (!g) return;
    const start = { ...g, x0: e.clientX, y0: e.clientY };
    if (editing) {
      drag = start;
      e.preventDefault();
      return;
    }
    if (g.kind === 's') return;
    // Not editing: hold still for 0.45 s to start, and keep dragging the same item.
    press = { ...start, timer: setTimeout(() => {
      startEdit();
      drag = start;
      press = null;
      // The release that ends this press must not click whatever is under it. Only that release:
      // after a drag no click comes, and a lingering catcher would eat the next one (完成 needing two).
      swallow = (ev) => { ev.stopPropagation(); ev.preventDefault(); };
      window.addEventListener('click', swallow, { capture: true, once: true });
    }, 450) };
  });
  document.addEventListener('pointermove', (e) => {
    if (press && Math.hypot(e.clientX - press.x0, e.clientY - press.y0) > 10) { clearTimeout(press.timer); press = null; }
    if (!drag) return;
    if (!hand && Math.hypot(e.clientX - drag.x0, e.clientY - drag.y0) >= 3) pickUp(drag);
    if (!hand) return;
    moveGhost(e.clientX, e.clientY);
    hand.move(e.clientX, e.clientY);
  });
  const released = (e) => {
    if (press) { clearTimeout(press.timer); press = null; }
    if (swallow) {
      const s = swallow;
      swallow = null;
      setTimeout(() => window.removeEventListener('click', s, { capture: true }), 60);
    }
    if (!drag) return;
    const d = drag;
    drag = null;
    if (hand) {
      if (e.type === 'pointerup') hand.move(e.clientX, e.clientY);
      putDown();
    } else if (e.type !== 'pointerup') return;
    else if (d.kind === 't') go(d.name);
    else if (d.kind === 's') {
      // A tap on a shelf chip: onto this page, or a page of its own when there's no room.
      const cur = curPage();
      const here = !!cur && fits([...cur.items, d.name]);
      const id = here ? cur.id : newPageId();
      note = here ? '' : L('這一頁放不下，放到新的一頁了', 'No room on this page, so it got a new page');
      saveLayout(IsleLayout.lift([d.name], here ? { kind: 'page', id, slot: null } : { kind: 'fresh', before: null }, id, pagesModel, available), { go: id });
    }
  };
  document.addEventListener('pointerup', released);
  document.addEventListener('pointercancel', released);

  // Recording a shortcut: the next key with at least one of Ctrl / Alt / Win becomes it.
  window.addEventListener('keydown', (e) => {
    if (!recording) return;
    e.preventDefault();
    if (e.key === 'Escape') { recording = false; return; }
    if (['Control', 'Alt', 'Shift', 'Meta'].includes(e.key)) return;
    const mods = [e.ctrlKey && 'ctrl', e.altKey && 'alt', e.shiftKey && 'shift', e.metaKey && 'win'].filter(Boolean);
    if (!mods.some((m) => m !== 'shift')) return;
    const k = e.code === 'Space' ? 'space' : e.code.replace(/^Key|^Digit/, '').toLowerCase();
    recording = false;
    setIsland({ hotkey: [...mods, k].join('+') });
    readHotkey();
  }, true);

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
  // { el, update(now), destroy?(), resize?(width) }; optional shown() and title() too). resize: true when it
  // took the new width as it is; without it, or false, it is made again.
  const kit = {
    ic, esc, mss, plate, ring, desk,
    // Every word on screen, both ways (Lang.swift L): the language setting picks one.
    L: (zh, en) => (lang() === 'en' ? en : zh),
    addIcons: (map) => window.Symbols.add(map),
    chip: (...a) => chip(...a),
    setIsland: (patch) => setIsland(patch),
    settings: () => settings,
    progress: () => progress,
    actors: () => actors,
    user,
    page: () => page,
    isOpen: () => open,
    go: (id, arg) => go(id, arg),
    refresh: () => setTimeout(build, 0),
    // The card opens on this element's page and stays while the mouse is on it (dropping files).
    show: (id) => { if (PAGES.some((p) => p.id === id)) go(id); setOpen(true); },
    // Fold the card away (the screenshot cell, before a shot).
    close: () => setOpen(false),
    // Clicks inside an element: not while the layout is being edited (Island.swift live()).
    live: (fn) => fn(),
    body: () => bodyH(),
  };
  let slotKey = '';

  // How wide the tab row is at its tightest (icons only): measured off-screen.
  const measure = document.createElement('div');
  measure.className = 'tabs measure';
  document.querySelector('.content').append(measure);
  let tightKey = '';
  let tightW = 0;
  function tightTabs() {
    const k = [editing, roomOpen, lang(), ...PAGES.map((p) => p.id + p.els.join())].join('|');
    if (k !== tightKey) {
      tightKey = k;
      measure.innerHTML = tabRow(TAB_FITS.at(-1));
      tightW = measure.firstChild.offsetWidth;
    }
    return tightW;
  }
  const computeFit = () => IsleLayout.fit({ width: CARD.width, bar: BAR.half, island: ISLAND.w, pad: CARD.pad, barPad: CARD.barPad, max: maxHalf() }, tightTabs(), hand ? fitNow.below : null);

  let builtHalf = 0; // the card's half width the pages were last built for
  let building = false;
  let sentOrbHeight = 0;
  function layout() {
    fitNow = computeFit();
    // A new width (the settings card, editing, another screen): lay the pages out again for it.
    if (!building && !relayWait && Math.abs(fitNow.half - builtHalf) > 0.5 && parts.length) { build(true); return; }
    const s = document.documentElement.style;
    s.setProperty('--card-w', `${half() * 2}px`);
    s.setProperty('--h', `${cardH()}px`);
    s.setProperty('--body', `${bodyH()}px`);
    s.setProperty('--body-top', `${bodyTop()}px`);
    s.setProperty('--tabs-w', `${tabsW()}px`);
    shell.classList.toggle('below', tabsBelow());
    drawStatus();
    if (orbCenter != null) {
      shell.style.left = `${mid()}px`;
      orbMotion.geometry(half() * 2, cardH(), orbCenter - mid() + half(), orbAnchorY);
      placeBackdrop();
    }
    // Room under the card for the spring's little overshoot.
    const orbHeight = orbCenter == null ? 0 : Math.ceil(cardTop() + cardH() + 20);
    // And where the card spans across the window: the glass is taken of that much of the screen.
    const span = orbCenter == null ? null : { left: Math.floor(mid() - half()), width: Math.ceil(half() * 2) };
    const spanKey = `${orbHeight}|${span?.left}|${span?.width}`;
    if (spanKey !== sentOrbHeight) {
      sentOrbHeight = spanKey;
      if (orbHeight) desk.send('orb:height', orbHeight, span);
    }
  }

  const musicSlots = () => PAGES.map((p) => p.els.includes('music') && musicSlot(p)).join();
  // Into another place on the page as it is: scrolled, its animations running.
  const put = (box, el, before) => (el.isConnected && box.isConnected && box.moveBefore ? box.moveBefore(el, before) : box.insertBefore(el, before));
  // keep: what is on the card is used again, at its new width (a part says with resize() whether it can;
  // without, it is made anew for another width). Else all of it is made anew: another language, another screen.
  function build(keep = false) {
    building = true;
    const old = new Map(keep ? parts.map((p) => [p.key, p]) : []);
    if (!keep) {
      bodyEl.querySelectorAll('.page.made').forEach((p) => p.remove());
      for (const p of parts) p.destroy?.();
    }
    parts = [];
    PAGES.splice(0, PAGES.length, ...pagesNow());
    // Built for the music as it is now (playing or not): frame() has nothing to build again for it.
    if (slotKey) slotKey = musicSlots();
    // Settings and mates live outside the configurable pages and survive a width/layout rebuild.
    if (page !== 'settings' && ((page !== 'mates' && page !== 'route') || !matesOn()) && !PAGES.some((p) => p.id === page)) {
      page = PAGES[0]?.id || 'settings';
    }
    layout();
    builtHalf = half();
    const total = bodyW();
    const boxes = new Set();
    // A page of the card: [[key, width, make], ...] side by side.
    const box = (id, list) => {
      let pg = bodyEl.querySelector(`.page.made[data-id="${id}"]`);
      if (!pg) {
        pg = document.createElement('div');
        pg.className = 'page made';
        pg.dataset.id = id;
        bodyEl.append(pg);
      }
      boxes.add(pg);
      const els = list.map(([key, w, make]) => {
        let part = old.get(key);
        if (part && (part.w === w || part.resize?.(w))) {
          old.delete(key);
          part.el.style.width = `${Math.floor(w)}px`;
        } else part = make(w);
        parts.push(Object.assign(part, { page: id, key, w }));
        return part.el;
      });
      els.forEach((el, i) => { if (pg.children[i] !== el) put(pg, el, pg.children[i] || null); });
      while (pg.children.length > els.length) pg.lastChild.remove();
    };
    for (const p of PAGES) {
      // Music takes a place only while something plays, while editing, or when it is alone on its page.
      const els = p.els.filter((e) => e !== 'music' || musicSlot(p));
      // Too many for the width: the last ones wait (Element.fitting).
      while (els.length > 1 && els.reduce((sum, e) => sum + MIN[e], 0) + CARD.gap * (els.length - 1) > total) els.pop();
      const w = widths(els, total);
      box(p.id, els.map((e) => [e, w[e], (n) => {
        const part = MAKE[e] ? MAKE[e](n) : ext(e).make(n, kit);
        part.el.dataset.e = e;
        return part;
      }]));
    }
    // Settings: its own page, the whole width.
    box('settings', [['settings', total, makeSettings]]);
    // Mates taken off every page: still reachable (換角色…) on a page of its own, with no tab.
    if (matesOn() && ext('mates')?.make && !PAGES.some((p) => p.els.includes('mates'))) box('mates', [['mates', total, (n) => ext('mates').make(n, kit)]]);
    // The unlock route: a page of its own, opened from the level under the clock (RouteView).
    if (matesOn() && ext('route')?.make) box('route', [['route', total, (n) => ext('route').make(n, kit)]]);
    for (const p of old.values()) { p.destroy?.(); p.el.remove(); }
    bodyEl.querySelectorAll('.page.made').forEach((p) => { if (!boxes.has(p)) p.remove(); });
    building = false;
    go(page);
    if (editing) requestAnimationFrame(drawEdit);
  }

  // ---- Tabs: one per page; the page with the mates has 房間 joined on its left; the gear last ----

  const musicSlot = (p) => editing || !!ext('music')?.shown?.() || p.els.every((e) => e === 'music');
  // A page of one element is called by it (the pomodoro's says whether it runs, the tray how full it
  // is, Git how many repos have changes); a page of several shows their icons, up to four.
  const tabTitle = (p) => {
    if (p.els.length !== 1) return null;
    const e = p.els[0];
    if (e === 'pomodoro') {
      const f = user()?.focus;
      return f ? (f.phase === 'break' ? L('番茄 休', 'Break') : L('番茄 專', 'Focus')) : L('番茄鐘', 'Pomodoro');
    }
    return ext(e)?.title?.() || (INFO[e] ? L(INFO[e][1], INFO[e][2]) : null);
  };
  const tabIcons = (p) => {
    const icons = p.els.map((e) => INFO[e]?.[0] || 'sparkle');
    return icons.length > 4 ? [...icons.slice(0, 3), `+${icons.length - 3}`] : icons;
  };
  // How tight the row is, the first of these that fits (TabFit): every one-element tab says its name; only
  // the chosen one; none, closer; closer still.
  const TAB_FITS = ['full', 'compact', 'tight', 'tiny'];
  let tabWidths = new Map(); // how wide each tab was when something was picked up
  function tabRow(mode) {
    const bare = mode === 'tight' || mode === 'tiny';
    const t = bare ? ` ${mode}` : '';
    const button = (on, icons, title, attrs, seg = '') => `<div class="tab${seg}${t}${on ? ' sel' : ''}" ${attrs}>${icons.map((i) => (i[0] === '+' ? `<span>${i}</span>` : ic(i))).join('')}`
      + `${title && !bare && (mode === 'full' || on) ? `<span class="t">${title}</span>` : ''}</div>`;
    // CardBody.pageTab: 房間 isn't a page, it opens the house's window. A page in the hand: its tab, faint and dashed.
    const tab = (p) => {
      const lifted = hand?.whole && hand.fresh === p.id ? ' lifted' : '';
      const at = `data-p="${p.id}"`;
      if (!p.els.length) return button(page === p.id, ['squareDashed'], null, `${at} data-k="${p.id}" style="width:${tabWidths.get(p.id)}px"`, lifted);
      if (!p.els.includes('mates')) return button(page === p.id, tabIcons(p), tabTitle(p), `${at} data-k="${p.id}"`, lifted);
      return `<div class="pair${lifted}" data-k="${p.id}">${button(roomOpen, ['house'], mode === 'full' ? L('房間', 'Room') : null, 'data-room="1"', ' seg-l')}${button(page === p.id, tabIcons(p), tabTitle(p), at, ' seg-r')}</div>`;
    };
    return `<div class="row${t}">${PAGES.map(tab).join('')}`
      + `${editing ? `<div class="tab plusslot${t}" data-k="plus">${ic('plus')}</div>` : button(page === 'settings', ['gear'], null, 'data-p="settings" data-k="settings"')}</div>`;
  }
  // The row becomes `row`; the buttons that stay are the same ones: pressed, under the pointer, on their way.
  function putTabs(row) {
    const now = tabsEl.firstElementChild;
    if (!now) { tabsEl.append(row); return; }
    now.className = row.className;
    const plain = (el) => el.outerHTML.replace(/ style="[^"]*"/g, '');
    const become = (a, b) => {
      a.className = b.className;
      a.style.width = b.style.width;
      const left = [...a.children];
      const want = [...b.children].map((c) => {
        const i = left.findIndex((k) => plain(k) === plain(c));
        if (i >= 0) return left.splice(i, 1)[0];
        if (hand) c.animate([{ opacity: 0 }, {}], 180);
        return c;
      });
      if (left.length || want.some((c, i) => c !== a.children[i])) a.replaceChildren(...want);
    };
    const had = new Map([...now.children].map((el) => [el.dataset.k, el]));
    const next = [...row.children];
    next.forEach((b, i) => {
      let a = had.get(b.dataset.k);
      if (!a || a.matches('.pair') !== b.matches('.pair')) a = b;
      else if (a.matches('.pair')) {
        a.className = b.className;
        [...a.children].forEach((half, j) => become(half, b.children[j]));
      } else become(a, b);
      if (now.children[i] !== a) put(now, a, now.children[i] || null);
    });
    while (now.children.length > next.length) now.lastElementChild.remove();
  }
  let tabsKey = '';
  function drawTabs() {
    if (relayWait) return;
    const k = [page, roomOpen, tabsW(), editing, hand?.whole && hand.fresh, ...PAGES.map((p) => [p.id, p.els, tabTitle(p)])].join('|');
    if (k === tabsKey) return;
    tabsKey = k;
    for (const mode of TAB_FITS) {
      measure.innerHTML = tabRow(mode);
      if (measure.firstChild.offsetWidth <= tabsW()) break;
    }
    const row = measure.firstChild;
    row.remove();
    // The tabs slide, as a name comes and goes on turning the page; not in a view transition, which has its own.
    if (moving) putTabs(row); else glide(() => putTabs(row));
  }

  // The card takes the new page's height at once.
  function snapShell() {
    shell.classList.add('snap');
    requestAnimationFrame(() => requestAnimationFrame(() => shell.classList.remove('snap')));
  }
  // `arg`: for the mates page, its tab to turn to (e.g. 'recruit', 'equip:user'; mates.js open).
  function go(id, arg) {
    if ((id === 'mates' || id === 'route') && !matesOn()) id = 'settings'; // only the bar: where the mates would be, the switch to bring them back
    if (id === 'mates') {
      if (arg) ext('mates')?.open?.(arg);
      id = PAGES.find((p) => p.els.includes('mates'))?.id || id; // NotchState.show
    }
    const moved = id !== page;
    page = id;
    drawTabs();
    bodyEl.querySelectorAll('.page').forEach((p) => p.classList.toggle('on', p.dataset.id === id));
    if (id === 'settings') parts.find(p => p.page === id)?.update();
    if (moved && open) snapShell();
    layout();
    if (editing) requestAnimationFrame(drawEdit);
  }

  tabsEl.addEventListener('click', (e) => {
    if (performance.now() - draggedAt < 400) return;
    // The room grows out of this button: where it is on the screen goes with the ask.
    const roomBtn = e.target.closest('[data-room]');
    if (roomBtn && !editing) {
      const r = roomBtn.getBoundingClientRect();
      return desk.send('isle:room', { x: window.screenX + r.left, y: window.screenY + r.top, width: r.width, height: r.height });
    }
    const t = e.target.closest('[data-p]');
    if (t) go(t.dataset.p);
  });

  // The recorded tour (showreel.js, main --showreel): the card opened as a menu would, and its pages.
  // Points in the page: where a real mouse would go (main adds the window's place on screen).
  window.IsleShowreel = {
    pages: () => pagesNow().map((p) => ({ id: p.id, els: p.els })),
    isOpen: () => open,
    go: (id, arg) => go(id, arg),
    // The layout editor on (everything wiggles) or off, and this page's elements rearranged in it; the
    // pages' elements as they are, and put back.
    edit: (on) => { if (on) startEdit(); else endEdit(); return editing; },
    // The card held open with no pointer near it (the elements move by themselves), or let go.
    hold: (on) => { reelHold = !!on; return reelHold; },
    morph: (items, ms) => morph(items, ms),
    layout: () => pagesModel.map((p) => ({ id: p.id, items: [...p.items] })),
    setLayout: (pages) => { saveLayout(pages, { still: true }); return true; },
    // A mate (the first whose id has `has` in it) out beside the island on one side, standing a while.
    stand: (has, side) => {
      const v = [...views.values()].find((x) => x.id.includes(has));
      if (!v) return false;
      v.x = side * (HALF + mateSize().w / 2 + 30);
      v.dir = -side;
      v.mode = 'idle';
      v.goal = null;
      v.timer = 6;
      return true;
    },
    // A mate out at x (from the island's middle), walking that way for `secs`.
    walk: (has, x, dir, secs) => {
      const v = [...views.values()].find((y) => y.id.includes(has));
      if (!v) return false;
      Object.assign(v, { x, dir, mode: 'walk', goal: null, timer: secs, startle: 0, air: false, dy: 0 });
      return true;
    },
    // A mate thrown hard: knocked over where it lands (now, if it is already down).
    knock: (has) => {
      const v = [...views.values()].find((y) => y.id.includes(has));
      if (!v) return false;
      if (v.air) { v.dizzy = true; v.flingDir = v.flingDir || Math.sign(v.vx) || 1; } else knockOver(v, v.flingDir || v.dir || 1);
      return true;
    },
    // A mate in the air, knocked over (lying or getting up), or neither.
    fallen: (has) => {
      const v = [...views.values()].find((y) => y.id.includes(has));
      return v ? (v.air ? 'air' : v.knockUntil || v.fall ? 'down' : 'up') : null;
    },
    // Where a mate's picture is (to pick it up by the head), or null while it is hidden.
    mate: (has) => {
      const v = [...views.values()].find((y) => y.id.includes(has));
      if (!v || v.el.classList.contains('hidden')) return null;
      const r = v.pic.getBoundingClientRect();
      return { x: r.left + r.width / 2, y: r.top, w: r.width, h: r.height };
    },
    // The AI element's switches drawn lit (only drawn so: nothing is installed); null: as they really are.
    agents: (on) => {
      if (on) { agentsReal ||= { hookOn, agentsOn }; hookOn = true; agentsOn = { codex: true, agy: true }; } else if (agentsReal) { ({ hookOn, agentsOn } = agentsReal); agentsReal = null; }
      for (const p of parts) p.reset?.();
    },
    lobe: () => ({ x: mid() + ISLAND.w / 2 + LOBE / 2, y: ISLAND.top + ISLAND.h / 2 }),
    // On the island but not on a mate standing there (a press on one picks the mate up instead).
    island: () => {
      const y = ISLAND.top + ISLAND.h / 2;
      const x = [0, -50, 50, -80, 80, -25, 25].map((dx) => mid() + dx).find((v) => !onMate(v, y)) ?? mid();
      return { x, y };
    },
  };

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

  let compact = false;
  let orbMode = false;
  let orbPreview = false;
  let orbLeaveAt = 0;
  let orbOpenSeen = false;
  // Windows: the bar's card is glass too (the snapshot), black at the top where it comes out of the island.
  const glassy = () => orbMode || windowsPlatform;
  let dwell = null;
  let leaveEdgeFirst = false;
  const edgeGuide = $('edge-guide');
  let introShown = false;
  function updateEdgeGuide() {
    const learning = !!settings && !settings.island?.edgeHoverLearned;
    document.body.classList.toggle('edge-learning', learning);
    $('edge-instruction').textContent = L('動態島已收起 · 滑鼠移到這裡停一下即可展開', 'Island tucked away · Hover here to open');
    if (learning && !orbMode && compact && !open && !introShown && !document.hidden) {
      introShown = true;
      document.body.classList.add('edge-intro');
      setTimeout(() => document.body.classList.remove('edge-intro'), 7000);
    }
  }
  document.addEventListener('visibilitychange', updateEdgeGuide);
  // A wide target inside the eventual card, so moving down into it never crosses a gap.
  const onEdge = (x, y) => {
    if (orbMode) return false;
    if (y < 0) return false;
    if (y <= 12 && Math.abs(x - mid()) <= Math.min(half(), innerWidth * 0.30)) return true;
    if (!compact || open) return false;
    const r = edgeGuide.getBoundingClientRect();
    return x >= r.left && x < r.right && y < r.bottom;
  };
  let pulseTimer;
  function pulseLine() {
    if (orbMode) { desk.send('orb:alert'); return; }
    document.body.classList.add('line-alert');
    clearTimeout(pulseTimer);
    pulseTimer = setTimeout(() => document.body.classList.remove('line-alert'), 2200);
  }
  let closeCheck = 0;
  function updateLine() {
    document.body.classList.toggle('orb-mode', orbMode);
    document.body.classList.toggle('orb-closed', orbMode && !open);
    if (glassy() && open && !orbOpenSeen) wantGlass();
    orbOpenSeen = glassy() && open;
    orbMotion.open(open, orbMode);
    clearTimeout(closeCheck);
    if (orbMode && !open) closeCheck = setTimeout(() => { if (orbMode && !open) orbMotion.hide(); }, 900);
    document.body.classList.toggle('compact', !orbMode && compact && !open);
    document.body.classList.remove('edge-near');
    updateEdgeGuide();
    if ((orbMode || compact) && !open) setIgnore(true);
    dwell = null;
  }
  function setOpen(on) {
    if (on) peelGoneEnd(); // torn off and carried: the card opened is the first of it to show again
    if (on === open) return;
    wake();
    const shot = window.IsleShot;
    // Picking a box or waiting to take a photo: the card stays shut (it would be in the picture).
    if (on && shot?.picking()) return;
    // Closed for longer than rememberTabMinutes (3 unless set): back to the first page.
    const keepMin = Number(settings?.island?.rememberTabMinutes ?? 3);
    if (on && !sticky && closedAt && Date.now() - closedAt > keepMin * 60000) go(homeId());
    // Recording: opening is the stop button's page; with that cell taken off the card, it just stops.
    if (on && shot?.recording()) {
      const p = pagesNow().find((x) => x.els.includes('shot'));
      if (p) go(p.id); else shot.stop();
    }
    open = on;
    if (!on) { orbPreview = false; orbLeaveAt = 0; }
    if (!on && pointerAt) leaveEdgeFirst = onEdge(pointerAt.x, pointerAt.y);
    updateLine();
    shell.classList.toggle('open', on);
    walkersEl.classList.toggle('away', on);
    if (on) poll();
    else {
      sticky = false;
      pinned = false;
      entered = false;
      rested = null;
      closedAt = Date.now();
      for (const p of parts) p.reset?.();
      endEdit();
    }
  }
  // Clicks reach the card only while it is open and the pointer is on it; everything else passes
  // through to the windows underneath.
  function setIgnore(on) {
    if (on === ignored) return;
    ignored = on;
    desk.send('mouse:ignore', on);
  }
  const inCard = (x, y) => Math.abs(x - mid()) <= half() && y >= cardOffset + cardTop() && y <= cardOffset + cardTop() + cardH();
  // The lobes either side of the island (not the island itself) open it, and so do the mates.
  const onLobes = (x, y) => {
    const dx = Math.abs(x - mid());
    return !told.speaking && dx > ISLAND.w / 2 && dx <= HALF && y >= ISLAND.top && y <= ISLAND.top + Math.min(ISLAND.h, 40);
  };
  const onMate = (x, y) => [...views.values()].some((v) => {
    if (v.el.classList.contains('hidden') || v.el.classList.contains('faded')) return false;
    const r = v.pic.getBoundingClientRect();
    return x >= r.left - 4 && x <= r.right + 4 && y >= r.top - 4 && y <= r.bottom + 4;
  });
  // Over the island itself: it swells a little and stays so for 0.6 s.
  const onIsland = (x, y) => Math.abs(x - mid()) <= ISLAND.w / 2 + 4 && y >= ISLAND.top - 5 && y <= FEET + 4;

  function pointer(x, y, sampled = false, down = false) {
    const now = Date.now();
    pointerAt = { x, y };
    if (orbMode && !open) { setIgnore(true); return; }
    if (compact && !open) document.body.classList.toggle('edge-near', y >= 0 && y <= 48 && Math.abs(x - mid()) <= 160);
    const telling = !open && onBar(x, y); // on the words of a newer version: the card waits for a press
    const edge = !telling && onEdge(x, y);
    if (!edge) { dwell = null; leaveEdgeFirst = false; }
    if (!open && edge && !dragId && !handing) {
      if (sampled && down) { dwell = null; leaveEdgeFirst = true; }
      if (!leaveEdgeFirst) {
        if (!dwell || Math.abs(x - dwell.x) > 6 || Math.abs(y - dwell.y) > 6) dwell = { x, y, since: now };
        if (sampled && now - dwell.since >= 250) {
          setOpen(true);
          if (open && compact && settings?.island && !settings.island.edgeHoverLearned) {
            settings.island.edgeHoverLearned = true;
            setIsland({ edgeHoverLearned: true });
          }
        }
      }
      if (!sampled && !open) poll();
    }
    const held = heldNear(x, y, sampled, down);
    if (compact && !open) {
      setIgnore(!held);
      return;
    }
    if (onIsland(x, y)) liftUntil = now + 600;
    shell.classList.toggle('lift', !open && now < liftUntil && !told.speaking);
    if (open) {
      const inside = inCard(x, y) || edge;
      if (inside) { entered = true; rested = { x, y }; }
      // The card got smaller under a mouse that hasn't moved (完成, turning to a lower page): it stays.
      const still = !!rested && Math.hypot(x - rested.x, y - rested.y) <= 2;
      // Editing: stays while the mouse is within 120 of the card (dragging often slips out a little).
      const nearCard = Math.abs(x - mid()) <= half() + 120 && y <= cardOffset + cardTop() + cardH() + 120;
      if (inside && orbPreview && orbLeaveAt) orbLeaveAt = now + 400;
      const previewHeld = orbPreview && (!orbLeaveAt || now < orbLeaveAt);
      const held = previewHeld || (message && message.until > now) || (sticky && !entered) || pinned || reelHold || still || (editing && (nearCard || !!drag));
      if (!inside && !held) setOpen(false);
      setIgnore(!(open && (inside || drag)));
      // The release never came (let go over another window): put down where it is seen to be.
      if (hand && sampled) {
        if (down) hand.up = 0;
        else if (hand.up !== undefined && ++hand.up >= 3) { drag = null; putDown(); }
      }
    } else {
      // The lobes open it; a mate doesn't (mates can be picked up and dragged instead).
      if (onLobes(x, y) && !dragId && !handing) {
        entered = true;
        setOpen(true);
      }
      // (Handed to the room's sheet with the button still down: the pointer stays this window's.)
      setIgnore(!(open && inCard(x, y)) && !dragId && !handing && !onMate(x, y) && !onParcel(x, y) && !(canUndock() && onIsland(x, y)) && !undock && !held && !telling);
    }
  }
  // Files dragged up from another window (IslandController's `approach`). Windows tells only a window that
  // takes the mouse what is being dragged, so while a button pressed elsewhere is held near the island this
  // one takes it. Files: the card opens (tray.js, shortcuts.js). Anything else dragged this way (a link, on
  // its way to the browser under us) is let through; a window or a selection being dragged never comes
  // here, its own window has the mouse.
  let heldFrom = null; // where the pointer was when the button was first seen down
  let heldAt = 0;
  let upHere = false; // the button was seen up here: what is pressed after that is something under us
  let notFiles = false;
  function heldNear(x, y, sampled, down) {
    const near = !open && !dragId && !handing && !undock && (compact ? y >= 0 && y <= 12 && Math.abs(x - mid()) <= Math.min(half(), innerWidth * 0.30)
      : (Math.abs(x - mid()) <= 220 && y >= 0 && y <= FEET + 60) || (Math.abs(x - mid()) <= half() && y >= 0 && y <= FEET + 12));
    if (!near) { heldFrom = null; heldAt = 0; notFiles = upHere = false; return false; }
    if (sampled) {
      if (!down) { heldFrom = null; heldAt = 0; notFiles = false; upHere = true; } else heldFrom ||= { x, y };
    } else {
      // A move of the pointer itself with no button down, some time after taking the mouse: it was let go
      // (a drag from another window sends us none).
      if (!down && heldAt && Date.now() - heldAt > 150) { heldFrom = null; heldAt = 0; upHere = true; }
      nearUntil = Date.now() + 400;
      poll();
    }
    // Pressed here, it has to move first: a click, or two, on what is under us stays there.
    if (!heldFrom || notFiles || (upHere && Math.hypot(x - heldFrom.x, y - heldFrom.y) < 24)) return false;
    heldAt ||= Date.now();
    return true;
  }
  let nearUntil = 0; // the pointer was near the island just now: poll() asks whether a button is down
  document.addEventListener('dragenter', (e) => {
    if (open || [...(e.dataTransfer?.types || [])].includes('Files')) return;
    notFiles = true;
    setIgnore(true);
  });
  // The bar's middle can be pulled off the top of the screen (Windows): it becomes the drop, which
  // goes where it is let go (main, isle:undock). A press without a pull opens the card.
  // Also from the open card's top middle (the island it grew out of), and when the bar was tucked away
  // under a maximized window and the card came out from the top edge.
  const canUndock = () => windowsPlatform && !orbMode;
  let undock = null;
  document.addEventListener('pointerdown', (e) => {
    if (e.button !== 0 || dragId || !canUndock() || !onIsland(e.clientX, e.clientY) || onMate(e.clientX, e.clientY)) return;
    if (open && e.target.closest('button, a, input, textarea, select, [role="button"], [data-room], .tab, [data-p]')) return;
    if (peel && !peel.torn) { peelEnd(); peelShow(); }
    undock = { id: e.pointerId, x: e.clientX, y: e.clientY, sent: false };
    try { e.target.setPointerCapture(e.pointerId); } catch { /* gone */ }
  }, true);
  document.addEventListener('pointermove', (e) => {
    if (peel?.torn && undock && e.pointerId === undock.id) { peel.px = e.clientX; peel.py = e.clientY; }
    if (!undock || undock.sent || e.pointerId !== undock.id) return;
    if (Math.hypot(e.clientX - undock.x, e.clientY - undock.y) < (open ? 16 : 6)) return;
    // From the closed bar it is peeled off: the bar stretches after the pointer and only lets go of
    // the top once pulled far enough (peelAt). From the open card it comes off at once.
    if (!open && !peelAt(undock, e.clientX, e.clientY)) return;
    undock.sent = true;
    // From the open card the window is moved at once (orb mode): mates still on it would ride along
    // for a frame. They go now; the drop has its own.
    if (open) { pinned = false; sticky = false; message = null; setOpen(false); walkersEl.classList.add('peeling'); }
    // Torn off: the drop starts where it hung (behind the pointer), and springs on to it (main).
    desk.send('isle:undock', peel?.torn ? { x: peel.bx + peel.sx, y: peel.by + peel.sy } : null);
    // The drop is there at once (windows.js warmOrb): its mate with it, not with the next change.
    orbMateKey = ''; orbMateAt = 0; badgeKey = '';
    orbMate(Date.now());
  }, true);
  const undockUp = (e) => {
    if (!undock || (e.pointerId !== undefined && e.pointerId !== undock.id)) return;
    const u = undock;
    undock = null;
    // Cancelled: this window lets the pointer through once the drop is out, and loses it; main sees
    // the button let go itself (Orb.move, grabbed).
    if (u.sent) { if (e.type === 'pointerup') desk.send('isle:undock-drop'); }
    else if (peel && !peel.torn) peelBack();
    else if (e.type === 'pointerup' && !open) { entered = true; setOpen(true); }
  };

  // ---- Peeling the bar off the top ----
  // Pulled down, the bar narrows and sags toward the pointer and a drop hangs off it on a neck that
  // thins the further it goes. Far enough, the neck snaps: the drop is the orb (windows.js, already
  // under the pointer) and what is left of the bar runs up into the top and is gone. Let go before
  // that, it springs back into the bar. Drawn on a canvas over the shell, which hides meanwhile.
  const PEEL_TEAR = 74;
  const peelCv = document.createElement('canvas');
  peelCv.className = 'peel';
  document.body.append(peelCv);
  const peelCx = peelCv.getContext('2d');
  let peel = null; // { x0, y0, px, py, k, torn, back, ... }
  const peelEase = (t) => (t <= 0 ? 0 : t >= 1 ? 1 : 1 - (1 - t) ** 3);
  // Where the pointer has the bar: true once it tears.
  function peelAt(u, x, y) {
    if (!peel) {
      // sx/sy: the window's place on the screen as it started; the window may move (orb mode)
      // before this is done, and the drawing stays where the bar was.
      peel = { x0: u.x, y0: u.y, px: x, py: y, k: 0, torn: 0, back: 0, sx: window.screenX, sy: window.screenY, mid: mid(), handoff: 0 };
      shell.style.visibility = 'hidden';
      document.querySelector('.lobes')?.style.setProperty('visibility', 'hidden');
      requestAnimationFrame(peelFrame);
    }
    peel.px = x; peel.py = y;
    const pull = Math.hypot((x - peel.x0) * 0.55, Math.max(0, y - peel.y0));
    peel.k = Math.min(1, pull / PEEL_TEAR);
    if (peel.k < 1 || y < BAR.top + BAR.h + 26) return false;
    peel.torn = performance.now();
    ({ x: peel.bx, y: peel.by } = peelBlob());
    // Torn: the drop's own window takes over under the pointer at once (windows.js warmOrb keeps it
    // shown, clear). Nothing more is drawn here: main moves this window for orb mode right away, and
    // anything drawn would drop with it. The bar stays hidden until orb mode is on.
    const at = { x: peel.bx + peel.sx, y: peel.by + peel.sy };
    walkersEl.classList.add('peeling'); // its mate goes with the drop
    peelEnd();
    peel = { torn: 1, bx: at.x, by: at.y, sx: 0, sy: 0 };
    queueMicrotask(() => { peel = null; });
    document.body.classList.add('peel-gone');
    shell.style.visibility = ''; // the class holds it now
    document.querySelector('.lobes')?.style.removeProperty('visibility');
    // Orb mode never came (refused): the bar back.
    clearTimeout(peelShowTimer);
    peelShowTimer = setTimeout(() => { if (!orbMode) peelGoneEnd(); }, 3000);
    return true;
  }
  // Where the hanging drop is: under the pointer (the neck thinning behind it is the pull).
  const peelBlob = () => ({ x: peel.px, y: peel.py });
  function peelBack() {
    if (!peel) return;
    peel.back = performance.now();
    peel.kBack = peel.k;
  }
  // The bar and the hanging drop for pull k (0..1), the neck's far end at (bx, by).
  function peelShape(k, bx, by, { blob = true, barScale = 1, alpha = 1 } = {}) {
    const cx = peelCx;
    const e = peelEase(k);
    // Pulled, the whole bar gathers in toward the drop: by the snap it is hardly wider than it.
    const w = (2 * HALF - (2 * HALF - 64) * e) * barScale;
    const mx = peel.mid + (peel.px - peel.mid) * 0.3 * e;
    cx.globalAlpha = alpha;
    cx.fillStyle = '#000';
    // 瀏海 (isle.css .shell.notch): flush with the top, 39.5 high, only its lower corners rounded (14),
    // and so it stays as it gathers in, never a capsule that ends up a round dot at the top.
    const notch = shell.classList.contains('notch');
    const top = notch ? 0 : BAR.top, hh = (notch ? 39.5 : BAR.h) + 4 * e;
    if (w > 2) {
      const bh = hh * Math.min(1, barScale * 1.6);
      cx.beginPath();
      if (notch) { const r = Math.min(14, w / 2, bh); cx.roundRect(mx - w / 2, top, w, bh, [0, 0, r, r]); }
      else cx.roundRect(mx - w / 2, top, w, bh, Math.min(hh / 2, w / 2));
      cx.fill();
    }
    // The neck: a string of discs from the bar's underside down to the drop, thick where it leaves
    // the bar, thinnest in the middle, the drop round at the end.
    const ax = mx + (bx - mx) * 0.25, ay = top + hh - 9;
    const len = Math.hypot(bx - ax, by - ay);
    if (len < 1) return;
    const rTop = (26 - 10 * e) * Math.min(1, barScale * 1.4), rMid = 15 - 11 * e, rEnd = blob ? 13 + 9 * e : rMid;
    const n = Math.max(10, Math.ceil(len / 1.5));
    const qx = ax, qy = (ay + by) / 2; // the control point: it hangs, it doesn't run straight
    for (let i = 0; i <= n; i++) {
      const t = i / n, u = 1 - t;
      const x = u * u * ax + 2 * u * t * qx + t * t * bx, y = u * u * ay + 2 * u * t * qy + t * t * by;
      const r = rMid + (rTop - rMid) * u ** 3 + (rEnd - rMid) * t ** 4;
      if (r <= 0.3) continue;
      cx.beginPath(); cx.arc(x, y, r, 0, Math.PI * 2); cx.fill();
    }
  }
  // The mates on the bar are drawn into the drop as it is pulled: toward it, smaller and fainter, and
  // all but gone by the time it tears (then hidden, before main moves this window off as the card).
  // Let go too soon, they come back out with the bar.
  function suckMates(k, tx, ty) {
    const m = peelEase(k) ** 1.4;
    for (const v of views.values()) {
      if (!m) { v.pic.style.transform = ''; v.pic.style.opacity = ''; v.badge.style.opacity = ''; continue; }
      const r = v.el.getBoundingClientRect();
      const w = v.pic.offsetWidth, h = v.pic.offsetHeight;
      const dx = (tx - (r.left + w / 2)) * m, dy = (ty - (r.top + h / 2)) * m;
      v.pic.style.transform = `translate(${dx.toFixed(1)}px, ${dy.toFixed(1)}px) scale(${(1 - 0.7 * m).toFixed(3)})`;
      v.pic.style.opacity = String(Math.max(0, 1 - m * 1.15).toFixed(3));
      v.badge.style.opacity = String(Math.max(0, 1 - m * 2).toFixed(3));
    }
  }
  function peelFrame(now) {
    if (!peel) return;
    const dpr = devicePixelRatio || 1;
    const W = Math.round(innerWidth * dpr), H = Math.round(innerHeight * dpr);
    if (peelCv.width !== W || peelCv.height !== H) { peelCv.width = W; peelCv.height = H; }
    peelCx.setTransform(1, 0, 0, 1, 0, 0);
    peelCx.clearRect(0, 0, W, H);
    peelCx.setTransform(dpr, 0, 0, dpr, 0, 0);
    let done = false;
    if (peel.torn) {
      // Snapped: the drop is the orb now (a moment of it here while that window comes up); the stub
      // runs back up into what is left of the bar, which draws in to nothing at the top.
      const t = (now - peel.torn) / 150;
      const e = peelEase(t);
      const mx = peel.mid + (peel.px - peel.mid) * 0.3;
      const stubY = BAR.top + BAR.h + (peel.by - BAR.top - BAR.h) * 0.45 * (1 - e) ** 2;
      peelShape(1, mx + (peel.bx - mx) * 0.25 * (1 - e), stubY, { blob: false, barScale: 1 - e, alpha: 1 });
      // The drop itself until its own window is up (and a beat more, so there is never a gap).
      const drop = !peel.handoff && now - peel.torn < 700;
      if (drop) { peelCx.globalAlpha = 1; peelCx.beginPath(); peelCx.arc(peel.px, peel.py, 22, 0, Math.PI * 2); peelCx.fill(); }
      done = t >= 1 && !drop;
    } else if (peel.back) {
      // Let go too soon: it springs back into the bar, a little past it and back.
      const t = (now - peel.back) / 420;
      const s = Math.exp(-5 * t) * Math.cos(9 * t); // 1 -> 0, one small overshoot
      const k = peel.kBack * Math.max(-0.12, s);
      const f = Math.max(0, s);
      const b = peelBlob();
      const bx = peel.x0 + (b.x - peel.x0) * f, by = peel.y0 + (b.y - peel.y0) * f;
      peelShape(Math.max(0, k), bx, by);
      suckMates(t >= 1 ? 0 : Math.max(0, k), bx, by);
      done = t >= 1;
    } else { const b = peelBlob(); peelShape(peel.k, b.x, b.y); suckMates(peel.k, b.x, b.y); }
    peelCx.globalAlpha = 1;
    if (!done) { requestAnimationFrame(peelFrame); return; }
    peelCx.setTransform(1, 0, 0, 1, 0, 0);
    peelCx.clearRect(0, 0, peelCv.width, peelCv.height);
    const torn = peel.torn;
    peel = null;
    // Torn off: the bar stays hidden until the island is in orb mode (no bar flashing back first).
    if (!torn || orbMode) peelShow();
    else { clearTimeout(peelShowTimer); peelShowTimer = setTimeout(peelShow, 2000); }
  }
  let peelShowTimer = 0;
  function peelEnd() {
    peelCx.setTransform(1, 0, 0, 1, 0, 0);
    peelCx.clearRect(0, 0, peelCv.width, peelCv.height);
    peel = null;
  }
  function peelGoneEnd() { document.body.classList.remove('peel-gone'); }
  function peelShow() {
    clearTimeout(peelShowTimer);
    if (peel) return;
    shell.style.visibility = '';
    document.querySelector('.lobes')?.style.removeProperty('visibility');
    walkersEl.classList.remove('peeling');
    suckMates(0);
  }
  for (const t of ['pointerup', 'pointercancel']) document.addEventListener(t, undockUp, true);
  document.addEventListener('mousemove', (e) => pointer(e.clientX, e.clientY, false, !!(e.buttons & 1)));
  // Pick a mate up: it follows the pointer along the island's edge until let go.
  const mateAt = (x, y) => [...views.values()].reverse().find((v) => {
    if (v.el.classList.contains('hidden') || v.el.classList.contains('faded') || v.leaving) return false;
    const r = v.pic.getBoundingClientRect();
    return x >= r.left - 4 && x <= r.right + 4 && y >= r.top - 4 && y <= r.bottom + 4;
  });
  walkersEl.addEventListener('pointerdown', (e) => {
    if (open || e.button !== 0) return;
    const v = mateAt(e.clientX, e.clientY);
    if (!v) return;
    e.preventDefault();
    dragId = v.id;
    v.air = false; // caught on the way down: back in the hand
    v.startle = 0;
    pointerAt = { x: e.clientX, y: e.clientY };
    walkersEl.classList.add('grab'); // the layer itself takes the mouse while one is carried
    walkersEl.setPointerCapture(e.pointerId);
  });
  const letGo = () => {
    walkersEl.classList.remove('grab');
    // Handed to the room's sheet: let go there (main says where the pointer is).
    if (handing) { handing = null; desk.send('carry', { op: 'up' }); }
    if (!dragId) return;
    // Off with the hand's speed (not faster than a hand goes), to fall back onto the edge.
    const v = views.get(dragId);
    if (v) {
      v.air = true;
      v.vx = Math.max(-2200, Math.min(2200, v.vx || 0));
      v.vy = Math.max(-2200, Math.min(2200, v.vy || 0));
      // Thrown (not just put down): off they go with a shout, and say so again once down.
      v.thrown = Math.hypot(v.vx, v.vy) > 700;
      if (v.thrown) quipFor(v, '咻～！', 'Wheee!', 900);
      // Thrown, or swung about hard just now: knocked over on landing (carryStep).
      v.dizzy = v.thrown || Date.now() - (v.whoaAt || 0) < 1500;
      v.flingDir = Math.sign(v.vx) || v.dir || 1;
    }
    dragId = null;
    const p = pointerAt;
    if (p) pointer(p.x, p.y);
  };
  walkersEl.addEventListener('pointermove', (e) => {
    if (dragId) pointerAt = { x: e.clientX, y: e.clientY };
    if (handing) { desk.send('carry', { op: 'move' }); return; }
    // The room out: dragged onto its window (or down off the island), main hands them over to it.
    const v = dragId && roomOpen ? views.get(dragId) : null;
    if (v) desk.send('carry', { op: 'hover', id: v.id, dir: v.dir, sw: v.sw ? { a: v.sw.a, w: v.sw.w } : null, k: unit(1) / (window.devicePixelRatio || 1) });
  });
  walkersEl.addEventListener('pointerup', letGo);
  walkersEl.addEventListener('pointercancel', letGo);
  window.addEventListener('blur', letGo);
  // While open, ask where the pointer is: mouse moves stop coming once it is over another window.
  let polling = false;
  async function poll() {
    if (polling) return;
    polling = true;
    while ((!orbMode && compact) || dwell || open || told.speaking || Date.now() < liftUntil || heldFrom || Date.now() < nearUntil) {
      const p = await desk.invoke('isle:cursor').catch(() => null);
      if (p) pointer(p.x, p.y, true, p.down);
      await new Promise((r) => setTimeout(r, compact && !open && !dwell ? 100 : 50));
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
  window.addEventListener('resize', () => build());
  // Right-click on the card: change your character, edit the layout, quit.
  shell.addEventListener('contextmenu', async (e) => {
    if (!open || e.target.closest('input, textarea')) return;
    e.preventDefault();
    const owned = new Set(progress?.owned || []);
    const mine = settings?.characters?.user?.skin;
    const skins = (window.Catalog?.ITEMS || []).filter((i) => i.type === 'skin' && owned.has(i.id))
      .map((i) => ({ id: i.id.slice(5), label: i.name, on: i.id.slice(5) === mine }));
    const pick = await desk.invoke('isle:menu', { skins, words: { character: L('換角色', 'Character'), edit: L('編輯版面', 'Edit Layout'), quit: L('結束 Deskmates', 'Quit Deskmates') } }).catch(() => null);
    if (pick === 'edit') editLayout();
    else if (pick === 'quit') desk.invoke('app:quit');
    else if (pick?.startsWith('skin:')) desk.invoke('equip', { target: 'user', skin: pick.slice(5) });
  });

  // ---- The loop -----------------------------------------------------------------

  // Every frame while something on screen moves (a mate walking, the card open); with all of it still,
  // or as the ball with its card shut (nothing of this window shows), 15 steps a second do: the
  // clock, a mate's breathing, whoever starts walking next.
  let last = performance.now();
  let lobeKey = '';
  let stirred = false; // a mate changed place this step (drawWalker)
  let calm = false;
  let calmTimer = 0;
  let busyAt = 0;
  function wake() {
    if (!calm) return;
    calm = false;
    clearTimeout(calmTimer);
    requestAnimationFrame(frame);
  }
  function frame(t) {
    const dt = Math.min(calm ? 0.1 : 0.05, (t - last) / 1000);
    last = t;
    const now = Date.now();
    // first: one bad frame must not stop the island for good
    if (calm) calmTimer = setTimeout(() => frame(performance.now()), 66);
    else requestAnimationFrame(frame);
    stirred = false;
    told.step(dt);
    stepWalkers(dt, now);
    stepWallet(now);
    if (open || dragId || told.speaking || (told.hush > 0 && !orbMode) || airborne() || bubbling() || editing || (stirred && !orbMode) || (orbMode && orbMotion.value > 0.002)) busyAt = now;
    calm = now - busyAt > 400;
    if (open) for (const p of parts) if (p.page === page) p.update(now);
    // Music starting or stopping changes what the home page holds.
    const slots = musicSlots();
    if (slots !== slotKey) {
      if (slotKey) {
        if (open && document.startViewTransition && bodyEl.querySelector('.page.on > [data-e]')) relay(() => build(true), { stay: [...bodyEl.querySelectorAll('.page.on > [data-e]')].map((el) => el.dataset.e) });
        else build();
      }
      slotKey = slots;
    }
    drawTabs();

    // The lobes: battery left, clock right (the pomodoro's countdown while it runs).
    const f = user()?.focus;
    const b = power();
    const right = f ? `${mss(pomoLeft(f, now))}|${f.phase}` : barTime(new Date(now));
    const key = `${b?.pct}|${b?.charging}|${right}|${told.kind}`;
    if (key !== lobeKey) {
      lobeKey = key;
      const tint = b?.charging ? 'color:var(--green)' : b && b.pct <= 20 ? 'color:var(--red)' : 'color:var(--label)';
      $('lobe-left').innerHTML = b ? `${ic(batterySym(b.pct, b.charging), tint)}<span class="num">${b.pct}%</span>` : '';
      const color = f ? `color:${pomoColor(f)}` : '';
      $('lobe-right').innerHTML = f ? `<span style="display:flex;gap:3px;align-items:center;${color}">${ic(f.phase === 'break' ? 'cup' : 'timer')}${right.split('|')[0]}</span>` : right;
      $('lobe-right').innerHTML += told.ring(); // a newer version
    }
    if (orbMode) orbBadge(f, b, now);
  }

  // The orb has no room for the lobes or the walkers, so the bead carries the gist: the pomodoro as a
  // ring along its rim, the AI in its eyes (looking about while it works, amber while it waits for
  // you), a red dot for a low battery, and the numbers in its tooltip.
  let badgeKey = '';
  function orbBadge(f, b, now) {
    const zh = lang() !== 'en';
    const ai = actors.filter((a) => a.kind === 'ai' && a.state !== 'leaving');
    const mood = ai.some((a) => a.state === 'wait') ? 'wait' : ai.some((a) => a.state === 'work') ? 'work' : '';
    const low = !!b && !b.charging && b.pct <= 20;
    const ring = f && f.total ? Math.max(0, Math.min(1, (f.endsAt - now) / f.total)) : null;
    const tip = [
      f && `${f.phase === 'break' ? (zh ? '休息' : 'Break') : (zh ? '專注' : 'Focus')} ${mss(pomoLeft(f, now))}`,
      mood && (mood === 'wait' ? (zh ? 'AI 在等你' : 'AI needs you') : (zh ? 'AI 工作中' : 'AI working')),
      b && `${zh ? '電量' : 'Battery'} ${b.pct}%${b.charging ? (zh ? '（充電中）' : ' (charging)') : ''}`,
    ].filter(Boolean).join(' · ');
    // The capsule beside the ball: the clock, or the pomodoro's countdown while it runs.
    const time = f ? mss(pomoLeft(f, now)) : barTime(new Date(now));
    // The card is over the bar it grew out of: until it is nearly back in, the bar stays out of sight.
    const out = open || orbMotion.value > 0.03;
    const key = `${ring === null ? '' : Math.round(ring * 400)}|${f?.phase}|${mood}|${low}|${tip}|${time}|${out}|${told.kind}|${Math.floor(now / (out ? 1000 : 30000))}`; // and again now and then: a reloaded orb starts blank
    if (key !== badgeKey) {
      badgeKey = key;
      const color = f ? getComputedStyle(document.body).getPropertyValue(f.phase === 'break' ? '--green' : '--accent-deep').trim() : '';
      desk.send('orb:badge', { ring, color, mood, low, tip, time, timing: f ? f.phase : '', open: out,
        up: told.kind, upColor: told.kind ? getComputedStyle(document.body).getPropertyValue({ done: '--green', failed: '--yellow' }[told.kind] || '--accent').trim() : '' });
    }
    orbMate(now);
  }

  // The mate standing on the ball: an AI that waits for you, else one at work, else you. Drawn here
  // (the sprites and the custom sheets live in this page) and sent as a small picture when it changes.
  const orbMateCanvas = document.createElement('canvas');
  let orbMateKey = '';
  let orbMateAt = 0;
  function orbMate(now) {
    if (now - orbMateAt < 120) return;
    const live = matesOn() ? actors.filter((a) => a.state !== 'leaving' && (a.place ?? 'isle') === 'isle') : []; // (not the ones in the room)
    const ai = live.filter((a) => a.kind === 'ai');
    const a = ai.find((x) => x.state === 'wait') || ai.find((x) => x.state === 'work') || live.find((x) => x.kind === 'user') || live[0];
    const state = !a ? '' : a.state === 'wait' ? 'wait' : a.state === 'done' ? 'done' : a.state === 'sleep' ? 'sleep' : 'idle';
    const pf = a && Common.poseFor({ ...a, state }, { moving: false, dragging: false, now, atStation: false });
    const key = a ? [a.id, a.skin, a.accessory, a.hue, pf.pose, pf.frame, window.devicePixelRatio, rev, Math.floor(now / 30000), Sprites.tick(a.skin, now, pf.pose, 'orb:' + a.id)].join('|') : '';
    if (key === orbMateKey) return;
    orbMateKey = key;
    orbMateAt = now;
    if (!a) { desk.send('orb:badge', { mate: null }); return; }
    drawMate(orbMateCanvas, { ...a, id: 'orb:' + a.id }, pf.pose, pf.frame, 1, 2 / 3, now);
    const dpr = window.devicePixelRatio || 1;
    desk.send('orb:badge', { mate: { src: orbMateCanvas.toDataURL(), w: orbMateCanvas.width / dpr, h: orbMateCanvas.height / dpr, rim: whole() / dpr, wait: a.state === 'wait', name: a.name || '' } });
  }

  // ---- Wiring -------------------------------------------------------------------

  desk.on('actors', (list) => {
    if ((orbMode || compact) && list.some(a => a.kind === 'ai' && a.state === 'wait' && !actors.some(old => old.id === a.id && old.state === 'wait'))) pulseLine();
    actors = list;
    syncActors();
  });
  desk.on('progress', (p) => { progress = p; });

  // In the air between the island and the room (main carry.js; the room's sheet draws them, room/carry.js).
  // Points are this window's own; main turns them into the sheet's.
  const k1 = () => unit(1) / (window.devicePixelRatio || 1); // points a mini pixel of a mate here
  const upInAir = (ids) => { actors = actors.map((a) => (ids.includes(a.id) ? { ...a, place: 'air' } : a)); };
  // Where the hand is over one drawn here with its middle at x and its picture's top at `top`, as the sheet
  // reckons (3.5 mini pixels down the head): the same pixels on both.
  const handAt = (x, top, size) => ({ x: Math.round(x - size.w / 2) + size.w / 2, y: Math.round(top) + size.rim + 3.5 * k1() });
  // Out of sight here (the card is open, or it is the ball): they come out of the island and go into it, by its
  // 房間 button with the card open. The middle of that; the ball's own place main knows.
  function inside() {
    const b = homeBoxes();
    if (b?.orb) return { orb: true, in: true };
    const r = b?.button || b?.island;
    return { in: true, x: r ? r.x + r.w / 2 : mid(), y: r ? r.y + r.h / 2 : FEET / 2 };
  }
  // The room opening: they all go up from where they stand (or out of the island, if they can't be seen).
  // Where their hands are, and which way they face.
  function takeOff(ids) {
    const size = mateSize();
    const seen = matesOn() && !orbMode && !open;
    const out = [];
    for (const id of ids) {
      const v = views.get(id);
      let at = null;
      if (v) {
        if (seen && !v.leaving && !v.el.classList.contains('hidden') && !v.el.classList.contains('faded')) {
          at = { ...handAt(mid() + v.x, restOf(v, size) + (v.dy || 0), size), dir: v.dir };
          standIns.set(id, v.el);
          v.el.classList.add('faded'); // (it takes no clicks)
          setTimeout(dropStandIn, 700, id, v.el);
        } else v.el.remove();
        if (dragId === id) { dragId = null; walkersEl.classList.remove('grab'); }
        views.delete(id);
      }
      out.push({ id, dir: 1, k: k1(), ...(at || inside()) });
    }
    upInAir(ids);
    return out;
  }
  // Where one coming back from the room stands: near x (this window's), or the i-th of the ones flying back
  // as it closes, sides in turn, side by side, the later ones farther out; out past the island, on the screen
  // (the Mac's IslandController landing). The card open, they go into it and stand there once it closes; the
  // ball, and the seventh AI on (only six stand here), just into it. Nowhere with the mates off.
  function landingSpot(id, x, i) {
    if (!matesOn()) return null;
    if (orbMode && !open) return { orb: true, k: k1() };
    const ai = actors.filter((a) => a.kind === 'ai').findIndex((a) => a.id === id);
    const size = mateSize();
    const w = size.w;
    const inner = HALF + w / 2 + 2;
    const outer = Math.max(inner + 40, Math.min(mid(), window.innerWidth - mid()) - w / 2 - 6);
    const step = w + 4;
    const rank = Math.floor(i / 2) % (Math.floor((outer - inner) / step) + 1);
    let at = i >= 0 ? (i % 2 === 0 ? 1 : -1) * (inner + 6 + step * rank) : x - mid();
    at = Math.max(-outer, Math.min(outer, at));
    if (Math.abs(at) < inner) at = (at < 0 ? -1 : 1) * inner;
    if (open || orbMode || ai >= 6) { const p = inside(); return { x: at, hx: p.x, hy: p.y, k: k1(), in: true }; }
    const h = handAt(mid() + at, restTop(size) + (sinks.get(id) || 0), size);
    return { x: at, hx: h.x, hy: h.y, k: k1() };
  }
  // Where a closing window shrinks into (main carry.js home): the island as it is on the screen, and its
  // 房間 button with the card open; as a ball (the card away), the ball's window has it.
  function homeBoxes() {
    if (orbMode && !open) return { orb: true };
    const box = (el) => {
      const r = el?.getBoundingClientRect();
      return r && r.width > 0 && r.height > 0 ? { x: r.left, y: r.top, w: r.width, h: r.height } : null;
    };
    const island = getComputedStyle(shell).visibility === 'hidden' ? null : box(shell); // (compact: no bar to be seen)
    return island ? { island, button: open ? box(tabsEl.querySelector('[data-room]')) : null } : null;
  }
  desk.on('carry', (m) => {
    if (!m || typeof m !== 'object') return;
    const reply = (data) => desk.send('carry', { op: 'reply', req: m.req, data });
    if (m.op === 'taken') {
      // Handed over: gone from here; the pointer still moves them (let go already: let go there now).
      const v = views.get(m.id);
      if (v) { v.el.remove(); views.delete(m.id); }
      upInAir([m.id]);
      if (dragId === m.id) { dragId = null; handing = m.id; } else desk.send('carry', { op: 'up' });
    } else if (m.op === 'takeoff') reply(takeOff(Array.isArray(m.ids) ? m.ids : []));
    else if (m.op === 'spot') reply(landingSpot(String(m.id || ''), +m.x || 0, Number.isInteger(m.i) ? m.i : -1));
    else if (m.op === 'gone' && Array.isArray(m.ids)) m.ids.forEach((id) => dropStandIn(id));
    else if (m.op === 'home') reply(homeBoxes());
    else if (m.op === 'land' && m.id && Number.isFinite(m.x)) { landings.set(m.id, { x: m.x, dir: m.dir < 0 ? -1 : m.dir > 0 ? 1 : 0 }); wake(); }
  });
  const useLooks = (s) => {
    Sprites.useCustoms(s.characters?.customs);
    Sprites.useDrawings(s.characters?.drawings);
    Sprites.useFits(s.characters?.fits);
    rev += 1;
  };
  let matesWere = true;
  desk.on('settings', (s) => {
    const relang = s.language !== settings?.language;
    settings = s;
    Common.setLang(lang());
    updateEdgeGuide();
    useLooks(s);
    applyLook();
    told.redraw(); // another language
    if (loadLayout() || relang || matesWere !== matesOn()) { tabsKey = ''; build(); }
    if (matesWere !== matesOn()) { matesWere = matesOn(); syncActors(); }
  });
  // IslandController.say: what the engine has to say (a level up, an achievement, the focus reward,
  // the daily check-in, a new character, the save swapped for another computer's, the pomodoro) opens
  // the card on the clock and says it there for 4 s. One at a time (a level up and an achievement
  // often come together), a short pause between; while nobody can see the island (main windows.js
  // tellUnseen), while it is moving screens, or the card is open on a page without the clock (you are
  // looking at something else), it waits.
  // As a ball or tucked away the island only pulses for these, and they are read when it is opened; what is
  // `loud` (an AI done, or waiting for you: main session-notice.js) opens the card there too.
  const sayQueue = []; // { text, loud }
  let saying = false;
  let sayRetry = null;
  let unseen = false;
  function say(text, loud = false) {
    if (!text || (message?.text === text && message.until > Date.now()) || sayQueue.some((m) => m.text === text) || sayQueue.length >= 5) return;
    sayQueue.push({ text, loud });
    sayNext();
  }
  function sayNext() {
    if (saying || !sayQueue.length) return;
    const small = (orbMode || compact) && !open;
    if (small && !unseen && !sayQueue.some((m) => m.loud)) {
      message = { text: sayQueue.pop().text, until: Date.now() + 10000 };
      sayQueue.length = 0;
      pulseLine();
      return;
    }
    const clockPage = pagesNow().find((p) => p.els.includes('clock'));
    const away = open && clockPage && page !== clockPage.id && !message;
    if (unseen || shell.classList.contains('swap-out') || shell.classList.contains('swap-in') || away || dragId || window.IsleShot?.picking() || window.IsleShot?.recording()) {
      clearTimeout(sayRetry);
      sayRetry = setTimeout(sayNext, 1000);
      return;
    }
    saying = true;
    const { text } = sayQueue.splice(small ? sayQueue.findIndex((m) => m.loud) : 0, 1)[0];
    // One the ball pulsed for and nobody has read yet comes after it, not lost under it.
    if (small && message?.until > Date.now()) sayQueue.push({ text: message.text, loud: false });
    message = { text, until: Date.now() + 4000 };
    if (clockPage && page !== clockPage.id) go(clockPage.id);
    setOpen(true);
    pop();
    setTimeout(() => {
      if (message?.text === text) message = null;
      setTimeout(() => { saying = false; sayNext(); }, 400);
    }, 4000);
  }
  desk.on('fx', (f) => {
    if (f.type === 'input') { Common.pressed(); return; }
    if (f.type === 'coins') gainAt(f);
    if (f.type === 'bug') bugAt(f);
    if (f.type === 'chest') parcelAt(f);
    if (f.type === 'chest-open' || f.type === 'chest-gone') dropCritter(f.id);
    if (f.type === 'toast' && f.text) say(f.text);
    if (f.type === 'announce') {
      const gain = f.coins > 0 ? L(`（+${f.coins} 金幣）`, ` (+${f.coins} coins)`) : '';
      say(f.kind === 'focusDone' ? L(`專注完成${gain}，休息 ${f.minutes} 分鐘`, `Focus done${gain}. Take ${f.minutes} minutes off`)
        : f.kind === 'breakDone' ? L('休息結束，回來吧', "Break's over") : f.text, !!f.loud);
    }
  });
  desk.on('power', (p) => { hasBattery = p.hasBattery; peripherals = p.peripherals || []; });
  desk.on('update', (say) => { updateSaid = true; told.set(say); drawStatus(); wake(); poll(); });
  desk.on('isle', (s) => {
    if (s.glass) { showGlass(s.glass); return; }
    if (s.unityState) { unityNow = s.unityState; drawStatus(); return; }
    if (s.unitySaid) {
      // As a ball or tucked away nobody stands here to say it: only an error is told, the quiet way.
      // (An error stays longer: a mate caught behind the island has to walk out with it first.)
      if (!orbMode && !compact) unitySaid = { text: s.unitySaid.text, until: Date.now() + (s.unitySaid.error ? 8000 : 3000) };
      else if (s.unitySaid.error) say(s.unitySaid.text);
      return;
    }
    if ('unseen' in s) { unseen = s.unseen; return; }
    if ('orbCenter' in s) {
      orbCenter = s.orbCenter;
      orbAnchorY = s.anchorY ?? 0;
      cardOffset = orbCenter == null ? 0 : s.cardOffset ?? 0;
      orbMotion.bar(s.orbBar);
      shell.style.setProperty('--orb-card-top', `${cardOffset + cardTop()}px`);
      if (orbCenter == null) shell.style.removeProperty('left');
      layout();
      return;
    }
    // Moving to another screen (following the mouse): the mates hide behind the island, the island
    // shrinks to a point here; on the new screen it grows from a point with a little overshoot and
    // the mates come back out.
    if (s.dismiss) { setOpen(false); setIgnore(true); if (s.dismiss === 'drag') orbMotion.cut(); return; }
    if (s.orbHover) {
      if (!orbMode) return;
      if (s.orbHover === 'enter' && (!open || orbPreview)) {
        orbPreview = true;
        orbLeaveAt = 0;
        setOpen(true);
        if (!open) orbPreview = false;
      } else if (orbPreview && s.orbHover === 'leave') orbLeaveAt = Date.now() + 400;
      return;
    }
    if (s.peelHandoff) { if (peel && !peel.handoff) peel.handoff = performance.now(); return; }
    if (s.orbToggle) {
      pinned = !open || orbPreview;
      orbPreview = false;
      setOpen(pinned);
      return;
    }
    if ('compact' in s) {
      if (compact === s.compact && orbMode === !!s.orbMode) return;
      // Back from the drop (windows.js dockIfAtTop): the drop has already turned into the bar right
      // here, so the bar just is, without its own way in from the orb card's shape on top of that.
      if (orbMode && !s.orbMode) {
        document.body.classList.add('docked-now');
        requestAnimationFrame(() => requestAnimationFrame(() => document.body.classList.remove('docked-now')));
        // The drop lands in the middle of the top and spreads out into the bar, past it and back.
        if (!matchMedia('(prefers-reduced-motion: reduce)').matches) {
          shell.animate([
            { transform: 'translateX(-50%) scale(0.17, 1.12)' },
            { transform: 'translateX(-50%) scale(1.09, 0.8)', offset: 0.32 },
            { transform: 'translateX(-50%) scale(0.96, 1.08)', offset: 0.58 },
            { transform: 'translateX(-50%) scale(1.02, 0.97)', offset: 0.8 },
            { transform: 'translateX(-50%) scale(1, 1)' },
          ], { duration: 340, easing: 'ease-out' });
        }
        // The bar is drawn over the drop now: its window can go (windows.js 'isle:docked').
        requestAnimationFrame(() => desk.send('isle:docked'));
        // Whoever rode the drop up (you) hops off it right at the bar's end, on the side it came from,
        // rather than turning up wherever they last stood.
        const me = [...views.values()].find((x) => x.actor.kind === 'user');
        if (me && me.id !== dragId && !me.leaving) {
          const side = me.x < 0 ? -1 : 1;
          Object.assign(me, { x: side * (HALF + mateSize().w / 2 + 6), dir: side, air: true, vx: side * 140, vy: -420, dy: -1,
            goal: null, mode: 'idle', timer: 1.2, thrown: false, dizzy: false, slide: 0, knockUntil: 0, fall: 0, trail: [] });
          wake();
        }
      }
      orbMode = !!s.orbMode;
      // Torn off the top: orb mode moves this window (under the drop's card), so what is drawn here
      // would land in the wrong place. The drop is its own window by now: stop drawing at once.
      if (orbMode && peel?.torn) peelEnd();
      if (orbMode) peelShow(); // the bar may show again, as orb mode has it
      if (!orbMode) peelGoneEnd();
      if (!orbMode) orbPreview = false;
      compact = s.compact;
      if (!orbMode && compact && !pinned) setOpen(false);
      updateLine();
      if (compact) poll();
      return;
    }
    if (s.swap === 'out') {
      message = null;
      sticky = false;
      setOpen(false);
      setIgnore(true);
      shell.classList.remove('swap-in');
      shell.classList.add('swap-out');
      walkersEl.classList.add('swap');
      return;
    }
    if (s.swap === 'in') {
      shell.classList.remove('swap-out');
      void shell.offsetWidth; // restart the animation
      shell.classList.add('swap-in');
      setTimeout(() => walkersEl.classList.remove('swap'), 260);
      setTimeout(() => shell.classList.remove('swap-in'), 600);
      return;
    }
    // The shortcut: open and stay open until it is pressed again or you click somewhere else.
    if (s.hotkey) {
      if (open && pinned) { pinned = false; setOpen(false); } else { pinned = true; setOpen(true); setIgnore(false); }
      return;
    }
    // (Who stands by the island and who is in the room is main's: carry.js, each actor's `place`.)
    roomOpen = !!s.roomOpen;
    drawTabs();
  });
  window.addEventListener('blur', () => {
    if (!pinned) return;
    pinned = false;
    setOpen(false);
  });
  // "Change character…" and friends: the card opens on that page and waits for the mouse.
  desk.on('dock:open', ({ pane, tab }) => {
    sticky = true;
    entered = false;
    go(pane === 'settings' ? 'settings' : pane === 'route' ? 'route' : 'mates', tab);
    setOpen(true);
  });

  // For DESKMATES_DEBUG_ISLE steps: open the card on a page and keep it open (as a menu would).
  window.isleDebug = {
    show(id) {
      sticky = true;
      entered = false;
      // 'home', or an element's name for the page that holds it.
      go(id === 'home' ? homeId() : pagesNow().find((p) => p.els.includes(id))?.id || id);
      setOpen(true);
      return id;
    },
    edit: (on = true) => { if (on) { startEdit(); entered = false; } else endEdit(); return on; },
  };

  // The screenshot cell came later: a layout of your own gets it once, on the tray's page when it
  // fits there, else a page of its own; taken off after that, it stays off (Config.swift shotPlaced).
  function placeShot() {
    const isl = settings?.island || {};
    if (isl.shotPlaced) return;
    const l = Array.isArray(isl.layout) && isl.layout.length ? isl.layout.map((p) => [...p]) : null;
    if (l && !l.some((p) => p.includes('shot'))) {
      const room = CARD.width - CARD.pad * 2;
      const need = (els) => els.reduce((n, e) => n + (MIN[e] || 250), 0) + CARD.gap * Math.max(0, els.length - 1);
      const i = l.findIndex((p) => p.includes('tray'));
      if (i >= 0 && need([...l[i], 'shot']) <= room) l[i].push('shot'); else l.push(['shot']);
      settings.island = { ...isl, layout: l, shotPlaced: true };
    } else settings.island = { ...isl, shotPlaced: true };
    setIsland({});
  }

  // Layouts saved before the mates were an element of their own: they get a page of their own at the
  // end (Config.swift, tabs + mates), once; taken off after that, they stay off.
  function placeMates() {
    const isl = settings?.island || {};
    if (isl.matesPlaced) return;
    const l = Array.isArray(isl.layout) && isl.layout.length ? isl.layout.map((p) => [...p]) : null;
    if (l && !l.some((p) => p.includes('mates'))) l.push(['mates']);
    settings.island = { ...isl, ...(l ? { layout: l } : {}), matesPlaced: true };
    setIsland({});
  }

  desk.invoke('init').then((init) => {
    windowsPlatform = init.platform === 'win32';
    document.body.classList.toggle('win-glass', windowsPlatform);
    settings = init.settings;
    progress = init.progress;
    actors = init.actors;
    hasBattery = init.power?.hasBattery ?? null;
    peripherals = init.power?.peripherals || [];
    hookOn = !!init.hooks?.installed;
    agentsOn = { codex: !!init.agents?.codex?.installed, agy: !!init.agents?.agy?.installed };
    applyLook();
    sysLang = init.systemLang || 'zh';
    updateEdgeGuide();
    if (init.settingsFile) settingsFile = init.settingsFile;
    version = init.version || '';
    if (!updateSaid) told.set(init.update);
    setTimeout(() => { settling = false; told.measure(); wake(); }, 1500); // once the island is up and its font loaded
    if (windowsPlatform) readAutostart();
    readHotkey();
    useLooks(settings);
    placeShot();
    placeMates();
    loadLayout();
    page = homeId() || 'settings';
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
