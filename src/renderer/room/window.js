/* global desk, RoomApp, RoomEditor, Common, Glyphs */
// Our own island's room window (Windows): a copy of the Mac's. RoomWindow.swift is the window (glass,
// traffic lights, the glass fading away when the mouse leaves so only the room stands on the desktop,
// the window hugging the picture); RoomStage.swift EngineRoomView is the room floating in it (zoom in
// whole steps, pan, carry a character, double-click to follow, name tags, bubbles, the 編輯 pill and
// the build bar that slides up). Sizes, colours and timings are the Swift's: keep them in step.
// windows.js says where the window is (tellRoom / roomWin); room.js draws the room and calls the hooks here.
// The window you see is drawn by this page: the BrowserWindow is a see-through sheet over the whole
// screen, and `rect` is where on it the window is (windows.js setRoomFrame). Everything that moves or
// resizes the window (opening, wrapping round the room, the build bar, an edge dragged) is laid out and
// drawn here in one frame, the room with it.
(function () {
  const { state, canvas, viewport } = RoomApp;
  const TITLE = 28; // RoomWindowView.titleBar: the traffic lights' strip, for dragging the window
  const SIDE = 4; // RoomWindowView.side
  const EDIT_H = 160; // EngineRoomView.editBarH: higher than the others, for the pieces' pictures
  const SIDE_H = 132; // EngineRoomView.sideBarH
  // What comes down from the top, under the traffic lights (RoomWindow.Bar): the build bar, or the unlock
  // route (the level clicked), or the time and weather. The window is at least this wide while one is down.
  const BAR = { edit: { h: EDIT_H, w: 520 }, route: { h: SIDE_H, w: 520 }, sky: { h: SIDE_H, w: 520 } };
  const MAX_SCALE = 4;
  const MIN = { w: 280, h: 220 }; // RoomWindow.minSize
  const html = document.documentElement;
  const body = document.body;
  let DPR = RoomApp.dpr();

  let own = false; // this page is our own island's room window (windows.js says)
  let margin = 28; // (before windows.js has said where the window is: this far in from the sheet's edges)
  let rect = null; // the window on the sheet: { x, y, w, h } in points, on whole screen pixels
  let want = null; // the same as windows.js gave it (snapped again when the screen's scale changes)
  let move = null; // on its way to another frame: { from, to, t0, ms, hold }
  let open = false;
  let growing = false; // opening (or zooming): fitting waits until it is done
  let zoomed = false; // green light: the whole desktop; the window doesn't hug the picture then
  let resizing = false; // dragging an edge: hugging waits until it is let go
  let pressing = false;
  let chrome = true; // glass, traffic lights and buttons showing (mouse over it, building, just opened)
  let hovering = false;
  let over = []; // other programs' windows lying over it, on the sheet: { x, y, w, h } (windows.js lookOver)
  let hideTimer = null;
  let showUntil = 0;
  let editing = false;
  let routing = false; // the unlock route is up (EngineRoomView routing)
  let skying = false; // the time and weather bar is up (EngineRoomView skyBar)
  let shownBar = null; // the bar the stage makes room for, 'edit', 'route' or 'sky' (kept while it slides away)
  const barNow = () => (editing ? 'edit' : routing ? 'route' : skying ? 'sky' : null);
  const barH = () => (shownBar ? BAR[shownBar].h : 0);
  let lang = 'zh';
  let sysLang = 'zh';
  let accent = '#FBB954';
  const L = (zh, en) => (lang === 'en' ? en : zh);

  // ---- The window's pieces ----

  const SVG = (body, w = 12) => `<svg viewBox="0 0 16 16" width="${w}" height="${w}" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round">${body}</svg>`;
  // SF Symbols the Mac uses: minus.magnifyingglass, arrow.triangle.2.circlepath, trash, circle.fill.
  const ICON = {
    zoomOut: SVG('<circle cx="6.8" cy="6.8" r="4.8"/><path d="M10.3 10.3 14 14M4.6 6.8h4.4"/>'),
    turn: SVG('<path d="M2.6 7.2A5.4 5.4 0 0 1 12.4 4.3"/><path d="M13.4 8.8A5.4 5.4 0 0 1 3.6 11.7"/><path d="M12.9 1.6v3.1H9.8" fill="currentColor" stroke-width="1.2"/><path d="M3.1 14.4v-3.1h3.1" fill="currentColor" stroke-width="1.2"/>'),
    trash: SVG('<path d="M2.5 4h11M6 4V2.6h4V4M4 4l.7 9.6h6.6L12 4M6.6 6.6v4.6M9.4 6.6v4.6"/>'),
    coin: (s) => `<svg viewBox="0 0 10 10" width="${s}" height="${s}"><circle cx="5" cy="5" r="5" style="fill:var(--yellow)"/></svg>`,
    // cloud.sun: the room's time of day and weather
    sky: SVG('<circle cx="5.6" cy="5.4" r="2.4"/><path d="M5.6 1.2v.9M1.4 5.4h.9M2.6 2.4l.6.6M8.6 2.4l-.6.6"/><path d="M6.4 13.6h5.1a2.6 2.6 0 0 0 .2-5.2 3.4 3.4 0 0 0-6.4 1 2.1 2.1 0 0 0 1.1 4.2z"/>', 13),
  };
  const LIGHT = {
    close: '<svg viewBox="0 0 12 12"><path d="M3.6 3.6l4.8 4.8M8.4 3.6 3.6 8.4" stroke="rgba(0,0,0,.55)" stroke-width="1.3" stroke-linecap="round"/></svg>',
    min: '<svg viewBox="0 0 12 12"><path d="M3.2 6h5.6" stroke="rgba(0,0,0,.55)" stroke-width="1.4" stroke-linecap="round"/></svg>',
    zoom: '<svg viewBox="0 0 12 12"><path d="M6 3.1v5.8M3.1 6h5.8" stroke="rgba(0,0,0,.55)" stroke-width="1.4" stroke-linecap="round"/></svg>',
  };
  const el = (tag, cls, parent) => {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    parent?.append(e);
    return e;
  };
  const root = el('div', 'rw');
  root.id = 'rw';
  el('div', 'rw-sheet', root);
  const bar = el('div', 'rw-bar', root);
  let barDrag = false;
  const lights = el('div', 'rw-lights', bar);
  const [btnClose, btnMin, btnZoom] = ['close', 'min', 'zoom'].map((k) => {
    const b = el('button', `rw-light ${k}`, lights);
    b.innerHTML = LIGHT[k];
    return b;
  });
  const box = el('div', 'rw-box', root);
  // Up top: the level (opens the unlock route), a zoom-out pill when zoomed in and 「編輯」; while
  // building, a line saying what to do.
  const controls = el('div', 'rw-controls', box);
  const btnLevel = el('button', 'rw-level', controls);
  btnLevel.innerHTML = '<b></b><i class="rw-xp"><i></i></i><span class="rw-lvcoin"></span>';
  const btnOut = pill(null, ICON.zoomOut, controls);
  btnOut.classList.add('rw-out');
  el('span', 'rw-gap', controls);
  const hintEl = el('div', 'rw-hint', controls);
  // The room's time of day and weather (the settings' timeOfDay / weather): a pill; its bar comes down
  // from the top like the others.
  const btnSky = pill(null, ICON.sky, controls);
  btnSky.classList.add('rw-skybtn');
  const btnEdit = pill(L('編輯', 'Edit'), null, controls);
  // The build bar, coming down from the top.
  const editBar = el('div', 'rw-edit', box);
  const row = el('div', 'rw-row', editBar);
  const chips = el('div', 'rw-chips rw-scroll', row);
  const coinEl = el('div', 'rw-coin', row);
  const btnFlip = pill(null, ICON.turn, row);
  const btnTrash = pill(null, ICON.trash, row);
  const btnDone = el('button', 'rw-done', row);
  const tiles = el('div', 'rw-tiles rw-scroll', editBar);
  // The unlock route (the island's route page, narrow: one row), coming down the same way.
  const routeBar = el('div', 'rw-route', box);
  let routeView = null;
  // The time and weather bar: one row of little window views, the same way down.
  const skyBar = el('div', 'rw-skybar', box);
  const skyRow = el('div', 'rw-skyrow rw-scroll', skyBar);
  // Resize handles round the edges (a see-through frameless window has no border to grab).
  for (const edge of ['n', 's', 'e', 'w', 'ne', 'nw', 'se', 'sw']) el('div', `rw-edge ${edge}`, root).dataset.edge = edge;

  function pill(title, icon, parent) {
    const b = el('button', `rw-pill${title ? '' : ' icon'}`, parent);
    b.innerHTML = `${icon || ''}${title ? `<span>${title}</span>` : ''}`;
    return b;
  }

  // The window ops (windows.js roomWin, over 'room:win'); null when they can't be done.
  const win = (op, arg = {}) => desk.invoke('room:win', op, arg).catch(() => null);

  // ---- From windows.js ----

  function message(m) {
    // Where the window is, first (and whether or not this page knows it is the room window yet: the
    // first measuring must be for the window, not for the whole sheet).
    if (m.frame) framed(m);
    if ('own' in m) setOwn(!!m.own, m.margin);
    // Closed or minimized, the room keeps its characters going and draws nothing (room.js tick).
    if ('open' in m) state.hidden = !m.open;
    if ('battery' in m) state.battery = !!m.battery;
    if ('away' in m) state.away = !!m.away;
    if ('fullApp' in m) state.fullApp = !!m.fullApp;
    if ('covered' in m) state.covered = !!m.covered;
    if (m.over) over = m.over;
    if (!own) return;
    if ('zoomed' in m) zoomed = !!m.zoomed;
    if ('open' in m && !!m.open !== open) {
      open = !!m.open;
      if (!open) closed();
    }
    if ('growing' in m && m.growing) growing = true;
    if ('growing' in m && !m.growing) {
      growing = false;
      refit(); // grown (or zoomed): fit the room to the size it came out
    }
    // windows.js saw the mouse off the window with no button held: whatever was held is let go.
    if (m.letGo) {
      pressing = false;
      resizing = false;
      barDrag = false;
    }
    if (m.show) {
      showUntil = Date.now() + 1600; // just opened: seen for a moment, so you know where it is
      setChrome(true);
    }
    if ('inside' in m) {
      hover(!!m.inside);
      if (!m.inside && !pressing && !resizing) RoomApp.setIgnore(true);
    }
    // Out of the island's card: its glass shows the whole way, the card turning into the window.
    if ('emerge' in m) emerge(m.emerge);
    if (m.fade) fade(m.fade);
  }

  // The first word from windows.js: the window goes up round the room (hidden until 房間 opens it).
  function setOwn(on, m) {
    if (Number.isFinite(m)) margin = m;
    html.style.setProperty('--rw-m', `${margin}px`);
    if (!on || own) return;
    own = true;
    html.classList.add('roomwin');
    document.body.append(root);
    box.prepend(viewport);
    Object.assign(state, { toView, placeTag, placeHit, onFrame: frame, onLayout: laidOut, fades: true });
    // Hidden until the 房間 button opens it (it fades in then). (The page's body fades, not the page: the
    // ones in the air between the island and the room are drawn outside it, carry.js, and stay.)
    body.style.transition = 'none';
    body.style.opacity = open ? '1' : '0';
    RoomApp.setIgnore(true);
    measure();
    refit();
  }

  // Opening fades in along the grow curve (0.32 s); closing and minimizing fade out in 0.16 s. Closing
  // ('tuck') shrinks into the island instead, as the Mac's does (Tuck.swift).
  function fade(kind) {
    state.hidden = kind === 'out' || kind === 'tuck'; // windows.js hides the window after it
    if (kind === 'tuck') { tuck(); return; }
    untuck();
    if (kind === 'now') { body.style.transition = 'none'; body.style.opacity = '1'; return; }
    if (kind === 'in') {
      if (body.style.opacity !== '0') { body.style.transition = 'none'; body.style.opacity = '0'; }
      void body.offsetWidth;
      body.style.transition = 'opacity 0.32s cubic-bezier(0.2, 0.9, 0.3, 1)';
      body.style.opacity = '1';
    } else {
      body.style.transition = 'opacity 0.16s ease-in-out';
      body.style.opacity = '0';
    }
  }

  // Closed: the room (drawn once more without the ones who just took off for the island, carry.js closing)
  // shrinks into the island, the 房間 button with the card open, as it fades (0.34 s, the Mac's Tuck: the
  // same curve, gone by the time it gets there). Reduced motion, or no island to be seen: a fade.
  const TUCK_MS = 340;
  let tucks = [];
  let tuckId = 0;
  function untuck() {
    tuckId += 1;
    for (const a of tucks) a.cancel();
    tucks = [];
  }
  async function tuck() {
    untuck();
    const id = tuckId;
    RoomApp.paint();
    const still = matchMedia('(prefers-reduced-motion: reduce)').matches;
    const to = still || !rect ? null : await Promise.race([
      desk.invoke('carry:home').catch(() => null),
      new Promise((r) => setTimeout(() => r(null), 150)),
    ]);
    if (id !== tuckId || open) return; // opened again meanwhile
    if (!to || !rect || !(to.w > 0)) { fade('out'); return; }
    const k = Math.min(1, Math.max(0.04, (to.w * 0.9) / rect.w));
    const dx = to.x + to.w / 2 - (rect.x + rect.w / 2);
    const dy = to.y + to.h / 2 - (rect.y + rect.h / 2);
    body.style.transition = 'none';
    body.style.opacity = '1';
    root.style.transformOrigin = '50% 50%';
    const go = root.animate([{ transform: 'none' }, { transform: `translate(${dx}px, ${dy}px) scale(${k})` }],
      { duration: TUCK_MS, easing: 'cubic-bezier(0.5, 0, 0.75, 0.25)', fill: 'forwards' });
    tucks = [go, root.animate([{ opacity: 1 }, { opacity: 1, offset: 0.45 }, { opacity: 0 }], { duration: TUCK_MS, fill: 'forwards' })];
    go.finished.then(() => {
      if (id !== tuckId) return;
      body.style.opacity = '0';
      untuck();
    }, () => {});
  }

  // ---- Where the window is (windows.js setRoomFrame / animateRoom) ----

  // The Mac's open curve, CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1) (windows.js GROW).
  const GROW = (() => {
    const at = (a, b, t) => 3 * a * t * (1 - t) ** 2 + 3 * b * t * t * (1 - t) + t ** 3;
    return (x) => {
      let lo = 0;
      let hi = 1;
      for (let i = 0; i < 24; i++) { const m = (lo + hi) / 2; if (at(0.2, 0.3, m) < x) lo = m; else hi = m; }
      return at(0.9, 1, (lo + hi) / 2);
    };
  })();
  // On whole screen pixels: the room in it is pixel art, half a pixel off and it blurs.
  const px = (v) => Math.round(v * DPR) / DPR;
  const onPixels = (r) => ({ x: px(r.x), y: px(r.y), w: px(r.w), h: px(r.h) });
  // The window is here: drawn there, and measured at once, so the room this frame is laid out for it.
  function setRect(r) {
    if (rect && rect.x === r.x && rect.y === r.y && rect.w === r.w && rect.h === r.h) return;
    rect = r;
    Object.assign(root.style, { inset: 'auto', left: `${r.x}px`, top: `${r.y}px`, width: `${r.w}px`, height: `${r.h}px` });
    if (own) measure();
  }
  // { frame, from, ms, hold }: there at once, or (ms) on the way there from `from` (or from where it is).
  function framed(m) {
    want = m.frame;
    const to = onPixels(m.frame);
    if (m.ms > 0 && rect) {
      const from = m.from ? onPixels(m.from) : { ...rect };
      move = { from, to, t0: performance.now(), ms: m.ms, hold: !!m.hold };
      setRect(from);
      // The build bar on or off: the stage makes room for it as the window does, step for step.
      if (edWait) startEd(m.ms);
    } else {
      move = null;
      setRect(to);
    }
  }
  // Every frame, first thing: a step along the way.
  function stepMove() {
    if (!move) return;
    const t = Math.min(1, (performance.now() - move.t0) / move.ms);
    const k = GROW(t);
    const { from: a, to: b } = move;
    // Wrapping round the room: the room keeps to a straight line from where it is on the screen to
    // where it will be (the middle of the stage, at either end, on a whole screen pixel as centre()
    // puts it), not to the middle of each step's box: that is rounded to a screen pixel every step,
    // and the room shook by one on the way.
    if (move.hold && !move.c0) {
      const mid = (r, h) => ({ x: r.x + SIDE + px((r.w - 2 * SIDE) / 2), y: r.y + TITLE + h + px(Math.max(0, r.h - TITLE - SIDE - h) / 2) });
      move.c0 = mid(a, barH() * edK);
      move.c1 = mid(b, barH() * (edTween ? edTween.to : edK));
    }
    move.k = k;
    if (t >= 1) { setRect(b); move = null; return; }
    setRect(onPixels({ x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k, w: a.w + (b.w - a.w) * k, h: a.h + (b.h - a.h) * k }));
  }

  // Out of the island's 房間 button (windows.js openRoomWindow, emerge: { x, y, w, h } the button on
  // the sheet, ms). The window is already where it was last (nothing of it seen) and is first wrapped
  // round the room; the glass grows from the button to just round the room (its edges hugging the
  // island), the room growing along from the button's size, then (false, from windows.js) the glass
  // fades away and is the window's again.
  const sheet = root.querySelector('.rw-sheet');
  const PAD = 14; // glass round the picture
  const ease = (t) => (t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2);
  let emergeTo = null;
  let emergeDone = false; // grown (the room page's own clock)
  let emergeEnd = false; // windows.js says it's over: fade as soon as it has grown
  let emergeFade = null;
  const sheetAt = (r) => Object.assign(sheet.style, { inset: 'auto', left: `${r.x}px`, top: `${r.y}px`, width: `${r.w}px`, height: `${r.h}px` });
  // Where the island really is on the canvas (its solid pixels; the canvas has sky round it), 0..1.
  let tight = null;
  function measureTight() {
    try {
      const W = canvas.width;
      const H = canvas.height;
      if (!W || !H) return null;
      const d = canvas.getContext('2d').getImageData(0, 0, W, H).data;
      // Solid pixels per row and per column (every other one); a few lights drifting in the sky
      // don't count, only rows and columns with a fair share of the island in them.
      const rows = new Uint32Array(H);
      const cols = new Uint32Array(W);
      for (let y = 0; y < H; y += 2) {
        for (let x = 0, i = y * W * 4 + 3; x < W; x += 2, i += 8) {
          if (d[i] < 200) continue;
          rows[y]++;
          cols[x]++;
        }
      }
      const edges = (a) => {
        let top = 0;
        for (const v of a) if (v > top) top = v;
        const min = Math.max(3, top * 0.04);
        let lo = -1, hi = -1;
        for (let i = 0; i < a.length; i++) if (a[i] >= min) { if (lo < 0) lo = i; hi = i; }
        return [lo, hi];
      };
      const [y0, y1] = edges(rows);
      const [x0, x1] = edges(cols);
      if (x1 < 0 || y1 < 0) return null;
      return { x: x0 / W, y: y0 / H, w: (x1 + 2 - x0) / W, h: (y1 + 2 - y0) / H };
    } catch {
      return null;
    }
  }
  // Just round the island, in the window (box: SIDE in, TITLE down); cx, cy its middle in the box.
  const picRect = () => {
    const l = parseFloat(canvas.style.left) || 0;
    const t = parseFloat(canvas.style.top) || 0;
    const cw = parseFloat(canvas.style.width) || canvas.width / DPR;
    const chh = parseFloat(canvas.style.height) || canvas.height / DPR;
    const b = tight || { x: 0, y: 0, w: 1, h: 1 };
    const x = l + b.x * cw;
    const y = t + b.y * chh;
    const w = b.w * cw;
    const h = b.h * chh;
    return { x: SIDE + x - PAD, y: TITLE + y - PAD, w: w + 2 * PAD, h: h + 2 * PAD, cx: x + w / 2, cy: y + h / 2 };
  };
  function emerge(e) {
    if (e && e.w > 0 && e.h > 0 && e.ms > 0) {
      clearTimeout(emergeFade);
      emergeTo = e;
      emergeDone = false;
      emergeEnd = false;
      root.classList.remove('emerge-out');
      root.classList.add('emerge');
      clearTimeout(scaleTimer);
      box.style.transition = '';
      // The button, from the window's corner (the window can still move: it wraps round the room first).
      const from = () => ({ x: e.x - (rect ? rect.x : margin), y: e.y - (rect ? rect.y : margin), w: e.w, h: e.h });
      sheetAt(from());
      box.style.opacity = '0';
      // Lay the room out for the window, wrap the window round it (at once: none of it is seen yet),
      // so nothing is left to settle when it has grown; then grow.
      const ready = async () => {
        if (emergeTo !== e) return;
        const lay = () => {
          measure();
          lastFit = { size: boxSize(), bar: barNow() };
          ask(lastFit.size, lastFit.bar, true, true);
        };
        lay();
        const s = roomSize && hugSize(roomSize, barNow());
        const f = frameSize();
        if (s && !zoomed && (Math.abs(f.w - s.w) > 1 || Math.abs(f.h - s.h) > 1)) {
          await win('hug', { w: s.w, h: s.h, now: true });
          if (emergeTo !== e) return;
          lay();
        }
        sheetAt(from());
        tight = null;
        // Drawn at its new size by the next frame: find the island on it, then grow.
        requestAnimationFrame(() => requestAnimationFrame(() => {
          tight = measureTight();
          const t0 = performance.now();
          step(t0, t0);
        }));
      };
      const step = (t0, now) => {
        if (emergeTo !== e) return;
        const p = picRect();
        const b = from();
        const k = ease(Math.min(1, (now - t0) / e.ms));
        const cur = { x: b.x + (p.x - b.x) * k, y: b.y + (p.y - b.y) * k, w: b.w + (p.w - b.w) * k, h: b.h + (p.h - b.h) * k };
        sheetAt(cur);
        sheet.style.borderRadius = `${8 + 8 * k}px`;
        // The picture: the size of the glass, about its middle.
        const s = Math.max(0.02, Math.min(cur.w / p.w, cur.h / p.h));
        const dx = cur.x + cur.w / 2 - (p.x + p.w / 2);
        const dy = cur.y + cur.h / 2 - (p.y + p.h / 2);
        box.style.transformOrigin = `${p.cx}px ${p.cy}px`;
        box.style.transform = `translate(${dx}px, ${dy}px) scale(${s})`;
        box.style.opacity = '';
        if (now - t0 < e.ms) return requestAnimationFrame((n) => step(t0, n));
        box.style.transform = '';
        box.style.transformOrigin = '';
        emergeDone = true;
        if (emergeEnd) fadeEmerge();
      };
      ready();
    } else if (emergeTo) {
      emergeEnd = true;
      if (emergeDone) fadeEmerge();
    }
  }
  // Grown: the glass round the island fades away (0.5 s), then it is the window's glass again.
  function fadeEmerge() {
    if (!emergeTo) return;
    emergeTo = null;
    box.style.opacity = '';
    box.style.transform = '';
    box.style.transformOrigin = '';
    root.classList.add('emerge-out');
    showUntil = 0;
    clearTimeout(emergeFade);
    emergeFade = setTimeout(() => {
      root.classList.remove('emerge', 'emerge-out');
      for (const k of ['inset', 'left', 'top', 'width', 'height', 'borderRadius']) sheet.style[k] = '';
      refit();
    }, 520);
  }

  // Closed: building stops, whoever is carried lands, the blueprint question is forgotten.
  function closed() {
    if (drag?.carrying) RoomApp.dropAt(drag.carrying, drag.carrying.dragX || 0, drag.carrying.dragY || 0);
    // Out in the air in the hand: let go now (the window no longer takes the mouse, so no button up comes).
    if (drag?.handed) RoomCarry.up(drag.handed, null);
    drag = null;
    confirm = null;
    if (emergeTo) { emergeDone = true; fadeEmerge(); }
    if (state.editing) RoomEditor.op({ op: 'edit', on: false });
    setRoute(false);
    setSky(false);
    hovering = false;
    clearTimeout(hideTimer);
    hideTimer = null;
    RoomApp.setIgnore(true);
  }

  // ---- The glass comes and goes (RoomWindow.hover / syncChrome / setChrome) ----

  // In: at once. Out: a moment later, if it really is out (0.3 s).
  function hover(inside) {
    if (inside === hovering) return;
    hovering = inside;
    state.hovering = inside; // paused (room.js fps), it still moves with the pointer on it
    clearTimeout(hideTimer);
    hideTimer = null;
    if (inside) return setChrome(true);
    hideTimer = setTimeout(() => { hideTimer = null; sync(); }, 300);
  }

  // Seen while the mouse is on it, while building, while a button is held, and just after opening.
  function sync() {
    if (hideTimer || !open || !own) return;
    const busy = editing || routing || skying || growing || Date.now() < showUntil;
    if (hovering || busy) setChrome(true);
    else if (!pressing && !resizing) setChrome(false);
  }
  setInterval(sync, 200);

  function setChrome(on) {
    if (chrome === on) return;
    chrome = on;
    root.classList.toggle('chrome', on);
  }
  root.classList.add('chrome');

  // Where clicks go: the window (glass, edges) takes them; the shadow margin lets them through. Under
  // another program's window is not on it, though this page hears the mouse move there too (a sheet that
  // lets clicks fall through is told every move over it, whatever lies on top).
  const under = (x, y) => over.some((r) => x >= r.x && y >= r.y && x < r.x + r.w && y < r.y + r.h);
  const inFrame = (x, y, pad) => {
    const r = rect || { x: margin, y: margin, w: window.innerWidth - 2 * margin, h: window.innerHeight - 2 * margin };
    return x >= r.x - pad && y >= r.y - pad && x < r.x + r.w + pad && y < r.y + r.h + pad && !under(x, y);
  };
  window.addEventListener('mousemove', (e) => {
    if (!own) return;
    hover(inFrame(e.clientX, e.clientY, 0));
    if (!pressing && !resizing) RoomApp.setIgnore(!inFrame(e.clientX, e.clientY, 5));
  }, true);
  document.addEventListener('mouseleave', () => {
    if (!own || pressing || resizing) return;
    hover(false);
    RoomApp.setIgnore(true);
  });
  window.addEventListener('pointerdown', () => { pressing = true; }, true);
  window.addEventListener('pointerup', () => { pressing = false; }, true);

  // ---- Moving the window by its title bar (windows.js dragRoom follows the pointer) ----

  bar.addEventListener('pointerdown', (e) => {
    if (e.button !== 0 || e.target.closest('button')) return;
    e.preventDefault();
    try { bar.setPointerCapture(e.pointerId); } catch { /* a made-up event */ }
    pressing = true;
    barDrag = true;
    RoomApp.setIgnore(false);
    desk.send('room:drag', true);
  });
  const endBarDrag = () => {
    if (!barDrag) return;
    barDrag = false;
    pressing = false;
    desk.send('room:drag', false);
  };
  bar.addEventListener('pointerup', endBarDrag);
  bar.addEventListener('lostpointercapture', endBarDrag);
  bar.addEventListener('pointercancel', endBarDrag);

  // ---- Traffic lights and edges ----

  btnClose.addEventListener('click', () => desk.send('room:hide')); // like the island's 房間 button
  btnMin.addEventListener('click', () => win('min'));
  btnZoom.addEventListener('click', () => win('zoom'));

  for (const h of root.querySelectorAll('.rw-edge')) {
    h.addEventListener('pointerdown', (e) => {
      if (e.button !== 0) return;
      e.preventDefault();
      try { h.setPointerCapture(e.pointerId); } catch { /* a made-up event */ }
      resizing = true;
      beforeEd = null;
      RoomApp.setIgnore(false);
      win('resize', { edge: h.dataset.edge, on: true });
    });
    const end = () => {
      if (!resizing) return;
      resizing = false;
      win('resize', { on: false }).then(() => {
        // Let go: measure once more for the last size, and wrap the window round the room.
        if (lastFit) ask(boxSize(), lastFit.bar, false);
      });
    };
    h.addEventListener('pointerup', end);
    h.addEventListener('lostpointercapture', end);
  }

  // ---- Fitting the room to the window, and the window to the room (RoomWindow.fit / ask / hug) ----

  let boxW = 0;
  let boxH = 0;
  let lastFit = null; // { size, bar }: the space last measured for the room, and the bar up then
  let roomSize = null; // the picture, in points, as last laid out
  let drawn = null; // and its canvas, in pixels
  let askTimer = null;
  let asking = false;
  const FRAME_EXTRA = { w: SIDE * 2, h: TITLE + SIDE };
  // Room left round the picture in the box: 4 each side; 30 for the buttons up top and the name tags
  // below; a bar down, its height more (so the window grows by just the bar and the room stays put).
  const extra = (bar) => ({ w: 8, h: bar ? BAR[bar].h + 30 : 30 });
  const frameSize = () => (rect ? { w: rect.w, h: rect.h } : { w: window.innerWidth - 2 * margin, h: window.innerHeight - 2 * margin });
  const boxSize = () => ({ w: boxW, h: boxH });
  // The window that just holds this picture (one point more, so the zoom never drops a step); 520 wide
  // with a bar down.
  function hugSize(pic, bar) {
    const c = extra(bar);
    return {
      w: Math.max(bar ? BAR[bar].w : MIN.w, Math.ceil(pic.w) + c.w + FRAME_EXTRA.w + 1),
      h: Math.max(MIN.h, Math.ceil(pic.h) + c.h + FRAME_EXTRA.h + 1),
    };
  }

  // The box: the window less its title bar and sides (window.css .rw-box). From the frame itself,
  // not asked of the page: that rounds to whole points, and half a point is a screen pixel here.
  function measure() {
    if (rect) {
      boxW = Math.max(0, rect.w - 2 * SIDE);
      boxH = Math.max(0, rect.h - TITLE - SIDE);
    } else {
      boxW = box.clientWidth;
      boxH = box.clientHeight;
    }
  }
  new ResizeObserver(() => {
    if (!own) return;
    measure();
    settle(false);
    refit();
  }).observe(box);
  const refit = () => own && boxW > 0 && fit(boxSize(), barNow());

  // A bar down or up: the window becomes the size that holds this picture plus (or less) the bar, its
  // bottom edge staying put (it grows upwards as the bar comes down), so the room stays where it is on
  // the screen and doesn't shrink a step to make room for it.
  // (The window grows or shrinks smoothly, windows.js hugRoom; the stage makes room for the bar along
  // with it, startEd from framed. Where the window can't follow, the stage does it alone.)
  let hugging = false;
  // The picture as it was before building: where the screen can't hold it and the bar both, the room
  // goes down a step for the bar, and comes back to this after (not once an edge was dragged since).
  let beforeEd = null;
  async function fit(size, ed) {
    if (lastFit && lastFit.bar !== ed && roomSize && open && !growing && !zoomed && !resizing) {
      lastFit = { size, bar: ed };
      const pic = (!ed && beforeEd) || roomSize;
      beforeEd = ed ? beforeEd || roomSize : null;
      const t = hugSize(pic, ed);
      hugging = true;
      const got = await win('hug', { w: t.w, h: t.h, keepBottom: true });
      hugging = false;
      if (got) size = { w: got.w - FRAME_EXTRA.w, h: got.h - FRAME_EXTRA.h };
      // On its way (the frame comes in a message of its own, before or after this answer: framed
      // starts the stage with the window).
      if (got?.ms) growing = true;
      else if (edWait) startEd(380);
    } else if (edWait && !hugging) startEd(380);
    lastFit = { size, bar: ed };
    ask(size, ed, false);
  }

  // How big the room comes out in this space (whole zoom steps), then the window wraps round it.
  function ask(size, ed, force, now) {
    clearTimeout(askTimer);
    const go = () => {
      if (!own) return;
      const c = extra(ed);
      const lim = { w: Math.round(Math.max(200, size.w - c.w)), h: Math.round(Math.max(140, size.h - c.h)) };
      const now = state.islandLimit;
      if (force || !now || now.w !== lim.w || now.h !== lim.h) {
        state.islandLimit = lim;
        asking = true;
        // Only the space changed (an edge dragged, many times a second): the picture a step bigger
        // or smaller if it now is, nothing else. (A whole layout also sends everyone walking again.)
        if (force) RoomApp.layout(); else RoomApp.fitCanvas();
        asking = false;
      }
      // The picture as shown: a half step is drawn at the whole step above (geom).
      const shown = RoomApp.step() / RoomApp.Z();
      drawn = { w: canvas.width, h: canvas.height };
      roomSize = { w: (canvas.width * shown) / DPR, h: (canvas.height * shown) / DPR };
      hug(roomSize);
    };
    // While it grows: wait until it has (fitting halfway would pick a zoom for a size it won't stay).
    if (growing && !now) askTimer = setTimeout(go, 360);
    else go();
  }

  // The room a whole step bigger or smaller on the screen (frame() saw it): shown at the size it was
  // (s = old / new, times whatever it was still easing by) about the room's middle, then eased to the
  // new one along the Mac's curve (0.3 s), in the same frame the picture is resized, so it never
  // jumps or shows a frame at the wrong size. Not while it comes out of the island.
  let scaleTimer = null;
  function easeScale(s, c) {
    if (root.classList.contains('emerge')) return;
    const now = new DOMMatrixReadOnly(getComputedStyle(box).transform).a || 1;
    s *= now;
    if (!(s > 0.2 && s < 5) || Math.abs(s - 1) < 0.01) return;
    clearTimeout(scaleTimer);
    box.style.transition = 'none';
    box.style.transformOrigin = `${c.x}px ${c.y}px`;
    box.style.transform = `scale(${s})`;
    void box.offsetWidth;
    box.style.transition = 'transform 0.3s cubic-bezier(0.2, 0.9, 0.3, 1)';
    box.style.transform = 'scale(1)';
    scaleTimer = setTimeout(() => {
      if (root.classList.contains('emerge')) return;
      box.style.transition = '';
      box.style.transform = '';
      box.style.transformOrigin = '';
    }, 340);
  }

  // The picture changed size by itself (another plot, a blueprint): measure again for this window.
  function laidOut() {
    if (asking || !lastFit || !drawn) return;
    if (canvas.width !== drawn.w || canvas.height !== drawn.h) ask(lastFit.size, lastFit.bar, true);
  }

  // The window just round the picture, about its middle. Not while resizing (on letting go), zoomed or growing.
  function hug(pic) {
    if (!lastFit || !open || growing || root.classList.contains('emerge') || resizing || zoomed || pic.w <= 0) return;
    const s = hugSize(pic, lastFit.bar);
    const f = frameSize();
    if (Math.abs(f.w - s.w) <= 1 && Math.abs(f.h - s.h) <= 1) return;
    win('hug', { w: s.w, h: s.h });
  }

  Common.onDprChange((d) => {
    DPR = d;
    if (want && !move) setRect(onPixels(want));
    thumbs.clear();
    if (own && lastFit) ask(lastFit.size, lastFit.bar, true);
  });

  // ---- The camera: zoom 1-4x in whole steps, pan, follow (EngineRoomView) ----

  const cam = { s: 1, x: 0, y: 0, follow: null };
  let spring = null; // { to: { s, x, y }, v: { s, x, y }, k, c }
  let drag = null; // { start, from, panned, carrying }
  let pinch = null; // { s, x, y, at, timer }
  let pointer = null;

  // SwiftUI's spring(response:dampingFraction:), stepped by the frame loop.
  function animate(to, response, damping) {
    spring = { to: { ...cam, ...to }, v: spring?.v || { s: 0, x: 0, y: 0 }, k: (2 * Math.PI / response) ** 2, c: (4 * Math.PI * damping) / response };
    delete spring.to.follow;
  }
  function stepSpring(dt) {
    if (!spring) return;
    const { to, v, k, c } = spring;
    for (let t = 0; t < dt; t += 0.004) {
      const h = Math.min(0.004, dt - t);
      for (const key of ['s', 'x', 'y']) {
        v[key] += (-k * (cam[key] - to[key]) - c * v[key]) * h;
        cam[key] += v[key] * h;
      }
    }
    const still = Math.abs(cam.s - to.s) < 0.001 && Math.abs(cam.x - to.x) < 0.05 && Math.abs(cam.y - to.y) < 0.05
      && Math.abs(v.s) < 0.01 && Math.abs(v.x) < 1 && Math.abs(v.y) < 1;
    if (still) {
      Object.assign(cam, { s: to.s, x: to.x, y: to.y });
      spring = null;
    }
  }

  // Sizes this frame: the stage (the box less the build bar), points per picture pixel, the picture.
  let G = null;
  let heldK = 0;
  // How far down the bar is, 0...1: along the window's own curve while the window makes room for it
  // (framed), so the room stays where it is on the screen while the window grows round it.
  let edK = 0;
  let edTween = null; // { from, to, t0, ms }
  let edWait = false; // building just went on or off: the stage waits for the window to start moving
  function geom() {
    const z = RoomApp.Z();
    const pw = canvas.width;
    const ph = canvas.height;
    // The stage: the box under the bar, as far down as the bar is (edK).
    const top = barH() * edK;
    const st = { w: boxW, h: Math.max(0, boxH - top), top };
    let k = z;
    // Screen pixels a tile pixel, in half steps up to 4 (room.js fitStep: a half step is the picture
    // drawn at the whole step above, shown smaller); a window bigger than that takes it up more whole
    // steps here, so no wide empty ring round it. The same room left round it as ask() leaves
    // (extra): a step up here is a step up there, never one without the other.
    if (pw > 0 && ph > 0 && st.w > 0 && st.h > 0) {
      const f = Math.min(((st.w - 8) * DPR) / (pw / z), ((st.h - 30) * DPR) / (ph / z));
      k = f > 4.5 ? Math.floor(f) : RoomApp.halfStep(f);
      if (state.stepCap) k = Math.min(k, state.stepCap);
    }
    // The window on its way round the room (windows.js hugRoom): the room stays the size it is.
    if (move?.hold && heldK) k = heldK; else heldK = k;
    const ppx = k / z / DPR;
    return { z, k, st, ppx, pic: { w: pw * ppx, h: ph * ppx } };
  }
  // The biggest step a window this size holds of this room with the build bar up (the showreel keeps
  // the room to it, state.stepCap, so it stays one size when the bar comes and goes).
  function barStep(w, h, room = state.room) {
    const S = Iso.size(room);
    const f = Math.min(((w - 2 * SIDE - 8) * DPR) / S.w, ((h - TITLE - SIDE - EDIT_H - 30) * DPR) / S.h);
    return RoomApp.halfStep(f);
  }
  function startEd(ms) {
    edWait = false;
    const to = barNow() ? 1 : 0;
    // Another bar, not as high: on from as far down as the last one was, so the room doesn't jump.
    const was = barH();
    if (to) shownBar = barNow();
    if (was && barH() !== was) edK *= was / barH();
    edTween = edK === to ? null : { from: edK, to, t0: performance.now(), ms };
  }
  function stepEd() {
    if (!edTween) return;
    const t = Math.min(1, (performance.now() - edTween.t0) / edTween.ms);
    edK = edTween.from + (edTween.to - edTween.from) * GROW(t);
    if (t < 1) return;
    edK = edTween.to;
    edTween = null;
    if (!edK) shownBar = null;
    G = geom();
    settle(true);
  }
  const snap = (v) => Math.round(v * DPR) / DPR;
  // The middle of the picture in the box: the middle of the stage, moved by the camera. (The window on
  // its way round the room: along the room's own line, stepMove.)
  const centre = (g = G) => {
    if (move?.hold && move.c0 && rect) {
      const { c0, c1, k } = move;
      return { x: snap(c0.x + (c1.x - c0.x) * k - rect.x - SIDE + cam.x), y: snap(c0.y + (c1.y - c0.y) * k - rect.y - TITLE + cam.y) };
    }
    return { x: snap(g.st.w / 2 + cam.x), y: snap(g.st.top + g.st.h / 2 + cam.y) };
  };
  // A point on the canvas (room.js units: canvas pixels / DPR) -> where it is in the box.
  function toView(x, y) {
    const g = G || geom();
    const c = centre(g);
    const k = DPR * g.ppx * cam.s;
    return { x: c.x + x * k - (g.pic.w * cam.s) / 2, y: c.y + y * k - (g.pic.h * cam.s) / 2 };
  }
  // A point in the box -> 0...1 of the picture (null outside it), or pinned to its edge.
  function fraction(p, pin = false) {
    const g = G || geom();
    if (g.pic.w <= 0 || g.pic.h <= 0) return null;
    const c = centre(g);
    let fx = ((p.x - c.x) / cam.s + g.pic.w / 2) / g.pic.w;
    let fy = ((p.y - c.y) / cam.s + g.pic.h / 2) / g.pic.h;
    if (pin) return { x: Math.min(1, Math.max(0, fx)), y: Math.min(1, Math.max(0, fy)) };
    if (fx < 0 || fx > 1 || fy < 0 || fy > 1) return null;
    fx = Math.min(1, fx);
    fy = Math.min(1, fy);
    return { x: fx, y: fy };
  }
  // The room can't be dragged out of sight: only the side bigger than the stage moves, up to its edge.
  function clamp(o, s, g = G || geom()) {
    const mx = Math.max(0, (g.pic.w * s - g.st.w) / 2);
    const my = Math.max(0, (g.pic.h * s - g.st.h) / 2);
    return { x: Math.min(mx, Math.max(-mx, o.x)), y: Math.min(my, Math.max(-my, o.y)) };
  }
  function settle(animated) {
    const o = clamp(spring ? spring.to : cam, spring ? spring.to.s : cam.s);
    const at = spring ? spring.to : cam;
    if (o.x === at.x && o.y === at.y) return;
    if (animated || spring) animate(o, 0.38, 0.86);
    else Object.assign(cam, o);
  }
  // Zoom keeping the point under the mouse where it is.
  function zoom(s, from, at, animated) {
    const g = G || geom();
    const ax = at.x - g.st.w / 2;
    const ay = at.y - g.st.top - g.st.h / 2;
    const k = s / from.s;
    const o = clamp({ x: ax - (ax - from.x) * k, y: ay - (ay - from.y) * k }, s, g);
    if (animated) animate({ s, ...o }, 0.35, 0.85);
    else { spring = null; Object.assign(cam, { s, ...o }); }
  }
  function zoomOut() {
    cam.follow = null;
    animate({ s: 1, ...clamp({ x: 0, y: 0 }, 1) }, 0.45, 0.88);
  }

  // Who is under the mouse (feet to above the head, half a body either side).
  function hit(p) {
    const g = G || geom();
    const half = 14 * g.z * g.ppx * cam.s;
    let best = null;
    for (const v of state.views.values()) {
      if (!v.pos) continue;
      const foot = toView(v.pos.x, v.pos.bottom);
      const head = toView(v.pos.x, v.pos.top);
      if (Math.abs(p.x - foot.x) < half && p.y > head.y - 6 && p.y < foot.y + 6 && (!best || Math.abs(foot.x - p.x) < best.d)) best = { v, d: Math.abs(foot.x - p.x) };
    }
    return best?.v || null;
  }
  // The offset that puts a character in the middle of the stage.
  function aim(v, s) {
    const g = G || geom();
    const mid = (v.pos.top + v.pos.bottom) / 2;
    const dx = (v.pos.x * DPR * g.ppx - g.pic.w / 2) * s;
    const dy = (mid * DPR * g.ppx - g.pic.h / 2) * s;
    return clamp({ x: -dx, y: -dy }, s, g);
  }

  // Double-click: a character = the camera flies over and follows them; empty ground = back out
  // (already at 1x: in to 2x).
  function doubleClick(p) {
    const v = hit(p);
    if (v) {
      cam.follow = v.id;
      const s = Math.min(MAX_SCALE, Math.max(3, cam.s + 1));
      animate({ s, ...aim(v, s) }, 0.5, 0.82);
    } else if (cam.s > 1) {
      zoomOut();
    } else {
      cam.follow = null;
      zoom(2, { s: 1, x: cam.x, y: cam.y }, p, true);
    }
  }

  // Every frame, before the name tags are placed: follow, spring, and put the picture where the camera says.
  let lastStyle = '';
  let lastUnit = 0; // points on the screen per tile pixel, last frame
  let lastSoft = false;
  function frame(dt) {
    if (!own) return;
    stepMove();
    stepEd();
    G = geom();
    // A whole step bigger or smaller than last frame (the window grew, the room was laid out again):
    // eased from the size it was (easeScale).
    const unit = G.ppx * G.z;
    if (lastUnit && open && unit > 0 && Math.abs(unit - lastUnit) > 0.001 && G.st.w > 0) easeScale(lastUnit / unit, centre());
    lastUnit = unit;
    const v = cam.follow && state.views.get(cam.follow);
    if (cam.follow && !v) cam.follow = null;
    if (v?.pos && !pinch && !drag) {
      const o = aim(v, spring ? spring.to.s : cam.s);
      const at = spring ? spring.to : cam;
      if (Math.hypot(o.x - at.x, o.y - at.y) > 0.5) {
        if (spring) Object.assign(spring.to, o);
        else animate(o, 0.3, 1);
      }
    }
    stepSpring(dt);
    const c = centre();
    const w = G.pic.w * cam.s;
    const h = G.pic.h * cam.s;
    const style = `${snap(c.x - w / 2)}|${snap(c.y - h / 2)}|${w}|${h}`;
    if (style !== lastStyle) {
      lastStyle = style;
      canvas.style.left = `${snap(c.x - w / 2)}px`;
      canvas.style.top = `${snap(c.y - h / 2)}px`;
      canvas.style.width = `${w}px`;
      canvas.style.height = `${h}px`;
    }
    // Whole screen pixels a tile pixel: sharp squares. Shown smaller than drawn at a half step:
    // smoothed (dropping every third or fifth pixel would make the lines uneven).
    const per = G.k * cam.s;
    const soft = per < G.z - 0.01 && Math.abs(per - Math.round(per)) > 0.01;
    if (soft !== lastSoft) {
      lastSoft = soft;
      canvas.style.imageRendering = soft ? 'auto' : '';
    }
    btnOut.classList.toggle('on', cam.s > 1.001 && !editing);
    // The bar down as far as edK says (the window grows round it on the same curve), the buttons up top
    // under it.
    const top = G.st.top;
    const barKey = `${shownBar}|${top}`;
    if (barKey !== lastBar) {
      lastBar = barKey;
      for (const [b, kind] of [[editBar, 'edit'], [routeBar, 'route'], [skyBar, 'sky']]) {
        const on = shownBar === kind && top > 0.5;
        b.style.transform = on ? `translateY(${top - BAR[kind].h}px)` : '';
        b.style.visibility = on ? 'visible' : '';
      }
      controls.style.transform = top ? `translateY(${top}px)` : '';
    }
  }
  let lastBar = '';

  // Name tags under the feet and bubbles over the heads, the same size at any zoom (not drawn into the room).
  function placeTag(v, pos, b, now) {
    const g = G || geom();
    const foot = toView(pos.x, pos.bottom);
    const head = toView(pos.x, pos.top);
    const seen = foot.x > -40 && foot.x < boxW + 40 && foot.y > g.st.top && head.y < boxH + 20;
    v.plate.classList.toggle('rw-off', !seen);
    v.plate.style.left = `${foot.x}px`;
    v.plate.style.top = `${foot.y + 9}px`;
    // Popping out, changing and closing are the room's (room.js setBubble); here only where it goes.
    const cls = `tag bubble ${b && (b.cls === 'alert' || b.cls === 'success') ? b.cls : ''}`.trim();
    const show = RoomApp.setBubble(v, b, cls, now) && seen;
    if (v.bubble.classList.contains('hidden') === show) v.bubble.classList.toggle('hidden', !show);
    if (v.actor.kind === 'user') placeEarnBar(v, head, seen && !show && drag?.carrying !== v);
    if (!show) return;
    v.bubble.style.left = `${head.x}px`;
    v.bubble.style.top = `${head.y - 10}px`;
  }

  // A parcel's click box (room.js chest): from the picture (room.js units) to where it is in the box.
  function placeHit(el, x, y, w, h) {
    const g = G || geom();
    const a = toView(x, y);
    const k = DPR * g.ppx * cam.s;
    Object.assign(el.style, { left: `${a.x}px`, top: `${a.y}px`, width: `${w * k}px`, height: `${h * k}px` });
    el.hidden = a.y + h * k < g.st.top;
    el.at = { x: a.x, y: a.y, w: w * k, h: h * k }; // (where its coins come from when it is opened)
  }

  // Over your mate's head, the bar to its next coin (Common.earnClock); faint unless the mouse is on the
  // window; not while it talks (the bubble is there), is carried, or you're away.
  const earnStep = Common.earnClock();
  let earnAt = 0;
  function placeEarnBar(v, head, on) {
    const t = performance.now();
    const fill = earnStep(state.progress, v.actor, earnAt ? (t - earnAt) / 1000 : 0);
    earnAt = t;
    if (!v.earnbar) {
      v.earnbar = document.createElement('i');
      v.earnbar.className = 'earnbar hidden';
      v.earnbar.innerHTML = '<b></b>';
      v.plate.parentElement?.append(v.earnbar);
    }
    on = on && fill !== null && matesOn;
    v.earnbar.classList.toggle('hidden', !on);
    v.earnbar.classList.toggle('near', chrome);
    if (!on) return;
    v.earnbar.style.left = `${Math.round(head.x - 14)}px`;
    v.earnbar.style.top = `${Math.round(head.y - 10)}px`;
    v.earnbar.firstChild.style.width = `${(fill * 100).toFixed(1)}%`;
    // Each press of yours flashes its end; clear while you type (isle.js tickBar).
    const now = Date.now();
    const tick = now - Common.input.at < 160;
    const typing = Common.typing(now);
    if (tick !== v.earnbar.tick) { v.earnbar.tick = tick; v.earnbar.classList.toggle('tick', tick); }
    if (typing !== v.earnbar.typing) { v.earnbar.typing = typing; v.earnbar.classList.toggle('typing', typing); }
  }
  // A gain (progress.js 'coins'): rising over the head of the one it went to (Common.gainHtml). A
  // parcel's comes out of the parcel instead (parcelOpened).
  const gainText = (f) => Common.gainHtml(f, L, (x) => String(x ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c])));
  const parcelSeen = (c) => c?.type === 'chest' && c.hit?.at && !c.hit.hidden;
  desk.on('fx', (f) => {
    if (f.type === 'chest-open') { parcelOpened(f); return; }
    if (!own || !open || f.type !== 'coins' || !matesOn) return;
    if (f.source === 'chest' && state.fx.some(parcelSeen)) return;
    const v = state.views.get(f.actorId);
    if (!v?.pos || !v.plate.parentElement) return;
    const head = toView(v.pos.x, v.pos.top);
    if (head.x < 0 || head.x > boxW || head.y < (G || geom()).st.top || head.y > boxH) return;
    const el = document.createElement('div');
    el.className = 'gain';
    el.innerHTML = gainText(f);
    // Two at once (a job done and its tool use): the later one a line higher.
    const now = Date.now();
    v.gains = (v.gains || []).filter((t) => now - t < 700);
    el.style.left = `${Math.round(head.x)}px`;
    el.style.top = `${Math.round(head.y - 28 - 16 * v.gains.length)}px`;
    v.gains.push(now);
    v.plate.parentElement.append(el);
    setTimeout(() => el.remove(), 1500);
  });

  // ---- A parcel opened (room.js chest-open): its coins out of it and into the coin up top ----
  // The island's way (isle.js gainAt / coinsIn): "+5, the coin, 包裹" rises from the box; up to five
  // coins hop out of it one after another (0.22 s, then 90 ms apart, 0.52 s each) onto the coin by Lv,
  // which bumps as each lands and counts up from what you had to the new total (CrowdScreen wallet).
  const purse = { from: 0, to: 0, t0: 0, t1: 0, raf: 0 };
  const COIN_IN = 220;
  const COIN_GAP = 90;
  const COIN_FLY = 520;
  // The number the coin shows this moment: counting while coins land, else null (the total).
  function purseNow(now = Date.now()) {
    if (now >= purse.t1) return null;
    const k = Math.max(0, Math.min(1, (now - purse.t0) / Math.max(1, purse.t1 - purse.t0)));
    return Math.round(purse.from + (purse.to - purse.from) * k);
  }
  function parcelOpened(f) {
    const c = state.fx.find((e) => e.id === f.id);
    if (!own || !open || !matesOn || !parcelSeen(c) || !(f.coins > 0)) return;
    const at = c.hit.at;
    const x = at.x + at.w / 2;
    const y = at.y + at.h * 0.3;
    const el = document.createElement('div');
    el.className = 'gain';
    el.innerHTML = gainText({ amount: f.coins, xp: 0, source: 'chest' });
    el.style.left = `${Math.round(x)}px`;
    el.style.top = `${Math.round(at.y - 22)}px`;
    document.getElementById('overlay')?.append(el);
    setTimeout(() => el.remove(), 1500);
    coinsUp(f.coins, x, y);
  }
  function coinsUp(amount, x0, y0) {
    const coin = btnLevel.querySelector('.rw-lvcoin');
    if (btnLevel.hidden || !coin || !chrome) return;
    const b = box.getBoundingClientRect();
    const r = (coin.querySelector('svg') || coin).getBoundingClientRect();
    const x1 = r.left + r.width / 2 - b.left;
    const y1 = r.top + r.height / 2 - b.top;
    const n = Math.min(5, amount);
    const moving = !window.matchMedia?.('(prefers-reduced-motion: reduce)').matches;
    for (let i = 0; moving && i < n; i++) {
      const c = document.createElement('i');
      c.className = 'coin-fly rw-coinfly';
      c.style.left = `${Math.round(x0)}px`;
      c.style.top = `${Math.round(y0)}px`;
      c.style.setProperty('--dx', `${Math.round(x1 - x0)}px`);
      c.style.setProperty('--dy', `${Math.round(y1 - y0)}px`);
      const inner = document.createElement('i');
      c.style.animationDelay = inner.style.animationDelay = `${COIN_IN + i * COIN_GAP}ms`;
      c.append(inner);
      box.append(c);
      setTimeout(() => c.remove(), COIN_IN + i * COIN_GAP + COIN_FLY + 50);
      // As it lands, the coin up top bumps.
      setTimeout(() => { coin.classList.remove('bump'); void coin.offsetWidth; coin.classList.add('bump'); }, COIN_IN + i * COIN_GAP + COIN_FLY);
    }
    // Counting from what it showed (or the total less these) up to the total, as they land.
    const now = Date.now();
    const total = state.progress?.coins ?? 0;
    const shown = purseNow(now);
    purse.from = shown ?? Math.max(0, total - amount);
    purse.to = total;
    purse.t0 = now + (moving ? COIN_IN + COIN_FLY : 0);
    purse.t1 = purse.t0 + (moving ? (n - 1) * COIN_GAP + 200 : 1);
    const step = () => {
      showLevel();
      purse.raf = Date.now() < purse.t1 ? requestAnimationFrame(step) : 0;
    };
    cancelAnimationFrame(purse.raf);
    step();
  }

  // ---- Mouse on the room ----

  const local = (e) => {
    const r = box.getBoundingClientRect();
    return { x: e.clientX - r.left, y: e.clientY - r.top };
  };
  const onUi = (e) => !!e.target.closest?.('.rw-controls button, .rw-edit, .rw-route, .rw-skybar, .chest-hit');
  // Open hand over someone you can pick up, closed while dragging.
  function cursorAt(p) {
    box.style.cursor = drag?.panned ? 'grabbing' : !editing && hit(p) ? 'grab' : '';
  }

  // Drag a little = pan (or carry the character it started on); let go without moving = a click
  // (building: put the piece down, pick one up, take it away).
  box.addEventListener('pointerdown', (e) => {
    if (!own || e.button !== 0 || onUi(e)) return;
    try { box.setPointerCapture(e.pointerId); } catch { /* a made-up event */ }
    const p = local(e);
    drag = { start: p, from: { x: cam.x, y: cam.y }, panned: false, carrying: null };
  });
  box.addEventListener('pointermove', (e) => {
    if (!own) return;
    const p = local(e);
    pointer = p;
    const g = G || geom();
    if (drag) {
      if (!drag.panned && Math.hypot(p.x - drag.start.x, p.y - drag.start.y) > 4) {
        drag.panned = true;
        cam.follow = null;
        // Started on a character: pick them up (not pan).
        const v = !editing && hit(drag.start);
        if (v) {
          drag.carrying = v;
          RoomApp.grab(v);
        }
      }
      // Carried out of the window: into the air (carry.js), to the island if let go out there.
      const r = box.getBoundingClientRect();
      if (drag.carrying && (p.x < 0 || p.y < 0 || p.x > r.width || p.y > r.height) && window.RoomCarry) {
        const v = drag.carrying;
        drag.carrying = null;
        drag.handed = v.id;
        RoomCarry.lift(v, { x: e.clientX, y: e.clientY });
      }
      if (drag.handed) RoomCarry.move(drag.handed, { x: e.clientX, y: e.clientY });
      else if (drag.carrying) {
        const f = fraction(p, true);
        RoomApp.carry(drag.carrying, f.x * canvas.width, f.y * canvas.height);
      } else if (drag.panned) {
        spring = null;
        Object.assign(cam, clamp({ x: drag.from.x + p.x - drag.start.x, y: drag.from.y + p.y - drag.start.y }, cam.s));
      }
      cursorAt(p);
      return;
    }
    cursorAt(p);
    if (!editing || onUi(e)) return;
    const f = p.y > g.st.top && !under(e.clientX, e.clientY) ? fraction(p) : null;
    if (f) RoomEditor.op({ op: 'hover', x: f.x, y: f.y, shift: e.shiftKey });
    else RoomEditor.op({ op: 'leave' });
  });
  const letGo = (e) => {
    const d = drag;
    drag = null;
    if (!d) return;
    const p = local(e);
    cursorAt(p);
    if (d.handed) { RoomCarry.up(d.handed, { x: e.clientX, y: e.clientY }); return; }
    if (d.carrying) {
      const f = fraction(p, true);
      RoomApp.dropAt(d.carrying, f.x * canvas.width, f.y * canvas.height);
      return;
    }
    const g = G || geom();
    const f = !d.panned && editing && p.y > g.st.top ? fraction(p) : null;
    if (f) RoomEditor.op({ op: 'click', x: f.x, y: f.y, shift: e.shiftKey });
  };
  box.addEventListener('pointerup', letGo);
  box.addEventListener('pointercancel', letGo);
  box.addEventListener('pointerleave', () => {
    pointer = null;
    if (editing && !drag) RoomEditor.op({ op: 'leave' });
  });
  box.addEventListener('dblclick', (e) => {
    if (!own || editing || onUi(e)) return;
    doubleClick(local(e));
  });
  box.addEventListener('contextmenu', (e) => {
    if (!own) return;
    e.preventDefault();
    const v = !editing && !onUi(e) && hit(local(e));
    if (v) desk.send('actor:menu', v.id);
  });

  // Wheel: a mouse wheel notch zooms one step in or out; a touchpad's two fingers pan, its pinch zooms.
  box.addEventListener('wheel', (e) => {
    if (!own || e.target.closest('.rw-edit')) return;
    const p = local(e);
    const g = G || geom();
    if (p.y <= g.st.top) return;
    e.preventDefault();
    if (e.ctrlKey) {
      // Pinch: follows the fingers, then settles on the nearest whole step.
      if (!pinch) pinch = { s: cam.s, x: cam.x, y: cam.y, at: p };
      cam.follow = null;
      const s = Math.min(MAX_SCALE, Math.max(1, cam.s * Math.exp(-e.deltaY / 100)));
      zoom(s, pinch, pinch.at, false);
      clearTimeout(pinch.timer);
      pinch.timer = setTimeout(() => {
        const from = pinch;
        pinch = null;
        zoom(Math.round(cam.s), from, from.at, true);
      }, 180);
      return;
    }
    const notch = e.deltaMode === 1 || (e.wheelDeltaY && e.wheelDeltaY % 120 === 0 && !e.deltaX);
    if (notch) {
      const s = Math.min(MAX_SCALE, Math.max(1, Math.round(spring ? spring.to.s : cam.s) + (e.deltaY < 0 ? 1 : -1)));
      if (s === Math.round(spring ? spring.to.s : cam.s)) return;
      cam.follow = null;
      zoom(s, spring ? { ...spring.to } : { s: cam.s, x: cam.x, y: cam.y }, p, true);
      return;
    }
    if (!(cam.s > 1 || g.pic.h > g.st.h || g.pic.w > g.st.w)) return;
    cam.follow = null;
    spring = null;
    Object.assign(cam, clamp({ x: cam.x - e.deltaX, y: cam.y - e.deltaY }, cam.s));
  }, { passive: false });

  btnOut.addEventListener('click', zoomOut);
  btnEdit.addEventListener('click', () => RoomEditor.op({ op: 'edit', on: true }));

  // ---- Building: the hint up top and the bar at the bottom (EngineRoomView.controls / editBar) ----

  let shelf = 'furniture'; // which shelf's pieces show; 'house' = plots and blueprints
  let confirm = null; // the blueprint clicked once, waiting for the second click
  let shown = '';

  function hint(b) {
    if (b.note) return b.note;
    if (b.mode === 'erase') return L('指到的東西變紅，點一下拆掉，退一半金幣', 'What you point at turns red. Click to remove it for half its coins back');
    if (shelf === 'house') return L('點藍圖整間蓋好，地不夠的會幫你鋪', 'Click a blueprint to build the whole house; any ground it needs is laid too');
    if (shelf === 'terrain') {
      const on = b.build?.blocks.find((x) => x.on);
      if (on?.kind === 'stairs') return L('發綠光的格子可以放樓梯；沒有的話，先疊一塊方塊當高台', 'Green tiles can take stairs. None? Stack a block first to climb to');
      if (on?.kind === 'spiral') return L('發綠光的格子可以放旋轉樓梯，一格就繞上去', 'Green tiles can take a spiral stair: one tile winds up');
      return on ? L('點頂面往上疊，點側面往旁邊接，點空地往外鋪地', 'Click a top to stack, a side to extend, bare ground to lay more land') : L('選一種方塊或樓梯，再點房子蓋上去', 'Pick a block or stairs, then click the house to build');
    }
    if (shelf === 'floor' || shelf === 'wall') {
      const on = b.build?.[shelf].some((x) => x.on);
      if (shelf === 'wall' && b.build?.wall?.some((x) => x.on && x.id === 'rail')) return L('點地板的邊放欄杆，再點一次拆掉', 'Click the edge of a floor to put up a railing; click it again to take it down');
      if (shelf === 'wall') return on ? L('點地板的邊立一面牆；點同樣的牆拆掉，點別種牆換樣式', 'Click the edge of a floor to put up a wall; click the same wall to take it down, another kind to repaint it') : L('選一種牆或欄杆，再點地板的邊蓋上去', 'Pick a wall or the railing, then click the edge of a floor to build it');
      if (!on) return L('選一種地板，再點房子的地板換上去', 'Pick a floor, then click the house to lay it');
      return L('點一格換一格；按住 Shift 點，整層一起換', 'Click a tile to change it; Shift-click to change the whole storey');
    }
    return b.tool ? L('點房子放下去，點房子裡的東西可以搬', 'Click the house to place it. Click something in the house to move it') : L('選一樣零件，再點房子放下去', 'Pick a piece, then click the house to place it');
  }

  // The editor changed something (editor.js refresh): building on or off, and the bar redrawn if it shows something new.
  function changed() {
    if (!own) return;
    const b = RoomEditor.state();
    if (b.editing !== editing) {
      editing = b.editing;
      root.classList.toggle('editing', editing);
      if (editing) { cam.follow = null; routing = skying = false; root.classList.remove('routing', 'skying'); btnLevel.classList.remove('on'); btnSky.classList.remove('on'); }
      // The window grows (or shrinks) by the bar, and the stage with it: fit, then startEd.
      edWait = true;
      if (!refit()) startEd(380);
    }
    if (!editing) return;
    // The editor moved to another shelf (a piece picked up from the house, a block picked): follow it.
    if (b.tab && b.tab !== shelf && shelf !== 'house' && (BUILD_SHELVES.includes(b.tab) || BUILD_SHELVES.includes(shelf) || b.tool)) shelf = b.tab;
    const key = JSON.stringify([b, shelf, confirm, lang, accent]);
    if (key === shown) return;
    shown = key;
    render(b);
  }

  // The shelves that build the house itself: blocks and stairs, floors, walls.
  const BUILD_SHELVES = ['terrain', 'floor', 'wall'];
  const BUILD_NAMES = { terrain: ['方塊', 'Blocks'], floor: ['地板', 'Floors'], wall: ['牆', 'Walls'] };
  function render(b) {
    const cur = b.shelves.find((s) => s.id === shelf) || b.shelves[0];
    hintEl.textContent = hint(b);
    // Shelves, then 房子 (plots and blueprints).
    const chipsAt = chips.scrollLeft;
    chips.replaceChildren();
    const go = (id) => () => { shelf = id; confirm = null; RoomEditor.op({ op: 'shelf', id }); };
    const onPieces = !BUILD_SHELVES.includes(shelf) && shelf !== 'house';
    for (const s of b.shelves) chip(s.name, onPieces && s.id === cur?.id, go(s.id));
    if (b.build) for (const id of BUILD_SHELVES) chip(L(...BUILD_NAMES[id]), shelf === id, go(id));
    if (b.house) chip(L('房子', 'House'), shelf === 'house', go('house'));
    chips.scrollLeft = chipsAt;
    coinEl.innerHTML = `${ICON.coin(9)}<span>${b.coins}</span>`;
    btnFlip.hidden = !(b.tool && b.mode !== 'erase');
    btnFlip.title = L('轉向', 'Turn');
    btnTrash.classList.toggle('strong', b.mode === 'erase');
    btnTrash.title = L('拆除', 'Remove');
    btnDone.textContent = L('完成', 'Done');
    // The pieces on this shelf, or the plots and blueprints.
    const tilesAt = tiles.scrollLeft;
    tiles.replaceChildren();
    if (shelf === 'house' && b.house) {
      for (const l of b.house.lands) landTile(l);
      for (const p of b.house.plans) planTile(p);
    } else if (shelf === 'terrain' && b.build) {
      for (const k of b.build.blocks) buildTile(k, b);
    } else if ((shelf === 'floor' || shelf === 'wall') && b.build) {
      for (const k of b.build[shelf]) styleTile(k, b);
    } else {
      for (const i of cur?.items || []) partTile(i, b);
    }
    if (tiles.dataset.shelf === shelf) tiles.scrollLeft = tilesAt;
    tiles.dataset.shelf = shelf;
  }

  function chip(title, on, click) {
    const c = el('button', `rw-chip${on ? ' on' : ''}`, chips);
    c.textContent = title;
    c.addEventListener('click', click);
  }

  const PIECE = 96; // a tile of the build bar (RoomStage pieceW; window.css .rw-edit .rw-tile is its height)
  function tile({ on, dim = false, width = PIECE, help, click }) {
    const t = el('button', `rw-tile${on ? ' on' : ''}${dim ? ' dim' : ''}`, tiles);
    t.style.width = `${width}px`;
    t.title = help;
    t.addEventListener('click', click);
    return t;
  }
  function price(n, parent) {
    const p = el('div', 'rw-price', parent);
    p.innerHTML = `${ICON.coin(7)}<span>${n}</span>`;
  }
  function partTile(i, b) {
    const on = b.tool?.type === i.type && b.mode !== 'erase';
    const t = tile({ on, help: i.name, click: () => { confirm = null; RoomEditor.op({ op: 'pick', type: i.type }); } });
    t.append(thumb(`obj:${i.type}`, 84, 84));
    price(i.price, t);
  }
  function buildTile(k, b) {
    const on = k.on && b.mode !== 'erase';
    const t = tile({
      on, dim: !k.have, help: k.have ? k.name : L(`還沒解鎖「${k.name}」，到招募抽抽看`, 'Not unlocked yet. Try Recruit'),
      click: () => { confirm = null; RoomEditor.op({ op: 'block', kind: k.kind, id: k.id }); },
    });
    t.append(thumb(`block:${k.id}`, 84, 84));
    price(k.price, t);
  }
  function styleTile(k, b) {
    const on = k.on && b.mode !== 'erase';
    const t = tile({
      on, dim: !k.have, help: k.have ? k.name : L(`還沒解鎖「${k.name}」，到招募抽抽看`, 'Not unlocked yet. Try Recruit'),
      click: () => { confirm = null; RoomEditor.op({ op: 'paint', key: k.kind, id: k.id }); },
    });
    t.append(thumb(`${k.kind}:${k.id}`, 84, 84));
    el('div', 'rw-n', t).textContent = k.name;
  }
  function landTile(l) {
    const t = tile({
      on: l.on, dim: !l.have,
      help: l.have ? L(`換成 ${l.n}×${l.n} 的地`, `Switch to a ${l.n}×${l.n} plot`) : L('還沒解鎖，到招募抽抽看', 'Not unlocked yet. Try Recruit'),
      click: () => { confirm = null; RoomEditor.op({ op: 'land', n: l.n }); },
    });
    t.append(thumb(`land:${l.n}`, 84, 84, true));
    el('div', 'rw-n', t).textContent = `${l.n}×${l.n}`;
  }
  // A blueprint: one click asks what it costs, a second click builds the whole house (with the price
  // seen; if it changed meanwhile the editor says the new one).
  function planTile(p) {
    const ok = p.fits && p.missing === 0;
    const asking = confirm === p.id;
    const line = asking ? (p.pay > 0 ? L(`再點一下：付 ${p.pay}`, `Click again: pay ${p.pay}`) : p.pay < 0 ? L(`再點一下：退 ${-p.pay}`, `Click again: ${-p.pay} back`) : L('再點一下蓋', 'Click again to build'))
      : !p.fits ? L(`要 ${p.need}×${p.need} 的地`, `Needs a ${p.need}×${p.need} plot`) : p.missing > 0 ? L(`還缺 ${p.missing} 樣`, `${p.missing} missing`) : p.on ? L('現在住這間', 'Living here') : L(`${p.total} 金幣`, `${p.total} coins`);
    const t = tile({
      on: p.on, dim: !ok, width: 140, help: p.desc,
      click: () => {
        if (!ok) { confirm = null; RoomEditor.op({ op: 'plan', id: p.id, dry: true }); return; }
        if (asking) { confirm = null; RoomEditor.op({ op: 'plan', id: p.id, pay: p.pay }); } else { confirm = p.id; changed(); }
      },
    });
    t.classList.toggle('asking', asking);
    t.append(thumb(`bp:${p.id}`, 128, 68, true));
    el('div', 'rw-name', t).textContent = p.name;
    el('div', `rw-line ${asking ? 'asking' : p.on ? '' : ok ? 'ok' : 'no'}`, t).textContent = line;
  }

  // Pictures of the pieces (the room page's own, 1 tile pixel = 1 px), less the empty space round them:
  // whole screen pixels when they fit bigger, up to 3 times (a mug is not to be bigger than a sofa),
  // scaled down smoothly otherwise (whole houses, plots).
  const thumbs = new Map(); // id -> { url, w, h }
  // Only the part with something drawn on it (as it is when there is none). RoomThumbs.trimmed on the Mac.
  function trimmed(img) {
    const w = img.naturalWidth;
    const h = img.naturalHeight;
    const c = document.createElement('canvas');
    c.width = w;
    c.height = h;
    const x = c.getContext('2d', { willReadFrequently: true });
    x.drawImage(img, 0, 0);
    const { data } = x.getImageData(0, 0, w, h);
    let [x0, y0, x1, y1] = [w, h, -1, -1];
    for (let i = 3, n = 0; i < data.length; i += 4, n += 1) {
      if (data[i] <= 8) continue;
      const px0 = n % w;
      const py0 = (n - px0) / w;
      x0 = Math.min(x0, px0); x1 = Math.max(x1, px0);
      y0 = Math.min(y0, py0); y1 = Math.max(y1, py0);
    }
    if (x1 < x0) return null;
    const out = document.createElement('canvas');
    out.width = x1 - x0 + 1;
    out.height = y1 - y0 + 1;
    out.getContext('2d').drawImage(c, -x0, -y0);
    return { url: out.toDataURL('image/png'), w: out.width, h: out.height };
  }
  function thumb(id, W, H, smooth = false) {
    const wrap = el('div', 'rw-thumb');
    wrap.style.width = `${W}px`;
    wrap.style.height = `${H}px`;
    let t = thumbs.get(id);
    if (t === undefined) {
      const b64 = window.__islandIcon?.(id);
      t = b64 ? { url: `data:image/png;base64,${b64}`, w: 0, h: 0 } : null;
      thumbs.set(id, t);
    }
    if (!t) return wrap;
    const img = el('img', '', wrap);
    img.draggable = false;
    const size = () => {
      const k0 = Math.min(W / t.w, H / t.h);
      if (!smooth && k0 >= 1) {
        const k = Math.floor(Math.min(3, k0) * DPR);
        img.style.width = `${(t.w * k) / DPR}px`;
        img.style.height = `${(t.h * k) / DPR}px`;
        img.style.imageRendering = 'pixelated';
      } else {
        img.style.width = `${t.w * k0}px`;
        img.style.height = `${t.h * k0}px`;
      }
    };
    if (t.w) {
      img.src = t.url;
      size();
      return wrap;
    }
    img.addEventListener('load', () => {
      // (A sky is a whole view: nothing to take off.)
      if (!t.w) Object.assign(t, (!id.startsWith('sky:') && trimmed(img)) || { w: img.naturalWidth, h: img.naturalHeight });
      size();
      if (img.src !== t.url) img.src = t.url;
    }, { once: true });
    img.src = t.url;
    return wrap;
  }

  btnFlip.addEventListener('click', () => RoomEditor.op({ op: 'flip' }));
  btnTrash.addEventListener('click', () => RoomEditor.op({ op: 'erase', on: RoomEditor.state().mode !== 'erase' }));
  btnDone.addEventListener('click', () => { confirm = null; RoomEditor.op({ op: 'edit', on: false }); });
  // A mouse wheel scrolls the shelves sideways.
  for (const s of [chips, tiles]) {
    s.addEventListener('wheel', (e) => {
      if (Math.abs(e.deltaY) <= Math.abs(e.deltaX)) return;
      e.preventDefault();
      s.scrollLeft += e.deltaY;
    }, { passive: false });
  }

  // ---- Language and theme colour (the island's settings) ----

  function applySettings(s) {
    if (!s) return;
    const l = s.language || 'system';
    lang = l === 'system' ? sysLang : l;
    window.Common?.setLang?.(lang);
    accent = window.Common.applyTheme(s.island?.theme)[3];
    btnEdit.querySelector('span').textContent = L('編輯', 'Edit');
    btnSky.title = L('時間和天氣', 'Time and weather');
    btnOut.title = L('縮小', 'Zoom out');
    btnClose.title = L('關閉', 'Close');
    btnMin.title = L('縮到最小', 'Minimize');
    btnZoom.title = L('放大到整個桌面', 'Fill the desktop');
    matesOn = s.island?.mates !== false;
    if (!matesOn) setRoute(false);
    if (skying) drawSkyBar(s);
    showLevel();
    if (own && editing) changed();
  }

  // ---- Time of day and weather (RoomStage skyBar): the clock or fixed, the season's or fixed ----
  // Each tile is a symbol (symbols.js: the SF Symbol the Mac's tile shows) and its name.

  const TIMES = [['clock', '跟著時鐘', 'Clock', 'clock'], ['day', '白天', 'Day', 'sun'], ['dusk', '傍晚', 'Dusk', 'sunHorizon'], ['night', '夜晚', 'Night', 'moonStars']];
  const SKIES = [['auto', '隨季節', 'Seasons', 'calendar'], ['clear', '晴天', 'Clear', 'sun'], ['rain', '下雨', 'Rain', 'cloudRain'],
    ['snow', '下雪', 'Snow', 'snowflake'], ['petals', '櫻花', 'Petals', 'flower'], ['leaves', '落葉', 'Leaves', 'leaf']];
  function drawSkyBar(sets) {
    const S = sets || state.settings || {};
    const time = S.timeOfDay || 'clock';
    const weather = S.weather || 'auto';
    const keep = skyRow.scrollLeft;
    skyRow.innerHTML = '';
    const group = (title, list, key, now) => {
      const g = el('div', 'rw-skygrp', skyRow);
      el('small', '', g).textContent = title;
      const row = el('div', 'rw-skytiles', g);
      for (const [id, zh, en, sym] of list) {
        const t = el('button', `rw-tile rw-skytile${now === id ? ' on' : ''}`, row);
        t.dataset[key] = id;
        el('div', 'rw-skypic', t).innerHTML = window.Symbols.ic(sym);
        el('div', 'rw-name', t).textContent = L(zh, en);
      }
    };
    group(L('時間', 'Time'), TIMES, 'time', time);
    el('i', 'rw-skysep', skyRow);
    group(L('天氣', 'Weather'), SKIES, 'sky', weather);
    // The skies from the recruit machine: their pictures (as the build bar's pieces), dim until pulled.
    el('i', 'rw-skysep', skyRow);
    const g = el('div', 'rw-skygrp', skyRow);
    el('small', '', g).textContent = L('特別天氣', 'Special');
    const row = el('div', 'rw-skytiles', g);
    const owned = new Set(state.progress?.owned || []);
    for (const [id, zh, en] of PULLED) {
      const have = owned.has(`sky:${id}`);
      const t = el('button', `rw-tile rw-skytile${have && weather === id ? ' on' : ''}${have ? '' : ' dim'}`, row);
      if (have) t.dataset.sky = id;
      t.title = have ? L(zh, en) : L(`還沒解鎖「${zh}」，到招募抽抽看`, `Not unlocked yet: ${en}. Try Recruit`);
      t.append(thumb(`sky:${id}`, 60, 52));
      el('div', 'rw-name', t).textContent = L(zh, en);
    }
    skyKey = pulledKey();
    skyRow.scrollLeft = keep;
  }
  const PULLED = [['fireflies', '螢火蟲', 'Fireflies'], ['aurora', '極光', 'Aurora'], ['fireworks', '煙火', 'Fireworks'], ['fullmoon', '滿月', 'Full Moon'], ['bats', '蝙蝠', 'Bats'], ['meteors', '流星雨', 'Meteor Shower'], ['lanterns', '天燈夜', 'Lantern Night'], ['milkyway', '銀河', 'Milky Way'], ['ufo', '幽浮', 'UFO']];
  // Which of them are pulled: the bar is drawn again when that changes (not on every progress tick).
  const pulledKey = () => (state.progress?.owned || []).filter((id) => id.startsWith('sky:')).sort().join();
  let skyKey = '';
  function setSky(on) {
    on = !!on && !editing;
    if (on === skying) return;
    skying = on;
    if (on && routing) { routing = false; root.classList.remove('routing'); btnLevel.classList.remove('on'); }
    root.classList.toggle('skying', on);
    btnSky.classList.toggle('on', on);
    if (on) { drawSkyBar(); skyRow.scrollLeft = 0; }
    // The window grows (or shrinks) by the bar, and the stage with it: fit, then startEd.
    edWait = true;
    if (!refit()) startEd(380);
  }
  btnSky.addEventListener('click', (e) => { e.stopPropagation(); setSky(!skying); });
  skyBar.addEventListener('click', (e) => {
    const b = e.target.closest('[data-time],[data-sky]');
    if (!b) return;
    const patch = b.dataset.time ? { timeOfDay: b.dataset.time } : { weather: b.dataset.sky };
    state.settings = { ...(state.settings || {}), ...patch };
    drawSkyBar();
    desk.invoke('settings:set', patch);
  });
  // A mouse wheel scrolls the row sideways, as the build bar's tiles.
  skyBar.addEventListener('wheel', (e) => {
    if (Math.abs(e.deltaY) <= Math.abs(e.deltaX)) return;
    e.preventDefault();
    skyRow.scrollLeft += e.deltaY;
  }, { passive: false });

  // ---- The level up top and the unlock route under the room (EngineRoomView levelChip / routeBar) ----

  let matesOn = true;
  // Lv, the bar to the next level and the coins; seen with the mates on (Config.matesOn).
  function showLevel() {
    const p = state.progress;
    btnLevel.hidden = !matesOn || !p?.level;
    if (btnLevel.hidden) return;
    const span = p.levelCeil - p.levelFloor;
    const got = p.xp - p.levelFloor;
    btnLevel.querySelector('b').textContent = `Lv ${p.level}`;
    btnLevel.querySelector('.rw-xp > i').style.width = `${span > 0 ? Math.max(0, Math.min(100, (got / span) * 100)) : 100}%`;
    // (Every tool call sends the progress: the coin is drawn again only when it changed.)
    const coin = btnLevel.querySelector('.rw-lvcoin');
    // (A parcel's coins landing: the count on its way up to the total; the total may come after them.)
    if (purse.t1 > Date.now() && (p.coins || 0) > purse.to) purse.to = p.coins;
    const coins = purseNow() ?? (p.coins || 0);
    const coinKey = `${p.bonus}|${L('zh', 'en')}`;
    if (coin.dataset.key !== coinKey) {
      coin.dataset.key = coinKey;
      coin.innerHTML = `${window.Common.coinRing(p.bonus)}<span></span>`;
      coin.title = window.Common.coinRingTip(p.bonus, L);
    }
    if (coin.lastChild.textContent !== String(coins)) coin.lastChild.textContent = coins;
    const left = Math.max(0, Math.ceil(span - got));
    const next = Catalog.STAGES.find((st) => st.level > (p.open || p.level));
    const stop = next ? window.IsleElements?.route?.stopName(next.level, L) : '';
    btnLevel.title = stop ? L(`還差 ${left} 經驗升級，下一站「${stop}」。點開看路線、怎麼賺`, `${left} XP to the next level. Next stop: ${stop}. Click for the route and ways to earn`)
      : L(`還差 ${left} 經驗升級。點開看路線、怎麼賺`, `${left} XP to the next level. Click for the route and ways to earn`);
    routeView?.update();
    if (skying && pulledKey() !== skyKey) drawSkyBar();
  }
  // The route page wants a few things the island gives its elements (isle.js kit): here, from this page.
  const routeKit = {
    L: (zh, en) => L(zh, en),
    esc: Glyphs.esc,
    plate: (cls) => { const e = document.createElement('div'); e.className = `plate ${cls}`; return e; },
    ic: (...a) => window.Symbols.ic(...a),
    addIcons: (map) => window.Symbols.add(map),
    live: (fn) => fn(),
    settings: () => state.settings,
    progress: () => state.progress,
    actors: () => [],
    // The level-up gift is pulled at the island's 招募.
    go: () => desk.invoke('recruit:open'),
  };
  function setRoute(on) {
    on = !!on && own && !editing && matesOn && !!window.IsleElements?.route;
    if (on === routing) return;
    routing = on;
    if (on && skying) { skying = false; root.classList.remove('skying'); btnSky.classList.remove('on'); }
    root.classList.toggle('routing', on);
    btnLevel.classList.toggle('on', on);
    if (on) {
      if (!routeView) {
        routeView = window.IsleElements.route.make(0, routeKit, { narrow: true });
        routeBar.append(routeView.el);
      }
      routeView.reset?.();
      routeView.update();
    }
    // The window grows (or shrinks) by the bar, and the stage with it: fit, then startEd.
    edWait = true;
    if (!refit()) startEd(380);
  }
  btnLevel.addEventListener('click', () => setRoute(!routing));
  desk.on('settings', applySettings);
  desk.invoke('init').then((init) => {
    sysLang = init.systemLang === 'en' ? 'en' : 'zh';
    applySettings(init.settings);
  });

  // For the ones in the air (carry.js), in points on the sheet (the page's own): is a point on the window, how far off it;
  // a point on it <-> the canvas (device pixels, pinned to the picture); room.js units -> the sheet; how many
  // points a mini pixel of a character is in the room; and whether the window has opened all the way.
  const carryGeo = {
    open: () => own && open && !state.hidden,
    inside: (p) => own && open && !!rect && !!p && p.x >= rect.x && p.x <= rect.x + rect.w && p.y >= rect.y && p.y <= rect.y + rect.h,
    // How far a point is off the window (0 on it; not open: Infinity).
    away: (p) => (own && open && !!rect && !!p
      ? Math.hypot(Math.max(rect.x - p.x, 0, p.x - rect.x - rect.w), Math.max(rect.y - p.y, 0, p.y - rect.y - rect.h)) : Infinity),
    toCanvas(p) {
      const r = box.getBoundingClientRect();
      const f = fraction({ x: p.x - r.left, y: p.y - r.top }, true);
      return f && { x: f.x * canvas.width, y: f.y * canvas.height };
    },
    fromRoom(x, y) {
      const r = box.getBoundingClientRect();
      const q = toView(x, y);
      return { x: r.left + q.x, y: r.top + q.y };
    },
    fromCanvas: (x, y) => carryGeo.fromRoom(x / RoomApp.dpr(), y / RoomApp.dpr()),
    charK: () => toView(2 * RoomApp.Z() / RoomApp.dpr(), 0).x - toView(0, 0).x,
    settled: () => own && open && !!rect && !growing && !move && (!emergeTo || emergeDone) && (G || geom()).pic.w > 0,
  };

  window.RoomWin = { message, changed, cam, geom: () => geom(), fit: refit, chrome: () => chrome, barStep, progress: showLevel, carry: carryGeo };
})();
