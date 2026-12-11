/* global desk, Sprites, Common */
// The island: mates walk beside a black capsule at the top of the screen; touching it grows the
// capsule into a card of pages. A copy of the macOS one (mac/Sources/Deskmates/Card): CardLayout and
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
    // arrow.triangle.2.circlepath
    sync: `<path d="M4.6 10.2A7.6 7.6 0 0 1 18 7.2" ${S} stroke-width="2"/><path d="M19.4 3.6v4.8h-4.8" ${S} stroke-width="2"/>`
      + `<path d="M19.4 13.8A7.6 7.6 0 0 1 6 16.8" ${S} stroke-width="2"/><path d="M4.6 20.4v-4.8h4.8" ${S} stroke-width="2"/>`,
    clock: '<path fill-rule="evenodd" d="M12 2a10 10 0 1 1 0 20a10 10 0 1 1 0-20zM11 5.5h2v7.5h-2zM13 11h4.6v2H13z"/>',
    sparkle: '<path d="M12 1.5C12.7 7.6 16.4 11.3 22.5 12C16.4 12.7 12.7 16.4 12 22.5C11.3 16.4 7.6 12.7 1.5 12C7.6 11.3 11.3 7.6 12 1.5Z"/>',
    // camera.viewfinder
    viewfinder: `<path d="M3.5 8V6a2.5 2.5 0 0 1 2.5-2.5h2M16 3.5h2A2.5 2.5 0 0 1 20.5 6v2M20.5 16v2a2.5 2.5 0 0 1-2.5 2.5h-2M8 20.5H6A2.5 2.5 0 0 1 3.5 18v-2" ${S} stroke-width="1.9"/><path d="M8.6 9.4h1.3l.9-1.3h2.4l.9 1.3h1.3c.6 0 1 .4 1 1v4.2c0 .6-.4 1-1 1H8.6c-.6 0-1-.4-1-1v-4.2c0-.6.4-1 1-1z" ${S} stroke-width="1.6"/><circle cx="12" cy="12.4" r="1.6" ${S} stroke-width="1.5"/>`,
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
    checkFill: '<path fill-rule="evenodd" d="M12 2a10 10 0 1 1 0 20a10 10 0 1 1 0-20zM10.6 16.4l6.5-6.6-1.5-1.5-5 5-2.3-2.3-1.5 1.5z"/>',
    ring: `<circle cx="12" cy="12" r="9" ${S} stroke-width="1.8"/>`,
    grid: '<rect x="3" y="3" width="7.8" height="7.8" rx="2"/><rect x="13.2" y="3" width="7.8" height="7.8" rx="2"/><rect x="3" y="13.2" width="7.8" height="7.8" rx="2"/><rect x="13.2" y="13.2" width="7.8" height="7.8" rx="2"/>',
    layers: `<rect x="3" y="3" width="18" height="7" rx="2" ${S} stroke-width="1.9"/><rect x="3" y="13" width="7.5" height="8" rx="2" ${S} stroke-width="1.9"/><rect x="13.5" y="13" width="7.5" height="8" rx="2" ${S} stroke-width="1.9"/>`,
    palette: '<path fill-rule="evenodd" d="M12 2.2c5.5 0 9.8 3.9 9.8 8.6 0 3-2.4 5.2-5.3 5.2h-1.8c-.9 0-1.5.7-1.5 1.5 0 .4.2.7.4 1 .3.3.4.7.4 1.1 0 .9-.7 1.6-1.7 1.6C6.6 21.2 2.2 16.9 2.2 11.7 2.2 6.4 6.6 2.2 12 2.2zM7 13.2a1.6 1.6 0 1 0 0-3.2a1.6 1.6 0 0 0 0 3.2zM9.4 8.6a1.6 1.6 0 1 0 0-3.2a1.6 1.6 0 0 0 0 3.2zM14.6 8.6a1.6 1.6 0 1 0 0-3.2a1.6 1.6 0 0 0 0 3.2zM17.4 12.6a1.6 1.6 0 1 0 0-3.2a1.6 1.6 0 0 0 0 3.2z"/>',
    globe: `<circle cx="12" cy="12" r="9.2" ${S} stroke-width="1.8"/><path d="M2.8 12h18.4M12 2.8c2.6 2.6 3.8 5.6 3.8 9.2s-1.2 6.6-3.8 9.2c-2.6-2.6-3.8-5.6-3.8-9.2S9.4 5.4 12 2.8z" ${S} stroke-width="1.8"/>`,
    capsule: '<rect x="2" y="7" width="20" height="10" rx="5"/>',
    command: `<path d="M9 9V6.5A2.5 2.5 0 1 0 6.5 9H17.5A2.5 2.5 0 1 0 15 6.5V17.5A2.5 2.5 0 1 0 17.5 15H6.5A2.5 2.5 0 1 0 9 17.5z" ${S} stroke-width="1.8"/>`,
    camera: `<path d="M3 8V5.5A2.5 2.5 0 0 1 5.5 3H8M16 3h2.5A2.5 2.5 0 0 1 21 5.5V8M21 16v2.5a2.5 2.5 0 0 1-2.5 2.5H16M8 21H5.5A2.5 2.5 0 0 1 3 18.5V16" ${S} stroke-width="1.9"/><circle cx="12" cy="12" r="3.4"/>`,
    clipboard: `<rect x="5" y="4" width="14" height="17" rx="2.5" ${S} stroke-width="1.8"/><rect x="8.5" y="2.5" width="7" height="3.5" rx="1.2"/><path d="M8.5 11h7M8.5 14.5h7M8.5 18h4" ${S} stroke-width="1.6"/>`,
    moon: '<path d="M14.5 3.2A8.6 8.6 0 1 0 20.8 15 7 7 0 0 1 14.5 3.2z"/><path d="M16 4h3.5L16 8h3.5M20 9.5h2.5L20 12.5h2.5" fill="none" stroke="currentColor" stroke-width="1.3" stroke-linejoin="round"/>',
    display: `<rect x="2.5" y="4" width="19" height="12.5" rx="2" ${S} stroke-width="1.8"/><path d="M8.5 20.5h7M12 16.5v4" ${S} stroke-width="1.8"/>`,
    activity: `<path d="M3 12h4l2.5-6 5 12 2.5-6h4" ${S} stroke-width="2"/>`,
    power: `<path d="M12 3v8.5M7.2 6.2a7.5 7.5 0 1 0 9.6 0" ${S} stroke-width="2"/>`,
    sun: `<circle cx="12" cy="12" r="4.2"/><path d="M12 2.5v2.4M12 19.1v2.4M2.5 12h2.4M19.1 12h2.4M5.3 5.3 7 7M17 17l1.7 1.7M5.3 18.7 7 17M17 7l1.7-1.7" ${S} stroke-width="1.9"/>`,
    cloud: '<path d="M7 19.5a5 5 0 0 1-.6-10A6.5 6.5 0 0 1 18.8 9.6 4.9 4.9 0 0 1 17.6 19.5z"/>',
    person: '<circle cx="12" cy="7.5" r="4"/><path d="M4 20c0-4.2 3.6-7 8-7s8 2.8 8 7c0 .6-.4 1-1 1H5c-.6 0-1-.4-1-1z"/>',
    xmark: `<path d="M6 6l12 12M18 6 6 18" ${S} stroke-width="4"/>`,
    plusFill: '<path fill-rule="evenodd" d="M12 2a10 10 0 1 1 0 20a10 10 0 1 1 0-20zM11 7h2v4h4v2h-4v4h-2v-4H7v-2h4z"/>',
    music: '<path d="M15.6 2.4c-.6.2-1 .7-1 1.3v10.8a4.6 4.6 0 0 0-2.4-.6c-2.3 0-4.1 1.5-4.1 3.4s1.8 3.4 4.1 3.4 4.1-1.5 4.1-3.4V8.6l3.4-1.1c.6-.2 1-.7 1-1.3V2.9c0-.7-.7-1.2-1.4-1z"/>',
    tray: '<path d="M3 13.2 5.4 5.6C5.7 4.6 6.6 4 7.6 4h8.8c1 0 1.9.6 2.2 1.6l2.4 7.6V18c0 1.1-.9 2-2 2H5c-1.1 0-2-.9-2-2zm2.2-.2h4.1a2.7 2.7 0 0 0 5.4 0h4.1L16.7 6.4H7.3z"/><rect x="8" y="7.5" width="8" height="1.6" rx=".8"/><rect x="7.4" y="10" width="9.2" height="1.6" rx=".8"/>',
    photo: `<rect x="6" y="2.8" width="15.4" height="12.4" rx="2.2" ${S} stroke-width="1.7"/><path d="M3.8 7.2v10.6c0 1.2 1 2.2 2.2 2.2h12.4" ${S} stroke-width="1.7"/><path d="M8.4 13.2l3.4-3.8 2.4 2.4 1.7-1.6 3.1 3"/><circle cx="16.6" cy="6.6" r="1.4"/>`,
    // dot.radiowaves.left.and.right
    radio: `<circle cx="12" cy="12" r="2.2"/><path d="M8.2 8.2a5.4 5.4 0 0 0 0 7.6M15.8 8.2a5.4 5.4 0 0 1 0 7.6M5.3 5.3a9.5 9.5 0 0 0 0 13.4M18.7 5.3a9.5 9.5 0 0 1 0 13.4" ${S} stroke-width="1.9"/>`,
    // sparkles
    sparkles: `<path d="M10 2.5l1.7 4.8 4.8 1.7-4.8 1.7L10 15.5l-1.7-4.8L3.5 9l4.8-1.7z"/><path d="M18 13l.95 2.05L21 16l-2.05.95L18 19l-.95-2.05L15 16l2.05-.95z"/>`,
    play: `<path d="M8 5.2v13.6a1 1 0 0 0 1.53.85l10.4-6.8a1 1 0 0 0 0-1.7L9.53 4.35A1 1 0 0 0 8 5.2z"/>`,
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
  // The row under the tabs: 176 high, 330 on the mates page, 280 for settings (roomBody).
  const BODY = { mates: 330, settings: 280 };
  let syncState = { available: false, on: false, status: 'idle' }; // 跨電腦同步 (its row is in the settings card)
  const WALK = 22; // px a second
  // Pages still shown as the old handbook page (until their own element is there).
  const FRAME = {};
  // What each page holds: Extras.swift's default layout. An element whose file isn't there is left out,
  // and a page left empty has no tab.
  const LAYOUT = [['music', 'clock', 'battery', 'ai'], ['tray', 'shot'], ['wallpaper'], ['pomodoro'], ['git'], ['mates']];
  // Element.info: each one's icon and name.
  const INFO = {
    music: ['music', '音樂', 'Music'], clock: ['clock', '時鐘', 'Clock'], battery: ['battery75', '電量', 'Battery'], ai: ['sparkle', 'AI', 'AI'], tray: ['tray', '托盤', 'Tray'],
    shot: ['viewfinder', '截圖', 'Screenshot'],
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
  const pagesNow = () => pagesModel.map((p) => ({ id: p.id, items: p.items, els: p.items.filter(available) })).filter((p) => p.els.length);
  const homeId = () => pagesNow()[0]?.id;
  // Element.min, Element.grow, Element.spare.
  const MIN = { music: 300, battery: 180, pomodoro: 190, git: 300, mates: 600, clock: 240, tray: 240, shot: 250, ai: 250, wallpaper: 250 };
  // Element.pref: how wide each would like to be; a page's natural width is these side by side.
  const PREF = { music: 300, battery: 180, pomodoro: 190, git: 340, mates: 600, clock: 240, tray: 320, shot: 260, ai: 280, wallpaper: 300 };
  const natural = (els) => els.reduce((s, e) => s + (PREF[e] || MIN[e] || 250), 0) + CARD.gap * Math.max(0, els.length - 1);
  const GROW = ['mates', 'git', 'ai', 'tray'];
  const SPARE = ['wallpaper', 'clock', 'pomodoro', 'battery', 'music'];

  const shell = $('shell');
  const orbMotion = createOrbMotion({ shell, rim: shell.querySelector('.orb-rim'), ink: shell.querySelector('.orb-ink'), content: shell.querySelector('.content') });
  // The orb card's glass: a snapshot of the screen behind the card (the main process takes it without
  // our own windows in it), blurred once here and pinned in place while the card moves over it.
  // Top right of the card (CardBody.unityChip): Unity compiling or in Play. Not when the card is too
  // narrow for it beside the island (the bubbles say it then).
  const statusEl = $('status');
  let unityNow = { compiling: false, playing: false };
  function drawStatus() {
    const room = half() - ISLAND.w / 2 - 12 - CARD.barPad;
    const want = room < 150 ? '' : unityNow.compiling ? 'compiling' : unityNow.playing ? 'playing' : '';
    if (statusEl.dataset.k === want) return;
    statusEl.dataset.k = want;
    statusEl.innerHTML = !want ? ''
      : want === 'compiling' ? `<div class="uchip">${ic('gear', 'color:var(--yellow)')}${esc(L('Unity 編譯中', 'Unity compiling'))}</div>`
        : `<div class="uchip">${ic('play', 'color:var(--green)')}${esc(L('Unity Play 中', 'Unity playing'))}</div>`;
  }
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
  // The card's width (CardLayout.fit, IslandController.contentWidth): every page as wide as the widest
  // one (Element.natural), at most 8 short of each screen edge; the settings card and editing the
  // layout at least the old 1060. The tabs sit left of the island when they fit (a little short:
  // the card grows for them), else they move to a row of their own under the island.
  const ROW_H = 26;
  const maxHalf = () => window.innerWidth / 2 - 8;
  let fitNow = { half: CARD.half, below: false };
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
  const HALF = BAR.half;
  const shownAt = (v, w) => Math.abs(v.x) + w / 2 > HALF - 2;
  let pointerAt = null; // { x, y } in the window, for mates to look at
  let dragId = null; // the mate held by the mouse (picked up from beside the island)

  function createView(actor) {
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
    const list = matesOn() ? actors.filter((a) => a.kind !== 'ai' || ++ai <= 6) : []; // off: all walk back in
    for (const a of list) {
      let v = views.get(a.id);
      if (!v && a.state === 'leaving') continue; // already gone back in
      v ||= createView(a);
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
    if (sleeping) { // away from the keyboard, or focusing: stand just outside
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
  const MARKS = { bang: ['o', 'o', 'o', '.', 'o'], check: ['....o', '...o.', 'o.o..', '.o...'] };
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
    g.fillStyle = kind === 'bang' ? '#FBB954' : '#91DB69';
    for (const [x, y] of cells) g.fillRect(x * u, y * u, u, u);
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

  function stepWalkers(dt, now) {
    const size = mateSize();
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
      if (!stepMate(v, dt, inner, outer, w, waiting ? slot : 0, v.asleep || hush, look)) {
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

  // Play pressed (music.js kick): your mate flies out from beside the island to just under the card,
  // big, cheering "HIT IT!" to the beat; when the card shuts it shrinks back to its place beside the
  // island and hops there.
  const HERO_K = 3;
  let hero = null;
  const heroFrom = (v, size) => ({ x: mid() + v.x, y: restOf(v, size) + size.h / 2, k: size.h });
  function heroPaint() {
    if (!hero) return;
    const { v, pic } = hero, a = v.actor, now = Date.now();
    const { pose, frame } = Common.poseFor({ ...a, state: 'done' }, { moving: false, dragging: false, now, atStation: false });
    const key = [a.skin, a.accessory, a.hue, pose, frame, window.devicePixelRatio, rev, Sprites.tick(a.skin, now)].join('|');
    if (key !== hero.key) {
      hero.key = key;
      const dpr = window.devicePixelRatio || 1, u = unit(HERO_K), o = Math.max(1, Math.round(u / 4));
      // Room above the head and either side, so a hat, a halo or a tail isn't cut off.
      const spill = Sprites.spill(a.skin) * u, padX = Math.max(spill, 6 * u), padY = 12 * u;
      const w = Sprites.MINI.W * u + 2 * padX, h = Sprites.MINI.H * u + padY;
      tmp.width = w; tmp.height = h;
      const t = tmp.getContext('2d');
      t.imageSmoothingEnabled = false;
      Common.drawMiniAt(t, u, padX, padY, a, pose, frame, 1, now);
      sil.width = w; sil.height = h;
      const s = sil.getContext('2d');
      s.drawImage(tmp, 0, 0);
      s.globalCompositeOperation = 'source-in';
      s.fillStyle = '#1C1C1C';
      s.fillRect(0, 0, w, h);
      pic.width = w + 2 * o; pic.height = h + 2 * o;
      pic.style.width = `${pic.width / dpr}px`;
      pic.style.height = `${pic.height / dpr}px`;
      const g = pic.getContext('2d');
      for (const [dx, dy] of [[o, 0], [-o, 0], [0, o], [0, -o]]) g.drawImage(sil, o + dx, o + dy);
      g.drawImage(tmp, o, o);
      hero.h = (Sprites.MINI.H * u) / dpr; // the mate itself, without the room above it
      hero.el.style.setProperty('--pad', `${(padY + o) / dpr}px`);
    }
    hero.raf = requestAnimationFrame(heroPaint);
  }
  function heroOut(v) {
    const size = mateSize();
    const side = v.x < 0 ? -1 : 1;
    if (!shownAt(v, size.w)) v.x = side * (HALF - size.w / 2 - 6);
    const el = document.createElement('div');
    el.className = 'hero';
    el.innerHTML = '<i class="hero-ring"></i><i class="hero-ring two"></i><div class="hero-body"><canvas></canvas><div class="hero-bub">🎶 HIT IT!</div></div>';
    document.body.append(el);
    hero = { v, el, pic: el.querySelector('canvas'), key: '', h: 0, raf: 0, back: null };
    v.el.style.visibility = 'hidden';
    heroPaint();
    // Where it stands: at the foot of the card, in front of it, its head over the card's bottom edge and
    // the rest below it (the card is what you are using: none of its middle is covered); no room under
    // it (a tall page), beside it, low down.
    const bottom = cardOffset + cardTop() + (open ? cardH() : 0);
    let at = { x: mid(), y: bottom + hero.h * 0.22 };
    if (at.y + hero.h / 2 > innerHeight - 8) {
      const side = mid() + half() + 40 + hero.h / 2 < innerWidth ? 1 : -1;
      at = { x: mid() + side * (half() + 24 + hero.h * 0.35), y: Math.max(hero.h / 2 + 50, Math.min(bottom, innerHeight - 8) - hero.h / 2) };
    }
    // The bubble out to the side of the head (above it, a hat or the top of the window would be in the way).
    el.querySelector('.hero-bub').style.transform = `translate(${Math.round(hero.h * 0.3)}px, ${Math.round(-hero.h * 0.28)}px)`;
    el.style.left = `${at.x}px`;
    el.style.top = `${at.y}px`;
    hero.at = at;
    const f = heroFrom(v, size), k = f.k / hero.h;
    // (Never turned: pixel art stays square. Stretched along the way and squashed on arrival instead.)
    const tr = (x, y, sx, sy = sx) => `translate(${(x - at.x).toFixed(1)}px, ${(y - at.y).toFixed(1)}px) scale(${sx}, ${sy})`;
    el.querySelector('.hero-body').animate([
      { transform: tr(f.x, f.y, k) },
      { transform: tr((f.x + at.x) / 2, Math.min(f.y, at.y) - 30, 0.6, 0.85), offset: 0.45 },
      { transform: tr(at.x, at.y, 1.22, 0.86), offset: 0.72, easing: 'ease-out' },
      { transform: tr(at.x, at.y, 0.94, 1.06), offset: 0.86 },
      { transform: tr(at.x, at.y, 1) },
    ], { duration: 620, easing: 'cubic-bezier(.3,.6,.4,1)' });
    // Shut before it is put away: back once the card has gone; else after a while by itself.
    hero.back = setTimeout(heroHome, 9000);
  }
  function heroHome() {
    if (!hero || hero.going) return;
    const h = hero;
    h.going = true;
    clearTimeout(h.back);
    const v = h.v, size = mateSize();
    const side = v.x < 0 ? -1 : 1;
    if (!shownAt(v, size.w)) v.x = side * (HALF - size.w / 2 - 6);
    const f = heroFrom(v, size), k = f.k / h.h, at = h.at;
    h.el.classList.add('going');
    const body = h.el.querySelector('.hero-body');
    const a = body.animate([
      { transform: 'translate(0, 0) scale(1)' },
      { transform: `translate(0, -24px) scale(1.08)`, offset: 0.25, easing: 'ease-in' },
      { transform: `translate(${(f.x - at.x).toFixed(1)}px, ${(f.y - at.y).toFixed(1)}px) scale(${k.toFixed(3)})` },
    ], { duration: 520, fill: 'forwards' });
    a.onfinish = () => {
      cancelAnimationFrame(h.raf);
      h.el.remove();
      if (hero === h) hero = null;
      v.el.style.visibility = '';
      // Landed beside the island: a little hop, still saying it.
      if (v.id !== dragId && !v.air && !v.leaving) Object.assign(v, { air: true, vx: 0, vy: -260, dy: -1, goal: null, thrown: false });
      quipFor(v, '🎶 HIT IT!', '🎶 HIT IT!', 1600);
      wake();
    };
  }
  window.addEventListener('isle:hitit', () => {
    const v = [...views.values()].find((x) => x.actor.kind === 'user');
    if (!v || hero || v.id === dragId || v.air || v.leaving) return;
    heroOut(v);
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
    const fade = v.up || !(v.leaving || v.arriving) ? 1 : Math.max(0, Math.min(1, (Math.abs(v.x) + size.w / 2 - (HALF - 2) + DEEP) / DEEP));
    if (v.arriving && fade >= 1 && !v.leaving) v.arriving = false;
    v.el.classList.toggle('hidden', fade <= 0);
    if (fade <= 0) return;
    // Asleep, walking, happy (done, waiting), else breathing (Helpers.swift matePose); hanging while up.
    const state = v.asleep ? 'sleep' : v.mode === 'cheer' || v.mode === 'hop' ? 'done' : 'idle';
    const { pose, frame } = Common.poseFor({ ...a, state }, { moving: v.mode === 'walk' && !v.asleep, dragging: !!v.up, now, atStation: false });
    // Tipped: swinging from the head while held, or knocked over about a foot (carryStep). Turned in
    // whole pixels (Common.drawMiniTilted), never the picture rotated.
    const tilt = v.fall ? { deg: v.fall, px: 14 + Math.sign(v.fall) * 7, py: Sprites.MINI.H * 2 }
      : Math.abs(v.ang || 0) >= 3 ? { deg: v.ang, px: 14, py: 12 } : null;
    v.tilt = tilt;
    const key = [a.skin, a.accessory, a.hue, pose, frame, v.dir, window.devicePixelRatio, rev, Sprites.tick(a.skin, now),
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
      }
    }
    const top = restOf(v, size) + (v.dy || 0) + (v.mode === 'startle' ? -5 : 0);
    const at = `translate(${Math.round(mid() + v.x - size.w / 2)}px, ${Math.round(top)}px)`;
    if (at !== v.at) { v.at = at; v.el.style.transform = at; stirred = true; }
    const op = fade >= 1 ? '' : fade.toFixed(2);
    if (op !== v.fade) { v.fade = op; v.el.style.opacity = op; v.el.classList.toggle('faded', fade < 0.5); }
    trailOf(v, mid() + v.x - size.w / 2 + size.rim, top + size.rim, pose, frame, now);
    // AI partners: "!" while waiting, a tick while cheering. Above the head is off the top of the
    // screen here, so the mark sits at the top edge on the shoulder away from the island.
    const mark = a.kind !== 'ai' ? '' : v.state === 'waiting' ? 'bang' : v.mode === 'cheer' ? 'check' : '';
    if (mark !== v.badgeKey) {
      v.badgeKey = mark;
      v.badge.classList.toggle('hidden', !mark);
      if (mark) drawMark(v.badge, mark);
    }
    if (mark) {
      v.badge.style.top = `${Math.max(0, 1 - top)}px`;
      v.badge.style.left = `${sideOf(v) > 0 ? size.w - 4 : -parseFloat(v.badge.style.width) + 4}px`;
    }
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
    const mine = me && (qv === me ? q.text : window.IsleShot?.line() || (message && message.until > now ? message.text : Common.bubbleFor(me.actor, now)?.text));
    const lines = [[me, mine], qv && qv !== me ? [qv, q.text] : [views.get(talk.id), talk.text]];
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
      b.style.top = `${Math.max(top + 2, ISLAND.top + 7)}px`;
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
    ? `<div class="btn" data-go="1">${ic('stop')}${L('停止', 'Stop')}</div>`
    : `<div class="btn light" data-go="1">${ic('timer')}${L(`開始 ${settings.pomodoro?.focus || 25} 分`, `Start ${settings.pomodoro?.focus || 25} min`)}</div>`);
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
          pic.classList.toggle('hidden', !me);
          if (me) {
            // Fits the height and leaves the time its room, in whole steps so it stays crisp.
            const k = Math.max(1, Math.min(4, Math.floor(((176 - 32) * 0.95) / (Sprites.MINI.H * 2)), Math.floor((compact ? 64 : 130) / (Sprites.MINI.W * 2))));
            const { pose, frame } = Common.poseFor(me, { moving: false, dragging: false, now, atStation: false });
            const kk = [me.skin, me.accessory, me.hue, pose, frame, k, window.devicePixelRatio, rev, Sprites.tick(me.skin, now)].join('|');
            if (kk !== key) {
              key = kk;
              // (With room for a hat above and a bow or headphones at the sides: the canvas is no wider
              // in the row, the extra hangs over the gap and the padding.)
              drawMate(pic, me, pose, frame, 1, k, now, null, { top: 8, side: 3 });
            }
          }
          const d = new Date(now);
          const f = user()?.focus;
          let html;
          if (message && message.until > now) html = `<div class="msg">${esc(message.text)}</div>`;
          else if (f) {
            // The pomodoro runs: the whole card turns into its countdown.
            const c = pomoColor(f);
            html = `<div class="countdown"><small style="color:${c}">${f.phase === 'break' ? L('休息中', 'Break') : L('專注中', 'Focus')}</small>`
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
          const devices = [...(b ? [{ ...b, name: L('本機', 'PC'), local: true }] : []), ...peripherals];
          const k = JSON.stringify(devices);
          if (k === key) return;
          key = k;
          if (!devices.length) {
            el.innerHTML = `<div class="none">${ic('battery100')}</div>`;
            return;
          }
          el.innerHTML = `<div class="grid devices${devices.length === 1 ? ' one' : ''}">` + devices.map(d => {
            const tint = d.charging ? 'var(--green)' : d.pct <= 20 ? 'var(--red)' : 'rgba(145,219,105,.9)';
            return `<div class="dev" title="${esc(d.name)}"><div class="ring">${ring(d.pct / 100, tint, 46, 5)}${ic(d.local ? 'laptop' : 'battery75')}</div>`
              + `<small>${d.charging ? ic('bolt') : ''}${d.pct}%</small><span class="dev-name">${esc(d.name)}</span></div>`;
          }).join('') + '</div>';
        },
      };
    },
    ai(w) {
      const compact = w < 400;
      const el = plate('ai', w);
      el.innerHTML = `<div class="head">${ic('sparkle')}AI<span class="sp"></span><span class="hk"></span><span class="terms"></span></div><div class="serr hidden"></div><div class="snote hidden"></div><div class="list"></div>`;
      const list = el.querySelector('.list');
      const head = el.querySelector('.head');
      const hk = el.querySelector('.hk');
      const terms = el.querySelector('.terms');
      const err = el.querySelector('.serr');
      const note = el.querySelector('.snote');
      // 開新終端 (CardBody newTerminalButtons): one per screen; with one screen just "Terminal".
      let displays = [];
      desk.invoke('isle:displays').then((d) => { if (Array.isArray(d)) { displays = d; key = ''; } }).catch(() => {});
      const termButtons = () => (displays.length > 1 ? displays : [{ id: displays[0]?.id ?? 0 }]).map((d) => {
        const where = d.internal ? L('內建', 'built-in') : L('外接', 'external');
        const tip = displays.length > 1 ? L(`在${where}螢幕開新的終端機（放到最大）`, `New terminal, maximized, on the ${where} display`) : L('開新的終端機', 'New terminal');
        return `<div class="btn term" data-term="${d.id}" title="${esc(tip)}">${ic('plus')}${displays.length > 1 ? ic(d.internal ? 'laptop' : 'display') : ic('terminal') + L('終端', 'Terminal')}</div>`;
      }).join('');
      const flip = (fn) => kit.live(() => fn().then(() => { key = ''; }));
      el.addEventListener('click', (e) => {
        const t = e.target.closest('[data-hook],[data-agent],[data-term],[data-focus]');
        if (!t) return;
        if (t.dataset.hook) flip(flipHook);
        else if (t.dataset.agent) flip(() => flipAgent(t.dataset.agent));
        else if (t.dataset.term !== undefined) desk.invoke('isle:terminal', Number(t.dataset.term) || null);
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
        terms.innerHTML = termButtons();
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
          const k = [hookOn, hookError, agentNote, JSON.stringify(agentsOn), JSON.stringify(displays), lang(), reviews.join(',')].join('~')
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
              : `<div>${esc(L('Claude 狀態關著，島看不到 Claude 在做什麼', "Claude status is off, so the island can't see what Claude is doing"))}</div><div class="btn on-btn" data-hook="1">${L('打開', 'Turn on')}</div>`;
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
              + `${compact ? '' : `<u style="color:var(--${color})">${label}</u>`}<i>${ago(a)}</i></div>${tip}</div>`;
          }).join('') + reviews.map((r) => {
            const [icon, color, words] = REVIEW[r];
            return `<div class="row review"><div class="line"><em>${ic(icon, `color:${color}`)}</em><b>${esc(L(...words))}</b><span class="sp"></span><i>${L('跑著', 'running')}</i></div></div>`;
          }).join('');
        },
      };
    },
    pomodoro(w) {
      const small = w < 440;
      const el = plate(`pomo${small ? ' small' : ''}`, w);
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

  const THEMES = [
    ['amber', '暖黃', 'Amber', '#FBB954', '#E6904E'], ['rose', '玫瑰', 'Rose', '#F68181', '#F04F78'], ['sky', '天藍', 'Sky', '#8FD3FF', '#4D9BE6'],
    ['mint', '薄荷', 'Mint', '#8FF8E2', '#30E1B9'], ['violet', '紫', 'Violet', '#C9A8FF', '#A884F3'], ['mono', '白', 'Mono', '#FFFFFF', '#C7DCD0'],
  ];
  // Theme.custom: the save's theme can be "#rrggbb" (the light one, from the hue pad); the deep one is
  // the same hue, stronger and a little darker.
  const rgbOf = (hex) => { const v = parseInt(String(hex).slice(1), 16); return [(v >> 16) & 255, (v >> 8) & 255, v & 255]; };
  const hsbOf = (hex) => {
    const [r, g, b] = rgbOf(/^#[0-9a-f]{6}$/i.test(hex) ? hex : '#fbb954').map((v) => v / 255);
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
  const isHex = (v) => typeof v === 'string' && /^#[0-9a-f]{6}$/i.test(v);
  let themePreview = null; // the hue pad while it is being dragged: shown at once, saved on release
  const theme = () => {
    const v = themePreview || settings?.island?.theme;
    if (isHex(v)) {
      const c = hsbOf(v);
      return ['custom', '自己調的', 'Custom', hsbHex(c.h, c.s, c.b), hsbHex(c.h, Math.min(1, c.s + 0.2), c.b * 0.9)];
    }
    return THEMES.find((t) => t[0] === v) || THEMES[0];
  };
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
    const t = theme();
    document.documentElement.style.setProperty('--accent', t[3]);
    document.documentElement.style.setProperty('--accent-deep', t[4]);
    shell.classList.toggle('notch', settings?.island?.islandStyle === 'notch');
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

  function makeSettings(w) {
    const el = plate('settings', w);
    let key = '';
    const title = (icon, zh, en) => `<div class="stitle">${ic(icon)}<span>${L(zh, en)}</span></div>`;
    const pill = (text, on, attrs) => `<div class="cap pill${on ? ' on' : ''}" ${attrs}>${text}</div>`;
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
    function render() {
      const s = settings;
      const isl = s.island || {};
      const custom = isHex(themePreview || isl.theme);
      el.innerHTML = `<div class="scols"><div class="scol">`
        + `${title('sparkle', 'AI', 'AI')}<div class="srow">`
        + `${pill('Claude Code', hookOn, 'data-hook="1"')}${pill('Codex', agentsOn.codex, 'data-agent="codex"')}${pill('Antigravity', agentsOn.agy, 'data-agent="agy"')}</div>`
        + (syncState.available
          ? `<div class="srow ssync">${title('sync', '跨電腦同步', 'Sync')}`
            + (syncState.on ? pill(L('複製同步碼', 'Copy code'), false, 'data-sync="copy"') + pill(L('停止同步', 'Stop'), false, 'data-sync="leave"')
              : pill(L('產生同步碼', 'Make a code'), false, 'data-sync="create"') + pill(L('貼上', 'Paste'), false, 'data-sync="paste"'))
            + `</div><div class="sline">${esc(syncLine())}</div>`
          : '')
        + `${title('layers', '版面', 'Layout')}<div class="srow">${pill(L('編輯版面', 'Edit layout'), false, 'data-edit="1"')}<span class="shint">${L('也可以長按卡片上任何一塊', 'Or long-press anything on the card')}</span></div>`
        // Six ready-made, or your own on the pad: left and right the colour, up and down how strong.
        + `${title('palette', '主題色', 'Theme colour')}<div class="srow themes">${THEMES.map((t) => `<div class="swatch${t[0] === theme()[0] ? ' on' : ''}" data-theme="${t[0]}" title="${L(t[1], t[2])}"><i style="background:${t[3]}"></i></div>`).join('')}`
        + `<div class="hpad${custom ? ' on' : ''}" title="${L('自己調：左右選顏色，上下選濃淡', 'Your own: left and right for the colour, up and down for how strong')}"><b class="hidden"></b></div></div>`
        + `${hookError ? `<div class="serr">${esc(hookError)}</div>` : ''}`
        + `${agentNote ? `<div class="sline">${esc(agentNote)}</div>` : ''}`
        + `</div><div class="scol right">`
        + `${title('globe', '語言', 'Language')}<div class="srow">${pill(L('跟系統', 'System'), (s.language || 'system') === 'system', 'data-lang="system"')}${pill('中文', s.language === 'zh', 'data-lang="zh"')}${pill('English', s.language === 'en', 'data-lang="en"')}</div>`
        // 夥伴: off leaves just the bar. Here in the right column, which scrolls: the left one is full with sync on.
        + `${title('people', '夥伴', 'Mates')}<div class="srow" title="${isl.mates === false ? L('島邊、時鐘旁和圓球上都不放小人，也沒有夥伴頁和房間', 'No mates by the island, the clock or the ball; no mates page or room') : L('島邊走動的小人、夥伴頁和房間', 'Mates by the island, the mates page and the room')}">`
        + `${pill(L('顯示', 'Show'), isl.mates !== false, 'data-mates="1"')}${pill(L('只用工具列', 'Just the bar'), isl.mates === false, 'data-mates="0"')}</div>`
        + (windowsPlatform ? `${title('capsule', '收合時顯示', 'When closed')}<div class="srow">${pill(L('隨處擺放', 'Anywhere'), isl.launcher !== 'edge', 'data-launcher="orb"')}${pill(L('螢幕上緣', 'Screen edge'), isl.launcher === 'edge', 'data-launcher="edge"')}</div>` : '')
        + (!orbMode ? `${title('capsule', '沒有瀏海的螢幕', 'Screens without a notch')}<div class="srow">${pill(L('島', 'Island'), isl.islandStyle !== 'notch', 'data-style=""')}${pill(L('瀏海', 'Notch'), isl.islandStyle === 'notch', 'data-style="notch"')}</div>` : '')
        // Which screen: Windows has no notch screens, so the default is the main one.
        + (orbMode ? `${title('capsule', '圓球開啟方式', 'Open the ball')}<div class="srow">${pill(L('滑入即展開', 'On hover'), isl.orbTrigger !== 'click', 'data-trigger="hover"')}${pill(L('點一下', 'Click'), isl.orbTrigger === 'click', 'data-trigger="click"')}</div><div class="sline">${L('按住圓球即可拖曳到其他位置。', 'Click and drag the ball to move it.')}</div>` : `${title('display', '島在哪個螢幕', 'Which screen')}<div class="srow">${pill(L('主螢幕', 'Main'), isl.islandScreen !== 'mouse', 'data-screen=""')}${pill(L('跟著滑鼠', 'Follow mouse'), isl.islandScreen === 'mouse', 'data-screen="mouse"')}</div>`)
        + `${title('command', '打開卡片的快捷鍵', 'Shortcut to open the card')}<div class="srow">${pill(recording ? L('按下新的組合鍵…', 'Press a new shortcut…') : prettyKey(isl.hotkey ?? 'ctrl+alt+space') || L('沒有', 'None'), recording, 'data-rec="1"')}`
        + `${(isl.hotkey ?? 'x') ? pill(L('關掉', 'Off'), false, 'data-keyoff="1"') : ''}</div>`
        + `<div class="sp"></div><div class="sfoot"><span class="slink" data-reveal="1">${esc(L(`細的設定在 ${settingsFile}`, `More options in ${settingsFile}`))}</span><div class="sdone" data-done="1">${L('完成', 'Done')}</div></div>`
        + `</div></div>`;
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
      const t = e.target.closest('[data-trigger],[data-launcher],[data-collapse],[data-hook],[data-agent],[data-theme],[data-lang],[data-style],[data-screen],[data-rec],[data-keyoff],[data-done],[data-edit],[data-reveal],[data-sync],[data-mates]');
      if (!t) return;
      const d = t.dataset;
      if (d.rec) { recording = !recording; key = ''; return; }
      recording = false;
      if (d.mates) setIsland({ mates: d.mates === '1' });
      else if (d.launcher) setIsland({ launcher: d.launcher });
      else if (d.trigger) setIsland({ orbTrigger: d.trigger });
      else if (d.hook) await flipHook();
      else if (d.agent) await flipAgent(d.agent);
      else if (d.theme) setIsland({ theme: d.theme === 'amber' ? null : d.theme });
      else if (d.screen !== undefined) setIsland({ islandScreen: d.screen || null });
      else if (d.lang) desk.invoke('settings:set', { language: d.lang });
      else if (d.style !== undefined) setIsland({ islandStyle: d.style || null });
      else if (d.keyoff) setIsland({ hotkey: '' });
      else if (d.reveal) desk.invoke('settings:reveal');
      else if (d.sync) { syncDo(d.sync).then(() => { key = ''; layout(); }); key = ''; layout(); }
      else if (d.edit) editLayout();
      else if (d.done) { sticky = false; message = null; setOpen(false); }
      key = '';
    });
    return {
      el,
      update() {
        if (themePreview) return; // dragging on the pad: don't rebuild under the pointer
        const k = [JSON.stringify(settings.island), orbMode, settings.language, recording, hookOn, hookError, JSON.stringify(agentsOn), agentNote, settingsFile, lang(), JSON.stringify(syncState), syncNote, syncBusy].join('|');
        if (k === key) return;
        key = k;
        render();
      },
      reset() { recording = false; syncNote = ''; key = ''; },
    };
  }
  // 編輯版面 (Layout.swift): see the layout editor below.
  function editLayout() { if (typeof startEdit === 'function') startEdit(); }

  // ---- Editing the layout (Layout.swift) --------------------------------------------
  // Like a phone's home screen: long-press a tab or an element (0.45 s) and everything wiggles, with
  // a red cross top-left to take it off. Drag an element along its row to reorder it, onto another
  // tab to move it there, onto empty space in the tab row to make it a page of its own, below the row
  // to take it off; drag a tab down onto the page to merge its page into this one. What isn't placed
  // waits in a shelf below; 完成 ends it. Saved as settings.island.layout ([[element, ...], ...]).

  const SHELF = { gap: 10, h: 34 };
  let editing = false;
  let reelHold = false; // the recorded tour keeps the card open while it edits
  let note = ''; // the shelf's reminder (no room there)
  let hint = ''; // while dragging: what letting go would do
  let drag = null; // { kind: 'e' | 't' | 's', name, el, x0, y0, moved }
  let press = null; // a long-press in progress
  let swallow = null; // the click catcher for the release of that long-press
  let draggedAt = 0; // when the last drag was let go
  const editLayer = document.createElement('div');
  editLayer.className = 'editlayer';
  const shelf = document.createElement('div');
  shelf.className = 'shelf hidden';
  document.querySelector('.content').append(editLayer, shelf);

  const need = (items) => items.reduce((s, e) => s + (MIN[e] || 250), 0) + CARD.gap * Math.max(0, items.length - 1);
  const fits = (items) => need(items.filter(available)) <= bodyW();
  const curPage = () => pagesModel.find((p) => p.id === page);
  const offShelf = () => Object.keys(INFO).filter((e) => available(e) && !pagesModel.some((p) => p.items.includes(e)));
  // The pages become `pages`, seen happening when the card is open (relay). go: the page to show after
  // it. still: at once, nothing moving. The rest: what relay takes.
  function saveLayout(pages, { go: to = null, still = false, ...how } = {}) {
    const next = pages.filter((p) => p.items.length);
    const set = () => {
      pagesModel = next;
      // Already built from this: the settings coming back with it do not build the card again (that would
      // cut short what is moving on it).
      layoutKey = JSON.stringify(pagesModel.map((p) => p.items));
      if (to != null && pagesModel.some((p) => p.id === to)) page = to;
      if (!pagesModel.some((p) => p.id === page)) page = pagesNow()[0]?.id || page;
      setIsland({ layout: pagesModel.map((p) => p.items) });
      build();
      drawEdit();
    };
    if (still || !open || !document.startViewTransition) {
      how.drop?.();
      set();
      return;
    }
    // What is shown now and will still be shown: on the page shown after it.
    const shown = (next.find((p) => p.id === to) || next.find((p) => p.id === page) || next[0])?.items || [];
    relay(set, { ...how, stay: [...bodyEl.querySelectorAll('.page.on > [data-e]')].map((el) => el.dataset.e).filter((e) => shown.includes(e)) });
  }
  const without = (e, pages) => pages.map((p) => ({ ...p, items: p.items.filter((x) => x !== e) }));
  // PageOps.put / split / merge / remove.
  function put(e, id, slot, pages) {
    const out = without(e, pages);
    const p = out.find((q) => q.id === id);
    if (!p) return pages;
    const shown = p.items.filter(available);
    if (slot !== null && slot < shown.length) p.items.splice(p.items.indexOf(shown[slot]), 0, e);
    else p.items.push(e);
    return out;
  }
  function split(e, pages) {
    const out = without(e, pages);
    const was = pages.find((p) => p.items.includes(e));
    const id = was && was.items.length === 1 ? was.id : newPageId();
    return [...out.filter((p) => p.items.length), { id, items: [e] }];
  }
  function merge(a, b, slot, pages) {
    const src = pages.find((p) => p.id === a);
    if (!src || a === b) return pages;
    const out = pages.filter((p) => p.id !== a).map((p) => ({ ...p, items: [...p.items] }));
    const dst = out.find((p) => p.id === b);
    const shown = dst.items.filter(available);
    const at = slot !== null && slot < shown.length ? dst.items.indexOf(shown[slot]) : dst.items.length;
    dst.items.splice(at, 0, ...src.items);
    return out;
  }

  function startEdit() {
    if (editing) return;
    if (FRAME[page] || page === 'settings' || page === 'mates') go(pagesNow()[0]?.id || 'settings');
    editing = true;
    note = '';
    sticky = true;
    entered = true;
    setOpen(true);
    shell.classList.add('editing');
    layout();
    drawEdit();
  }
  function endEdit() {
    if (!editing) return;
    editing = false;
    drag = null;
    hint = note = '';
    shell.classList.remove('editing');
    layout();
    drawEdit();
  }

  // A change of what the card holds, seen happening, nothing switched at once: an element dropped in
  // another place, taken off, put back, moved to another page, music starting (a view transition:
  // what has the same name before and after glides from where and how big it was to where and how big
  // it is, the old look fading into the new one). Named: the card, every tab and what is in it, every
  // element of the page and, in the ones that stay, each thing in them (the clock's mate, its time
  // and its date, the pomodoro's ring and its button...), so an element laying itself out again for
  // its new width is seen doing it. The plate of one that stays is drawn as a plain box getting wider
  // or narrower (a picture of it stretched would bend its corners and fade through a darker moment).
  // One that goes flies into where it went, shrinking into it: the tab of the page it is on now, else
  // its chip on the shelf under the card. One that comes flies out of where it was and grows into its
  // place: that page's tab, its chip on the shelf, the hand that dropped it. What was in the hand
  // starts from where the hand let go of it. One change still under way when the next starts is
  // finished at once.
  // What is named in an element that has more than one layout (the same thing has the same name in
  // each); in the others, what is directly in it.
  const MOVE_IN = {
    clock: ['canvas', '.time', '.date', '.msg', '.countdown'],
    pomodoro: ['.pring', '.go', '.quiet.corner', '.quiet:not(.corner)', '.opt', '.today'],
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
  // in them is named). drop: puts down what the hand held, just before the change. from: element ->
  // the rect it comes out of (a chip in the hand). top: the element that was in the hand, over the rest.
  function relay(apply, { stay = [], ms = MOVE_MS, drop = null, from = null, top = null } = {}) {
    if (moving) {
      const m = moving;
      m.vt.skipTransition();
      m.done();
    }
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
    const change = () => {
      drop?.();
      keepParts = new Map(parts.filter((p) => p.page === wasPage && p.el?.dataset.e && stay.includes(p.el.dataset.e)).map((p) => [p.el.dataset.e, p]));
      try { apply(); } finally {
        for (const p of keepParts.values()) p.destroy?.();
        keepParts = null;
      }
    };
    const vt = document.startViewTransition(() => {
      unname();
      // (Ended before its change was made, by the next one: made all the same, and nothing else.)
      const waited = relayWait;
      relayWait = false;
      if (me.over) { change(); relayWait = waited; return; }
      // The card takes its new width at once: the transition is what shows it getting there.
      shell.classList.add('snap');
      change();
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
        const chip = from?.get(e) || (tab == null ? wasChips.get(e) : null);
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
      // What was in the hand, over the rest.
      if (top != null && after.map.has(top)) for (const n of after.names) if (n === `el-${ident(top)}` || n.startsWith(`el-${ident(top)}-`)) css.push(`::view-transition-group(${n}) { z-index: 4; }`);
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
  // The recorded tour: this page's elements become `items` (2 beats apart, about 1 s: each change in 0.88 s).
  function morph(items, ms = 880) {
    const cur = curPage();
    if (!cur) return false;
    saveLayout(pagesModel.map((p) => (p.id === cur.id ? { ...p, items: [...items] } : p)), { ms });
    return true;
  }

  // Where the hand is: on a tab, on empty space in the tab row (a new page), on this page's row, below it.
  function spot(x, y) {
    const tr = tabsEl.getBoundingClientRect();
    if (y >= tr.top - 14 && y <= tr.bottom + 14 && x >= tr.left - 8 && x <= tr.left + tabsW() + 8) {
      const t = [...tabsEl.querySelectorAll('.tab[data-p]')].find((el) => {
        const r = el.getBoundingClientRect();
        return el.dataset.p !== 'mates' && el.dataset.p !== 'settings' && x >= r.left - 3 && x <= r.right + 3;
      });
      return t ? { kind: 'tab', id: t.dataset.p } : { kind: 'fresh' };
    }
    const row = bodyEl.querySelector('.page.on');
    if (!row) return { kind: 'none' };
    const r = row.getBoundingClientRect();
    if (y > r.top + bodyH() + 6) return { kind: 'below' };
    return x >= r.left - 8 && x <= r.right + 8 && y >= r.top ? { kind: 'page' } : { kind: 'none' };
  }
  // The place in this page's row: how many elements are left of the hand.
  const slotAt = (x) => [...bodyEl.querySelectorAll('.page.on > [data-e]')].filter((el) => el !== drag?.el && el.getBoundingClientRect().left + el.offsetWidth / 2 < x).length;
  const itemsOf = (id) => pagesModel.find((p) => p.id === id)?.items || [];

  function hintFor(x, y) {
    const s = spot(x, y);
    const cur = curPage();
    if (drag.kind === 't') {
      return s.kind === 'page' && cur && cur.id !== drag.name ? (fits([...cur.items, ...itemsOf(drag.name)]) ? L('放開：整頁併進這一頁', 'Release to merge it into this page') : L('這一頁放不下那麼多', 'This page has no room for all of it')) : '';
    }
    const e = drag.name;
    if (s.kind === 'tab' && s.id !== cur?.id) return fits([...itemsOf(s.id), e]) ? L(drag.kind === 's' ? '放開：放進那一頁' : '放開：搬去那一頁', drag.kind === 's' ? 'Release to put it on that page' : 'Release to move it to that page') : L('那一頁放不下了', 'No room on that page');
    if (s.kind === 'fresh' && (drag.kind === 's' || cur?.items.length > 1)) return L('放開：自己變成新的一頁', 'Release to make it a new page');
    if (s.kind === 'below' && drag.kind === 'e') return L('放開：拿掉', 'Release to take it off');
    if (s.kind === 'page' && drag.kind === 's') return fits([...(cur?.items || []), e]) ? L('放開：放進這一頁', 'Release to put it on this page') : L('這一頁放不下了，拖到最上面那排變成新的一頁', 'No room on this page. Drag it to the top row to make a new page');
    return '';
  }

  // What letting go here does: the pages after it (and the page to show), or nothing.
  function dropAt(x, y) {
    const s = spot(x, y);
    const cur = curPage();
    const all = pagesModel;
    const lastOne = pagesNow().length === 1 && cur?.items.length === 1;
    if (drag.kind === 't') {
      if (s.kind !== 'page' || !cur || cur.id === drag.name) return null;
      if (!fits([...cur.items, ...itemsOf(drag.name)])) { note = L('這一頁放不下那麼多，先拿掉一個', 'This page has no room for all of it. Remove something first'); return null; }
      note = '';
      return { next: merge(drag.name, cur.id, slotAt(x), all) };
    }
    const e = drag.name;
    if (s.kind === 'tab' && s.id !== cur?.id) {
      if (!fits([...itemsOf(s.id), e])) { note = L('那一頁放不下了，先拿掉一個', 'No room on that page. Remove something first'); return null; }
      note = '';
      // Its page's last one: that page goes with it, the one it went to is shown.
      return { next: put(e, s.id, null, all), go: drag.kind === 'e' && cur?.items.length === 1 ? s.id : null };
    } else if (s.kind === 'fresh' && (drag.kind === 's' || cur?.items.length > 1)) {
      note = '';
      return { next: split(e, all) };
    } else if (s.kind === 'below' && drag.kind === 'e' && !lastOne) {
      note = '';
      return { next: without(e, all) };
    } else if (s.kind === 'page' && cur) {
      if (drag.kind === 's' && !fits([...cur.items, e])) { note = L('這一頁放不下了，拖到最上面那排變成新的一頁', 'No room on this page. Drag it to the top row to make a new page'); return null; }
      note = '';
      return { next: put(e, cur.id, slotAt(x), all) };
    }
    return null;
  }

  // The crosses, the wiggle phases, the shelf.
  function drawEdit() {
    if (relayWait) return;
    editLayer.innerHTML = '';
    shelf.classList.toggle('hidden', !editing);
    if (!editing) return;
    const content = document.querySelector('.content').getBoundingClientRect();
    const cross = (el, act) => {
      const r = el.getBoundingClientRect();
      const b = document.createElement('div');
      b.className = 'xbadge';
      b.innerHTML = ic('xmark');
      b.style.left = `${r.left - content.left - 6}px`;
      b.style.top = `${r.top - content.top - 6}px`;
      b.addEventListener('pointerdown', (ev) => ev.stopPropagation());
      b.addEventListener('click', (ev) => { ev.stopPropagation(); note = ''; act(); });
      editLayer.append(b);
    };
    const shown = pagesNow();
    const cur = curPage();
    const last = shown.length === 1 && cur?.items.filter(available).length === 1;
    bodyEl.querySelectorAll('.page.on > [data-e]').forEach((el, i) => {
      el.style.setProperty('--phase', `${-(i * 2.3) % 0.3}s`);
      if (!last) cross(el, () => saveLayout(without(el.dataset.e, pagesModel)));
    });
    tabsEl.querySelectorAll('.tab[data-p]').forEach((el, i) => {
      el.style.setProperty('--phase', `${-(i * 1.9) % 0.3}s`);
      const id = el.dataset.p;
      if (shown.length > 1 && shown.some((p) => p.id === id)) cross(el, () => saveLayout(pagesModel.map((p) => (p.id === id ? { ...p, items: p.items.filter((e) => !available(e)) } : p))));
    });
    const off = offShelf();
    const tip = hint || note || L('拖到上面那排：搬去別頁，或自己變成新的一頁', 'Drag onto the top row to move it to another page, or to make a new page');
    shelf.style.top = `${bodyTop() + bodyH() + SHELF.gap}px`;
    // The same chips: only the words change (a chip in the hand, or gliding back, is not put away).
    const chipsKey = `${off.join()}|${L('', 'en')}`;
    const tipEl = shelf.querySelector('.shelf-tip');
    if (tipEl && shelf.dataset.chips === chipsKey) {
      tipEl.textContent = tip;
      tipEl.classList.toggle('warn', !!(hint || note));
      return;
    }
    shelf.dataset.chips = chipsKey;
    shelf.innerHTML =`${off.length ? `<span class="shelf-t">${L('還沒放的', 'Not placed')}</span>` : ''}`
      + off.map((e) => `<div class="chip-off" data-s="${e}">${ic('plusFill', 'color:var(--green)')}${ic(INFO[e][0])}<span>${L(INFO[e][1], INFO[e][2])}</span></div>`).join('')
      + `<span class="shelf-tip${hint || note ? ' warn' : ''}">${esc(tip)}</span><div class="sdone" data-end="1">${L('完成', 'Done')}</div>`;
  }
  shelf.addEventListener('click', (e) => { if (e.target.closest('[data-end]')) endEdit(); });

  // Pointer handling: long-press to start, drag to move, tap a tab to turn to it, tap a shelf chip to add it.
  const grab = (target) => {
    const t = target.closest('.tab[data-p]');
    if (t && t.dataset.p !== 'mates' && t.dataset.p !== 'settings') return { kind: 't', name: t.dataset.p, el: t };
    const s = target.closest('.chip-off');
    if (s) return { kind: 's', name: s.dataset.s, el: s };
    const el = target.closest('.page.on > [data-e]');
    if (el) return { kind: 'e', name: el.dataset.e, el };
    return null;
  };
  document.addEventListener('pointerdown', (e) => {
    if (e.button !== 0 || e.target.closest('.xbadge, [data-end], input, iframe')) return;
    const g = grab(e.target);
    if (!g) return;
    const start = { ...g, x0: e.clientX, y0: e.clientY, moved: false };
    if (editing) {
      drag = start;
      e.preventDefault();
      return;
    }
    if (g.kind === 's') return;
    // Not editing: hold still for 0.45 s to start, and keep dragging the same item.
    press = { ...start, timer: setTimeout(() => {
      startEdit();
      drag = { ...start, el: g.kind === 't' ? tabsEl.querySelector(`.tab[data-p="${g.name}"]`) : bodyEl.querySelector(`.page.on > [data-e="${g.name}"]`) || g.el };
      press = null;
      // The release that ends this press must not click whatever is under it. Only that release:
      // after a drag no click comes, and a lingering catcher would eat the next one (完成 needing two).
      swallow = (ev) => { ev.stopPropagation(); ev.preventDefault(); };
      window.addEventListener('click', swallow, { capture: true, once: true });
    }, 450) };
  });
  // LayoutUI.move: while the hand stays on its own row (lift: how far up or down still counts), the
  // others slide out of the way as soon as it passes half of a neighbour, so you see where it lands.
  // Nothing is saved until the release; the row is measured once, when the drag starts.
  function liveRow(d) {
    const ids = d.kind === 't' ? pagesNow().map((p) => String(p.id)) : null;
    const els = d.kind === 'e' ? [...bodyEl.querySelectorAll('.page.on > [data-e]')]
      : d.kind === 't' ? [...tabsEl.querySelectorAll('.tab[data-p]')].filter((el) => ids.includes(el.dataset.p)) : [];
    const i = els.indexOf(d.el);
    if (i < 0 || els.length < 2) return null;
    const rs = els.map((el) => el.getBoundingClientRect());
    const gap = i + 1 < rs.length ? rs[i + 1].left - rs[i].right : rs[i].left - rs[i - 1].right;
    return { els, rs, i, step: rs[i].width + gap, lift: d.kind === 't' ? 22 : 70 };
  }
  function slide(d, dx, dy, x, y) {
    const row = d.row;
    if (!row) return;
    const s = spot(x, y);
    const own = Math.abs(dy) <= row.lift && (d.kind === 'e' ? s.kind === 'page' : s.kind === 'tab' || s.kind === 'fresh');
    let t = null;
    if (own) {
      const mid = row.rs[row.i].left + row.rs[row.i].width / 2 + dx;
      const prev = d.target ?? row.i;
      // 4 px past a neighbour's middle before it changes sides: no flicker on the edge.
      t = row.rs.filter((r, j) => {
        if (j === row.i) return false;
        const k = j < row.i ? j : j - 1;
        return r.left + r.width / 2 + (k < prev ? -4 : 4) < mid;
      }).length;
    }
    d.target = t;
    row.els.forEach((el, j) => {
      if (j === row.i) return;
      const k = j < row.i ? j : j - 1; // its place among the others
      const shift = t === null ? 0 : j > row.i && k < t ? -row.step : j < row.i && k >= t ? row.step : 0;
      el.style.transition = 'translate 0.22s cubic-bezier(.2,.8,.3,1)';
      el.style.translate = shift ? `${shift}px 0` : '';
    });
  }
  function unslide(d) {
    d.row?.els.forEach((el) => { el.style.translate = ''; setTimeout(() => { el.style.transition = ''; }, 240); });
  }
  document.addEventListener('pointermove', (e) => {
    if (press && Math.hypot(e.clientX - press.x0, e.clientY - press.y0) > 10) { clearTimeout(press.timer); press = null; }
    if (!drag) return;
    const dx = e.clientX - drag.x0;
    const dy = e.clientY - drag.y0;
    if (!drag.moved && Math.hypot(dx, dy) < 3) return;
    if (!drag.moved) { drag.row = liveRow(drag); shell.classList.add('reordering'); drag.el.style.transition = ''; }
    drag.moved = true;
    drag.el.classList.add('dragging');
    drag.el.style.transform = `translate(${dx}px, ${dy}px) scale(1.05)`;
    slide(drag, dx, dy, e.clientX, e.clientY);
    const h = hintFor(e.clientX, e.clientY);
    if (h !== hint) { hint = h; drawEdit(); }
  });
  document.addEventListener('pointerup', (e) => {
    if (press) { clearTimeout(press.timer); press = null; }
    if (swallow) {
      const s = swallow;
      swallow = null;
      setTimeout(() => window.removeEventListener('click', s, { capture: true }), 60);
    }
    if (!drag) return;
    const d = drag;
    // The click that comes with letting go of a dragged tab does not turn to its page (and so does not
    // draw the tabs again under what is gliding back).
    if (d.moved) draggedAt = performance.now();
    // Whatever goes wrong below, the hand is empty after this.
    try { release(d, e); } finally {
      if (drag === d) drag = null;
      hint = '';
      shell.classList.remove('reordering');
      drawEdit();
    }
  });
  function release(d, e) {
    const letGo = () => {
      d.el.classList.remove('dragging');
      d.el.style.transition = '';
      d.el.style.transform = '';
      shell.classList.remove('reordering');
    };
    // Let go where nothing changes: it glides back into its place (and the others back into theirs),
    // not there at once.
    const back = () => {
      shell.classList.remove('reordering');
      unslide(d);
      const el = d.el;
      if (!d.moved || !el.isConnected || !el.style.transform) { letGo(); return; }
      el.style.transition = 'transform 0.3s cubic-bezier(.2,.8,.3,1)';
      el.style.transform = 'translate(0px, 0px) scale(1)';
      let over = false;
      const end = () => {
        if (over) return;
        over = true;
        // Picked up again meanwhile: that drag has it now.
        if (drag?.el === el) return;
        letGo();
      };
      el.addEventListener('transitionend', end, { once: true });
      setTimeout(end, 360);
    };
    let res = null; // the pages after this release (and the page to show), when it changes them
    if (d.moved && d.target != null && d.row) {
      // Let go on its own row: it takes the place the others made for it.
      if (d.target !== d.row.i) {
        note = '';
        if (d.kind === 'e') res = { next: put(d.name, curPage().id, d.target, pagesModel) };
        else {
          // The pages that have a tab, in their new order; the others stay where they are.
          const shown = pagesNow().map((p) => String(p.id));
          const order = shown.filter((id) => id !== d.name);
          order.splice(d.target, 0, d.name);
          const queue = order.map((id) => pagesModel.find((q) => String(q.id) === id));
          res = { next: pagesModel.map((p) => (shown.includes(String(p.id)) ? queue.shift() : p)) };
        }
      }
    } else if (d.moved) res = dropAt(e.clientX, e.clientY);
    else if (d.kind === 't') go(d.name);
    else if (d.kind === 's') {
      // A tap on a shelf chip: onto this page, or a page of its own when there's no room.
      const cur = curPage();
      if (cur && fits([...cur.items, d.name])) { note = ''; res = { next: put(d.name, cur.id, null, pagesModel) }; } else {
        note = L('這一頁放不下，放到新的一頁了', 'No room on this page, so it got a new page');
        const next = split(d.name, pagesModel);
        res = { next, go: next[next.length - 1].id };
      }
    }
    if (res) {
      // A chip comes out of where the hand let go of it (drawn again meanwhile: from under the hand).
      let chip = d.kind === 's' && d.el.isConnected ? d.el.getBoundingClientRect() : null;
      if (d.kind === 's' && !chip?.width) chip = new DOMRect(e.clientX - 40, e.clientY - 13, 80, 26);
      // What the hand held and what made room for it are let go when the change is made, so that it
      // is seen going from where it was let go.
      saveLayout(res.next, {
        go: res.go,
        top: d.kind === 'e' ? d.name : null,
        from: chip ? new Map([[d.name, chip]]) : null,
        drop: () => {
          letGo();
          d.row?.els.forEach((el) => { el.style.transition = ''; el.style.translate = ''; });
        },
      });
    } else back();
  }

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
  // { el, update(now), destroy?() }; optional shown() and title() too).
  const kit = {
    ic, esc, mss, plate, ring, desk,
    // Every word on screen, both ways (Lang.swift L): the language setting picks one.
    L: (zh, en) => (lang() === 'en' ? en : zh),
    addIcons: (map) => Object.assign(SYM, map),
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
      measure.innerHTML = tabRow('tight');
      tightW = measure.firstChild.offsetWidth;
    }
    return tightW;
  }
  function computeFit() {
    let widest = Math.max(0, ...PAGES.map((p) => natural(p.els)));
    if (editing || page === 'settings') widest = Math.max(widest, CARD.half * 2 - CARD.pad * 2);
    const base = Math.min(Math.max(BAR.half, widest / 2 + CARD.pad), maxHalf());
    const tabs = tightTabs();
    const left = ISLAND.w / 2 + 12 + tabs + CARD.barPad;
    if (left <= base + 40) return { half: Math.min(Math.max(base, left), maxHalf()), below: false };
    return { half: Math.min(Math.max(base, tabs / 2 + CARD.pad), maxHalf()), below: true };
  }

  let builtHalf = 0; // the card's half width the pages were last built for
  let keepParts = null; // relay: the shown page's elements that stay, by name, to be kept by build()
  let building = false;
  let sentOrbHeight = 0;
  function layout() {
    fitNow = computeFit();
    // A new width (the settings card, editing, another screen): lay the pages out again for it.
    if (!building && !relayWait && Math.abs(fitNow.half - builtHalf) > 0.5 && parts.length) { build(); return; }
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
  function build() {
    building = true;
    bodyEl.querySelectorAll('.page.made').forEach((p) => p.remove());
    const kept = keepParts || new Map();
    for (const p of parts) if (![...kept.values()].includes(p)) p.destroy?.();
    parts = [];
    PAGES.splice(0, PAGES.length, ...pagesNow());
    // Built for the music as it is now (playing or not): frame() has nothing to build again for it.
    if (slotKey) slotKey = musicSlots();
    // Settings and mates live outside the configurable pages and survive a width/layout rebuild.
    if (page !== 'settings' && (page !== 'mates' || !matesOn()) && !PAGES.some((p) => p.id === page) && !FRAME[page]) {
      page = PAGES[0]?.id || 'settings';
    }
    layout();
    builtHalf = half();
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
        let part = MAKE[e] ? MAKE[e](w[e]) : ext(e).make(w[e], kit);
        // One that stays on this page while its layout changes (relay) is kept as it is, at
        // its new width, when it would be built the same way (the same kind of plate): what it shows,
        // a song's cover or a picture drawn, does not start over. Laid out another way for its new
        // width (the small clock, the pomodoro with its choices): the new one.
        const old = p.id === page && kept.get(e);
        if (old) {
          kept.delete(e);
          if (old.el.className === part.el.className) { part.destroy?.(); old.el.style.cssText = part.el.style.cssText; part = old; } else old.destroy?.();
        }
        part.el.dataset.e = e;
        pg.append(part.el);
        parts.push({ page: p.id, ...part });
      }
      bodyEl.prepend(pg);
    }
    // Settings: its own page, the whole width.
    const sp = document.createElement('div');
    sp.className = 'page made';
    sp.dataset.id = 'settings';
    const set = makeSettings(total);
    sp.append(set.el);
    parts.push({ page: 'settings', ...set });
    bodyEl.append(sp);
    // Mates taken off every page: still reachable (換角色…) on a page of its own, with no tab.
    if (matesOn() && ext('mates')?.make && !PAGES.some((p) => p.els.includes('mates'))) {
      const mp = document.createElement('div');
      mp.className = 'page made';
      mp.dataset.id = 'mates';
      const m = ext('mates').make(total, kit);
      mp.append(m.el);
      parts.push({ page: 'mates', ...m });
      bodyEl.append(mp);
    }
    for (const id of Object.keys(FRAME)) {
      if (bodyEl.querySelector(`.page[data-id="${id}"]`)) continue;
      const pg = document.createElement('div');
      pg.className = 'page';
      pg.dataset.id = id;
      pg.append(document.createElement('iframe'));
      bodyEl.append(pg);
    }
    building = false;
    go(page);
    if (editing) requestAnimationFrame(drawEdit);
  }

  // ---- Tabs: one per page; the page with the mates has 房間 joined on its left; the gear last ----

  const musicSlot = (p) => !!ext('music')?.shown?.() || p.els.every((e) => e === 'music');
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
  // full: every one-element tab says its name; compact: only the chosen one; tight: none, packed.
  function tabRow(mode) {
    const compact = mode !== 'full';
    const tight = mode === 'tight';
    const t = tight ? ' tight' : '';
    const button = (on, icons, title, attrs, seg = '') => `<div class="tab${seg}${t}${on ? ' sel' : ''}" ${attrs}>${icons.map((i) => (i[0] === '+' ? `<span>${i}</span>` : ic(i))).join('')}`
      + `${title && !tight && (!compact || on) ? `<span class="t">${title}</span>` : ''}</div>`;
    // CardBody.pageTab: 房間 isn't a page, it opens the house's window.
    const tab = (p) => (p.els.includes('mates')
      ? `<div class="pair">${button(roomOpen, ['house'], compact ? null : L('房間', 'Room'), 'data-room="1"', ' seg-l')}${button(page === p.id, tabIcons(p), tabTitle(p), `data-p="${p.id}"`, ' seg-r')}</div>`
      : button(page === p.id, tabIcons(p), tabTitle(p), `data-p="${p.id}"`));
    return `<div class="row${t}">${PAGES.map(tab).join('')}`
      + `${editing ? `<div class="tab plusslot${t}">${ic('plus')}</div>` : button(page === 'settings', ['gear'], null, 'data-p="settings"')}</div>`;
  }
  let tabsKey = '';
  function drawTabs() {
    if (relayWait) return;
    const k = [page, roomOpen, tabsW(), editing, ...PAGES.map((p) => p.id + tabTitle(p))].join('|');
    if (k === tabsKey) return;
    tabsKey = k;
    for (const mode of ['full', 'compact', 'tight']) {
      measure.innerHTML = tabRow(mode);
      if (measure.firstChild.offsetWidth <= tabsW()) break;
    }
    // Only the selection moved: keep the buttons (and the one being pressed) and just move the
    // highlight, instead of putting up a new row that drops the press and the hover mid-way.
    const plain = (s) => s.replace(/ sel"/g, '"');
    if (tabsEl.firstChild && plain(tabsEl.innerHTML) === plain(measure.innerHTML)) {
      const want = [...measure.querySelectorAll('.tab')];
      tabsEl.querySelectorAll('.tab').forEach((el, i) => el.classList.toggle('sel', want[i].classList.contains('sel')));
    } else tabsEl.innerHTML = measure.innerHTML;
    measure.innerHTML = '';
  }

  // `arg`: the guild book's tab to turn to (e.g. 'gacha', 'equip:user').
  function go(id, arg) {
    if (id === 'mates' && !matesOn()) id = 'settings'; // only the bar: where the mates would be, the switch to bring them back
    if (id === 'mates') {
      if (arg) ext('mates')?.open?.(arg);
      id = PAGES.find((p) => p.els.includes('mates'))?.id || id; // NotchState.show
    }
    const moved = id !== page;
    page = id;
    drawTabs();
    bodyEl.querySelectorAll('.page').forEach((p) => p.classList.toggle('on', p.dataset.id === id));
    if (id === 'settings') parts.find(p => p.page === id)?.update();
    // The card takes the new page's height at once.
    if (moved && open) {
      shell.classList.add('snap');
      requestAnimationFrame(() => requestAnimationFrame(() => shell.classList.remove('snap')));
    }
    layout();
    if (editing) requestAnimationFrame(drawEdit);
    const frame = FRAME[id] && bodyEl.querySelector(`.page[data-id="${id}"] iframe`);
    if (!frame) return;
    if (!frame.getAttribute('src')) frame.src = `../${FRAME[id]}/index.html?docked=1${arg ? `&tab=${encodeURIComponent(arg)}` : ''}`;
    else if (arg) frame.contentWindow?.postMessage({ guildTab: arg }, '*');
  }

  tabsEl.addEventListener('click', (e) => {
    if (performance.now() - draggedAt < 400) return;
    // The room grows out of this button: where it is on the screen goes with the ask.
    const roomBtn = e.target.closest('[data-room]');
    if (roomBtn) {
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
      closedAt = Date.now();
      for (const p of parts) p.reset?.();
      endEdit();
      heroHome(); // "HIT IT!" out in front: back beside the island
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
  const inCard = (x, y) => Math.abs(x - mid()) <= half() && y >= cardOffset + cardTop() && y <= cardOffset + cardTop() + cardH();
  // The lobes either side of the island (not the island itself) open it, and so do the mates.
  const onLobes = (x, y) => {
    const dx = Math.abs(x - mid());
    return dx > ISLAND.w / 2 && dx <= BAR.half && y >= ISLAND.top && y <= ISLAND.top + Math.min(ISLAND.h, 40);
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
    const edge = onEdge(x, y);
    if (!edge) { dwell = null; leaveEdgeFirst = false; }
    if (!open && edge && !dragId) {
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
    if (compact && !open) {
      setIgnore(true);
      return;
    }
    if (onIsland(x, y)) liftUntil = now + 600;
    shell.classList.toggle('lift', !open && now < liftUntil);
    if (open) {
      const inside = inCard(x, y) || edge;
      if (inside) entered = true;
      // Editing: stays while the mouse is within 120 of the card (dragging often slips out a little).
      const nearCard = Math.abs(x - mid()) <= half() + 120 && y <= cardOffset + cardTop() + cardH() + 120;
      if (inside && orbPreview && orbLeaveAt) orbLeaveAt = now + 400;
      const previewHeld = orbPreview && (!orbLeaveAt || now < orbLeaveAt);
      const held = previewHeld || (message && message.until > now) || (sticky && !entered) || pinned || reelHold || (editing && (nearCard || !!drag));
      if (!inside && !held) setOpen(false);
      setIgnore(!(open && inside));
    } else {
      // The lobes open it; a mate doesn't (mates can be picked up and dragged instead).
      if (onLobes(x, y) && !dragId) {
        entered = true;
        setOpen(true);
      }
      setIgnore(!(open && inCard(x, y)) && !dragId && !onMate(x, y) && !(canUndock() && onIsland(x, y)) && !undock);
    }
  }
  // The bar's middle can be pulled off the top of the screen (Windows): it becomes the drop, which
  // goes where it is let go (main, isle:undock). A press without a pull opens the card.
  // Also from the open card's top middle (the island it grew out of), and when the bar was tucked away
  // under a maximized window and the card came out from the top edge.
  const canUndock = () => windowsPlatform && !orbMode;
  let undock = null;
  document.addEventListener('pointerdown', (e) => {
    if (e.button !== 0 || dragId || !canUndock() || !onIsland(e.clientX, e.clientY) || onMate(e.clientX, e.clientY)) return;
    if (open && e.target.closest('button, a, input, textarea, select, iframe, [role="button"], [data-room], .tab, [data-p]')) return;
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
    const w = (2 * BAR.half - (2 * BAR.half - 64) * e) * barScale;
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
  document.addEventListener('mousemove', (e) => pointer(e.clientX, e.clientY));
  // Pick a mate up: it follows the pointer along the island's edge until let go.
  const mateAt = (x, y) => [...views.values()].reverse().find((v) => {
    if (v.el.classList.contains('hidden') || v.el.classList.contains('faded') || v.leaving) return false;
    const r = v.pic.getBoundingClientRect();
    return x >= r.left - 4 && x <= r.right + 4 && y >= r.top - 4 && y <= r.bottom + 4;
  });
  walkersEl.addEventListener('pointerdown', (e) => {
    if (open || roomOpen || e.button !== 0) return;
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
  walkersEl.addEventListener('pointermove', (e) => { if (dragId) pointerAt = { x: e.clientX, y: e.clientY }; });
  walkersEl.addEventListener('pointerup', letGo);
  walkersEl.addEventListener('pointercancel', letGo);
  window.addEventListener('blur', letGo);
  // While open, ask where the pointer is: mouse moves stop coming once it is over another window.
  let polling = false;
  async function poll() {
    if (polling) return;
    polling = true;
    while ((!orbMode && compact) || dwell || open || Date.now() < liftUntil) {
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
  window.addEventListener('resize', build);
  // Right-click on the card: change your character, edit the layout, quit.
  shell.addEventListener('contextmenu', async (e) => {
    if (!open || e.target.closest('input, textarea, iframe')) return;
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
    stepWalkers(dt, now);
    if (open || dragId || airborne() || bubbling() || editing || (stirred && !orbMode) || (orbMode && orbMotion.value > 0.002)) busyAt = now;
    calm = now - busyAt > 400;
    if (open) for (const p of parts) if (p.page === page) p.update(now);
    // Music starting or stopping changes what the home page holds.
    const slots = musicSlots();
    if (slots !== slotKey) {
      if (slotKey) {
        if (open && document.startViewTransition && bodyEl.querySelector('.page.on > [data-e]')) relay(build, { stay: [...bodyEl.querySelectorAll('.page.on > [data-e]')].map((el) => el.dataset.e) });
        else build();
      }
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
    const key = `${ring === null ? '' : Math.round(ring * 400)}|${f?.phase}|${mood}|${low}|${tip}|${time}|${out}|${Math.floor(now / (out ? 1000 : 30000))}`; // and again now and then: a reloaded orb starts blank
    if (key !== badgeKey) {
      badgeKey = key;
      const color = f ? getComputedStyle(document.body).getPropertyValue(f.phase === 'break' ? '--green' : '--accent-deep').trim() : '';
      desk.send('orb:badge', { ring, color, mood, low, tip, time, timing: f ? f.phase : '', open: out });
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
    const live = matesOn() ? actors.filter((a) => a.state !== 'leaving') : [];
    const ai = live.filter((a) => a.kind === 'ai');
    const a = ai.find((x) => x.state === 'wait') || ai.find((x) => x.state === 'work') || live.find((x) => x.kind === 'user') || live[0];
    const state = !a ? '' : a.state === 'wait' ? 'wait' : a.state === 'done' ? 'done' : a.state === 'sleep' ? 'sleep' : 'idle';
    const pf = a && Common.poseFor({ ...a, state }, { moving: false, dragging: false, now, atStation: false });
    const key = a ? [a.id, a.skin, a.accessory, a.hue, pf.pose, pf.frame, window.devicePixelRatio, rev, Math.floor(now / 30000), Sprites.tick(a.skin, now)].join('|') : '';
    if (key === orbMateKey) return;
    orbMateKey = key;
    orbMateAt = now;
    if (!a) { desk.send('orb:badge', { mate: null }); return; }
    drawMate(orbMateCanvas, a, pf.pose, pf.frame, 1, 2 / 3, now);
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
  const useLooks = (s) => {
    Sprites.useCustoms(s.characters?.customs);
    Sprites.useDrawings(s.characters?.drawings);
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
    if (loadLayout() || relang || matesWere !== matesOn()) { tabsKey = ''; build(); }
    if (matesWere !== matesOn()) { matesWere = matesOn(); syncActors(); }
  });
  desk.on('assets', (a) => {
    Common.loadSheets(a);
    rev += 1;
  });
  // IslandController.say: what the engine has to say (a level up, an achievement, the focus reward,
  // the daily check-in, a new character, the save swapped for another computer's, the pomodoro) opens
  // the card on the clock and says it there for 4 s. One at a time (a level up and an achievement
  // often come together), a short pause between; while the island is moving screens, or the card is
  // open on a page without the clock (you are looking at something else), it waits.
  const sayQueue = [];
  let saying = false;
  let sayRetry = null;
  function say(text) {
    if (!text || message?.text === text || sayQueue.includes(text) || sayQueue.length >= 5) return;
    sayQueue.push(text);
    sayNext();
  }
  function sayNext() {
    if (saying || !sayQueue.length) return;
    if ((orbMode || compact) && !open) {
      message = { text: sayQueue.pop(), until: Date.now() + 10000 };
      sayQueue.length = 0;
      pulseLine();
      return;
    }
    const clockPage = pagesNow().find((p) => p.els.includes('clock'));
    const away = open && clockPage && page !== clockPage.id && !message;
    if (shell.classList.contains('swap-out') || shell.classList.contains('swap-in') || away || dragId || window.IsleShot?.picking() || window.IsleShot?.recording()) {
      clearTimeout(sayRetry);
      sayRetry = setTimeout(sayNext, 1000);
      return;
    }
    saying = true;
    const text = sayQueue.shift();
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
    if (f.type === 'toast' && f.text) say(f.text);
    if (f.type === 'announce') {
      const gain = f.coins > 0 ? `（+${f.coins} 🪙）` : '';
      say(f.kind === 'focusDone' ? L(`專注完成${gain}，休息 ${f.minutes} 分鐘`, `Focus done${gain}. Take ${f.minutes} minutes off`)
        : f.kind === 'breakDone' ? L('休息結束，回來吧', "Break's over") : f.text);
    }
  });
  desk.on('power', (p) => { hasBattery = p.hasBattery; peripherals = p.peripherals || []; });
  desk.on('isle', (s) => {
    if (s.glass) { showGlass(s.glass); return; }
    if (s.unityState) { unityNow = s.unityState; drawStatus(); return; }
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
    if (s.unity) {
      const labels = { compile: ['Unity 編譯中…', 'Unity compiling…'], compiled: ['Unity 編譯完成', 'Unity compiled'],
        error: ['Unity 編譯失敗', 'Unity compilation failed'], play: ['Unity 進入 Play', 'Unity entered Play'],
        built: ['Unity Build 完成', 'Unity build succeeded'], failed: ['Unity Build 未完成', 'Unity build did not succeed'] };
      if (labels[s.unity]) say(L(...labels[s.unity]));
      return;
    }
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
    roomOpen = !!s.roomOpen;
    // The room out: everyone is in it, so nobody stands by the island meanwhile (one place at a time);
    // shut, they are back. Whoever was held is let go first.
    if (roomOpen && dragId) letGo();
    walkersEl.classList.toggle('in-room', roomOpen);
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
    go(pane === 'settings' ? 'settings' : 'mates', tab);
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
      const room = CARD.half * 2 - CARD.pad * 2;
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
