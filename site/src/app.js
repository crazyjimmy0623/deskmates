// The page's moving parts. The house and the buddies come from the game itself (src/shared/ and
// its pictures in src/art, copied to app/ by build.mjs), so the site always shows what the app shows.
// The pictures are fetched first (Art.preload) so drawing never waits on the network.
(async () => {
  try { await window.Art?.preload(); } catch { /* drawn as they arrive instead */ }
  // 'load' may have passed while the pictures were on their way.
  const onLoad = (fn) => { if (document.readyState === 'complete') fn(); else addEventListener('load', fn); };
  const T = window.DM || {};
  const $ = (id) => document.getElementById(id);
  const still = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const picked = (name) => document.querySelector(`input[name="${name}"]:checked`)?.value;

  // A language picked by hand is kept, so the first-visit redirect (index.html) leaves it alone.
  for (const a of document.querySelectorAll('a[hreflang][lang]')) {
    a.addEventListener('click', () => { try { localStorage.setItem('deskmates-lang', a.lang.startsWith('zh') ? 'zh' : 'en'); } catch { /* not kept */ } });
  }

  // ---- Island: the clock, and opening on a tap ------------------------------------------
  const clock = $('clock');
  const tickClock = () => {
    const d = new Date();
    clock.dateTime = d.toISOString();
    clock.textContent = d.toLocaleTimeString(document.documentElement.lang, { hour: 'numeric', minute: '2-digit' });
  };
  tickClock();
  setInterval(tickClock, 10000);

  const island = $('island');
  const toggle = $('islandToggle');
  const setOpen = (open) => {
    island.classList.toggle('open', open);
    toggle.setAttribute('aria-expanded', String(open));
  };
  toggle.addEventListener('click', () => setOpen(!island.classList.contains('open')));
  island.addEventListener('click', (e) => { if (e.target.closest('a')) setOpen(false); });
  document.addEventListener('click', (e) => { if (!island.contains(e.target)) setOpen(false); });
  document.addEventListener('keydown', (e) => {
    if (e.key !== 'Escape') return;
    if (island.contains(document.activeElement)) toggle.focus({ preventScroll: true });
    setOpen(false);
  });
  island.addEventListener('focusout', e => {
    if (e.relatedTarget && !island.contains(e.relatedTarget)) setOpen(false);
  });

  // ---- The island follows the page ---------------------------------------------------------
  // At the top of the page a wide island opens into its row of tabs (style.css), a moment after
  // the page appears. Further down it closes, and its right side names the part being read.
  const here = $('here');
  const places = [...island.querySelectorAll('.tabs a[href^="#"]')]
    .map((a) => ({ a, el: document.getElementById(a.hash.slice(1)) }))
    .filter((p) => p.el);
  let now = null;
  let arrived = still; // the island opens a beat after the page does, so the opening is seen
  let asked = null;   // the part a link was pressed for: the last ones cannot reach the top of the window
  let rest = null;    // where the page came to rest after that press; moving on from there lets go of it
  let resting = 0;
  const place = () => {
    const line = innerHeight * 0.4;
    const end = innerHeight + scrollY >= document.documentElement.scrollHeight - 2;
    if (asked && rest !== null && Math.abs(scrollY - rest) > 40) asked = null;
    let at = asked;
    let top = -Infinity;
    if (!at) for (const p of places) {
      const t = p.el.getBoundingClientRect().top;
      if ((end || t <= line) && t > top) { at = p; top = t; }
    }
    if (at === now) return;
    now = at;
    for (const p of places) {
      p.a.classList.toggle('at', p === now);
      if (p === now) p.a.setAttribute('aria-current', 'true'); else p.a.removeAttribute('aria-current');
    }
    const away = !!now && now.el.id !== 'house';
    island.classList.toggle('away', away);
    if (arrived) island.classList.toggle('top', !away);
    if (!away) return;
    here.textContent = now.a.textContent;
    if (!still) { here.classList.remove('swap'); void here.offsetWidth; here.classList.add('swap'); }
  };
  let placing = 0;
  const placeSoon = () => { if (!placing) placing = requestAnimationFrame(() => { placing = 0; place(); }); };
  const settle = () => { clearTimeout(resting); resting = setTimeout(() => { if (asked) rest = scrollY; }, 180); };
  addEventListener('scroll', () => { placeSoon(); if (asked && rest === null) settle(); }, { passive: true });
  addEventListener('resize', placeSoon);
  document.addEventListener('click', (e) => {
    const a = e.target.closest('a[href^="#"]');
    asked = (a && places.find((p) => p.el.id === a.hash.slice(1))) || null;
    rest = null;
    if (asked) settle();
    placeSoon();
  });
  // Scrolling by hand takes over again.
  for (const type of ['wheel', 'touchmove', 'keydown']) {
    addEventListener(type, () => { if (asked) { asked = null; placeSoon(); } }, { passive: true });
  }
  place();
  if (!arrived) setTimeout(() => { arrived = true; island.classList.toggle('top', !island.classList.contains('away')); }, 700);

  // ---- Sky: follows the hour and the weather of the house below it ----------------------
  // [hour, top, bottom]
  const SKY = [
    [0, [16, 19, 52], [38, 44, 96]],
    [4.5, [22, 26, 66], [58, 58, 118]],
    [6, [92, 108, 170], [246, 178, 140]],
    [8, [122, 162, 208], [208, 224, 238]],
    [13, [104, 150, 204], [196, 216, 236]],
    [16, [120, 150, 198], [240, 212, 178]],
    [18, [96, 104, 176], [244, 150, 104]],
    [19.5, [44, 46, 110], [150, 92, 130]],
    [21, [18, 22, 60], [42, 48, 104]],
    [24, [16, 19, 52], [38, 44, 96]],
  ];
  const lerp = (a, b, k) => a.map((v, i) => Math.round(v + (b[i] - v) * k));
  function skyAt(hour, weather) {
    let i = 0;
    while (i < SKY.length - 2 && hour >= SKY[i + 1][0]) i += 1;
    const [h0, t0, b0] = SKY[i];
    const [h1, t1, b1] = SKY[i + 1];
    const k = (hour - h0) / (h1 - h0);
    let top = lerp(t0, t1, k);
    let bottom = lerp(b0, b1, k);
    const grey = weather === 'rain' ? 0.55 : weather === 'snow' ? 0.3 : 0;
    if (grey) {
      const lum = (c) => (c[0] + c[1] + c[2]) / 3;
      const flat = (c) => { const l = lum(c) * (weather === 'rain' ? 0.82 : 1.04); return lerp(c, [l * 0.94, l * 0.98, l * 1.06], grey); };
      top = flat(top);
      bottom = flat(bottom);
    }
    const night = hour >= 20.5 || hour < 5 ? 1 : hour >= 19 ? (hour - 19) / 1.5 : hour < 6 ? 6 - hour : 0;
    const lum = (top[0] + top[1] + top[2] + bottom[0] + bottom[1] + bottom[2]) / 6;
    return { top, bottom, lum, stars: weather === 'rain' ? 0 : night * (weather === 'snow' ? 0.4 : 1) };
  }
  const sky = $('sky');
  const stars = $('stars');
  {
    // A fixed scatter of stars, the same on every visit.
    let seed = 7;
    const rnd = () => ((seed = (seed * 16807) % 2147483647) / 2147483647);
    const dots = [];
    for (let n = 0; n < 70; n++) dots.push(`${(rnd() * 100).toFixed(2)}vw ${(rnd() * 70).toFixed(2)}vh 0 ${rnd() < 0.2 ? 1 : 0}px rgba(255,255,255,${(0.35 + rnd() * 0.6).toFixed(2)})`);
    stars.style.boxShadow = dots.join(',');
  }
  const disc = $('disc');
  function paintSky(hour, weather) {
    const s = skyAt(hour, weather);
    sky.style.background = `linear-gradient(rgb(${s.top}), rgb(${s.bottom}))`;
    document.documentElement.style.background = `rgb(${s.bottom})`;
    stars.style.opacity = s.stars.toFixed(2);
    // Words straight on the sky turn dark when it is bright, and so do the black capsules' rims.
    document.body.classList.toggle('day', s.lum > 150);
    // The sun crosses from six to six, the moon the other half; both hide behind rain and snow.
    const sun = hour >= 6 && hour < 18;
    const k = sun ? (hour - 6) / 12 : ((hour + 6) % 24) / 12;
    disc.classList.toggle('moon', !sun);
    // Over the right of the sky, clear of the words on the left.
    disc.style.left = `${56 + k * 38}%`;
    disc.style.top = `${66 - Math.sin(k * Math.PI) * 52}%`;
    disc.style.opacity = weather === 'rain' ? 0 : weather === 'snow' ? 0.35 : 1;
  }

  // ---- The house ---------------------------------------------------------------------
  const roomCanvas = $('room');
  const hourInput = $('hour');
  const hourOut = $('hourOut');
  const Z = 2; // the game's own scale: one fine pixel is one canvas pixel
  const CAST = ['office', 'cat', 'scientist', 'robot'];
  const rooms = {};
  let scene = null;

  function sceneFor(id) {
    if (rooms[id]) return rooms[id];
    const room = Iso.generateRoom(id);
    const size = Iso.size(room);
    const spots = [];
    const seen = new Set();
    for (const s of Iso.stationSpots(room)) {
      if (!seen.has(s.type) && Catalog.STATIONS[s.type]) { seen.add(s.type); spots.push(s); }
    }
    const people = CAST.slice(0, spots.length)
      .map((skin, i) => ({ skin, spot: spots[(i * 3) % spots.length], col: Sprites.colorsFor(i * 3 + 1) }))
      .filter((p, i, all) => all.findIndex((o) => o.spot === p.spot) === i);
    return (rooms[id] = { id, room, size, people });
  }

  // Every house is shown at one scale, worked out from the largest of them, so switching houses
  // never makes one jump a size. It is fitted to what is drawn, not the canvas: each canvas keeps
  // an empty rim round the house, and that rim may be cut off at the edges of the stage.
  let span = null;
  let roomScale = 0; // page pixels per canvas pixel of the house
  function houseSpan() {
    if (span) return span;
    span = { w: 0, h: 0 };
    for (const input of document.querySelectorAll('input[name="house"]')) {
      const b = Iso.bounds(sceneFor(input.value).room);
      span.w = Math.max(span.w, b.left + b.right + 8);
      span.h = Math.max(span.h, b.top + b.bottom + 8);
    }
    return span;
  }

  function fitRoom() {
    if (!scene) return;
    const { size } = scene;
    const w = size.w * Z;
    const h = size.h * Z;
    if (roomCanvas.width !== w || roomCanvas.height !== h) { roomCanvas.width = w; roomCanvas.height = h; }
    // Fit the visible extent across all five scenes, without rounding a 1.99x fit down to 1x.
    const box = roomCanvas.parentElement.getBoundingClientRect();
    const controls = getComputedStyle($('controls').parentElement).display === 'grid' ? 0 : $('controls').offsetHeight;
    const available = window.innerHeight - controls - (innerWidth > 860 ? 112 : 90);
    const maxH = innerWidth <= 860
      ? Math.max(280, Math.min(window.innerHeight * 0.475, 490))
      : Math.max(330, Math.min(available, window.innerHeight * 0.78, 960));
    const all = houseSpan();
    const scale = Math.min(box.width / (all.w * Z), maxH / ((all.h + 16) * Z));
    // Reserve the tallest canvas, so swapping houses never shifts the controls under the cursor.
    roomCanvas.parentElement.style.height = Math.ceil((all.h + 16) * Z * scale) + 'px';
    roomCanvas.style.width = Math.round(w * scale) + 'px';
    roomCanvas.style.height = Math.round(h * scale) + 'px';
    const farScale = Math.min(scale, 0.82);
    if (roomScale !== farScale) { roomScale = farScale; sizeFar(); }
  }

  function drawRoom(now, canvas = roomCanvas, house = scene) {
    if (!house) return;
    const { room, people } = house;
    const hour = +hourInput.value;
    const w = picked('weather');
    const weather = w === 'clear' ? null : w;
    const ctx = canvas.getContext('2d');
    const M = Sprites.MINI;
    const TU = Iso.TU;
    const st = { frame: Math.floor(now / 500) % 2, active: true, now, hour, weather, meeting: true };
    // The furniture is pictures scaled up: without this they are blurred while the people, filled in
    // square by square, stay sharp. (Resizing the canvas turns it back on, so it is set every time.)
    ctx.imageSmoothingEnabled = false;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, canvas.width, canvas.height);
    const extra = people.map((p, i) => {
      const s = p.spot;
      const sz = Iso.floorZ(room, s.f || 0);
      const sit = s.sit || [0, 0, 0];
      return { x0: s.x + 0.15, y0: s.y + 0.15, x1: s.x + 0.85, y1: s.y + 0.85, z0: sz + 0.02, z1: sz + 40, draw: () => {
        const g = Iso.project(room, (s.x + 0.5) * TU + sit[0], (s.y + 0.5) * TU + sit[1], sz + sit[2]);
        const pose = Catalog.STATIONS[s.type].pose;
        const x = Math.round(g.x - (s.facing > 0 ? M.anchor : M.W - M.anchor) * 2) * Z;
        const y = Math.round(g.y - M.feet * 2) * Z;
        ctx.fillStyle = 'rgba(20,10,30,0.28)';
        ctx.beginPath(); ctx.ellipse(g.x * Z, g.y * Z, 9 * Z, 4 * Z, 0, 0, Math.PI * 2); ctx.fill();
        Sprites.drawMiniAt(ctx, 2 * Z, x, y, p.skin, pose, Math.floor((now + i * 170) / 450) % 2, p.col, s.facing, {});
      } };
    });
    Iso.drawRoom(ctx, room, Z, () => st, extra);
  }

  function hourText(hour) {
    const d = new Date(2026, 0, 1, Math.floor(hour), Math.round((hour % 1) * 60));
    return d.toLocaleTimeString(document.documentElement.lang, { hour: 'numeric', minute: '2-digit' });
  }

  function changed() {
    const hour = +hourInput.value;
    const w = picked('weather');
    hourOut.textContent = hourText(hour);
    paintSky(hour, w === 'clear' ? null : w);
    setWeather(w === 'clear' ? null : w);
    sceneLater?.();
    const id = picked('house');
    if (!scene || scene.id !== id) { scene = sceneFor(id); fitRoom(); }
    const now = Date.now();
    drawRoom(now);
    drawFar(now);
  }

  // ---- The other houses, in the sky beside the page --------------------------------------------
  // Keep each location's layout, with the same residents, light and weather as the controls above.
  // Only paint the visible margins. A phone with no gutters never has to render these rooms.
  const far = $('far');
  const FAR = [
    // house, which side, beside what, how far down it (0 top, 1 bottom)
    ['lake', 'right', 'features', 0.05],
    ['beach', 'left', 'features', 0.17],
    ['cyber', 'right', 'features', 0.32],
    ['shop', 'left', 'features', 0.45],
    ['cabin', 'right', 'features', 0.6],
    ['lake', 'left', 'features', 0.73],
    ['beach', 'right', 'features', 0.86],
  ];
  const farCanvases = FAR.map(([id, side]) => {
    const c = document.createElement('canvas');
    c.className = `far-house ${side}`;
    c.dataset.id = id;
    far.append(c);
    return c;
  });
  function sizeFar() {
    for (const c of farCanvases) {
      const { size } = sceneFor(c.dataset.id);
      c.style.width = `${size.w * Z * roomScale}px`;
      c.style.height = `${size.h * Z * roomScale}px`;
    }
    placeFar();
  }
  function placeFar() {
    const top = -document.body.getBoundingClientRect().top;
    const page = document.documentElement.clientWidth;
    FAR.forEach(([, side, beside, at], i) => {
      const c = farCanvases[i];
      const el = $(beside);
      if (!el || !c.width) return;
      const r = el.getBoundingClientRect();
      const w = parseFloat(c.style.width);
      const h = parseFloat(c.style.height);
      // The middle of the house in the middle of the margin; the card covers what does not fit.
      // Left out where the margin is only a sliver (a phone).
      const gutter = side === 'left' ? r.left : page - r.right;
      // Nor anywhere over the studio's forest.
      const box = $('clearing').getBoundingClientRect();
      const y = r.top + r.height * at;
      c.hidden = gutter < 60 || (y + h / 2 > box.top + 20 && y - h / 2 < box.bottom + 20);
      const out = Math.round(gutter / 2 - w / 2);
      c.style.top = `${Math.round(r.top + top + r.height * at - h / 2)}px`;
      c.style.left = side === 'left' ? `${out}px` : '';
      c.style.right = side === 'right' ? `${out}px` : '';
    });
  }
  const visibleHouses = new Set();
  function drawFar(now) {
    for (const c of visibleHouses) {
      if (c.hidden) continue;
      const house = sceneFor(c.dataset.id);
      const { w, h } = house.size;
      if (c.width !== w * Z || c.height !== h * Z) {
        c.width = w * Z;
        c.height = h * Z;
      }
      drawRoom(now, c, house);
    }
  }
  const farObserver = new IntersectionObserver((entries) => {
    for (const { target, isIntersecting } of entries) {
      if (isIntersecting) visibleHouses.add(target);
      else visibleHouses.delete(target);
    }
    drawFar(Date.now());
  }, { rootMargin: '96px 0px' });
  farCanvases.forEach(c => farObserver.observe(c));
  let sceneLater = null; // the studio's clearing, lit for the hour (set further down)

  // ---- Weather over the whole page, in the same pixels as the house's ----------------------
  // Rain, snow, blossom and leaves fall across the sky behind the cards. One weather pixel is two
  // page pixels, as a fine pixel of the house is.
  const fall = $('fall');
  const fctx = fall.getContext('2d');
  const PX = 2;
  // How many fall per 10,000 weather pixels, and how fast (weather pixels a second).
  const FALL = { rain: { n: 4.2, v: 230 }, snow: { n: 3.2, v: 20 }, petals: { n: 1.4, v: 17 }, leaves: { n: 1.3, v: 16 } };
  let weatherNow = null;
  let drops = [];
  let fallW = 0;
  let fallH = 0;
  function sizeFall() {
    fallW = Math.ceil(innerWidth / PX);
    fallH = Math.ceil(innerHeight / PX);
    fall.width = fallW;
    fall.height = fallH;
    fall.style.width = `${fallW * PX}px`;
    fall.style.height = `${fallH * PX}px`;
    seedFall();
    drawFall(performance.now() / 1000, 0);
  }
  function seedFall() {
    const kind = FALL[weatherNow];
    drops = [];
    if (!kind) return;
    const n = Math.round((fallW * fallH) / 10000 * kind.n);
    for (let i = 0; i < n; i++) {
      drops.push({
        x: Math.random() * fallW, y: Math.random() * fallH,
        v: kind.v * (0.75 + Math.random() * 0.5), ph: Math.random() * 6.28,
        big: Math.random() < 0.35, spin: 3 + Math.random() * 3, flip: Math.random() < 0.5, col: i % 3,
      });
    }
  }
  function drawFall(t, dt) {
    fctx.clearRect(0, 0, fallW, fallH);
    if (!drops.length) return;
    const w = weatherNow;
    const day = document.body.classList.contains('day');
    for (const d of drops) {
      d.y += d.v * dt;
      if (w === 'rain') d.x += d.v * 0.12 * dt;
      else if (w === 'snow') d.x += Math.sin(t * 1.3 + d.ph) * 6 * dt;
      else d.x += (8 + Math.sin(t * 1.5 + d.ph) * 14) * dt;
      if (d.y > fallH + 8) { d.y = -8 - Math.random() * 20; d.x = Math.random() * fallW; }
      if (d.x > fallW + 6) d.x -= fallW + 12;
      if (d.x < -6) d.x += fallW + 12;
      const x = Math.round(d.x);
      const y = Math.round(d.y);
      if (w === 'rain') {
        fctx.fillStyle = day ? 'rgba(90,110,160,0.5)' : 'rgba(190,210,255,0.5)';
        fctx.fillRect(x, y, 1, 7);
      } else if (w === 'snow') {
        fctx.fillStyle = d.col ? 'rgba(255,255,255,0.95)' : 'rgba(230,238,255,0.85)';
        fctx.fillRect(x, y, d.big ? 2 : 1, d.big ? 2 : 1);
      } else {
        // The house's own blossom and leaves (iso.js drawPiece): four shapes, three colourings.
        Iso.drawPiece(fctx, w, Math.floor(t * d.spin + d.ph * 4), d.flip, d.col, x - 2, y - 2, 1);
      }
    }
  }
  function setWeather(w) {
    if (w === weatherNow) return;
    weatherNow = w;
    seedFall();
    drawFall(performance.now() / 1000, 0);
  }
  let fallLast = 0;
  function fallLoop(ms) {
    // Thirty frames a second is smooth for pixels this size; nothing at all with no weather.
    if (drops.length && !document.hidden && ms - fallLast >= 33) {
      const dt = Math.min(0.1, (ms - fallLast) / 1000);
      fallLast = ms;
      drawFall(ms / 1000, dt);
    }
    requestAnimationFrame(fallLoop);
  }

  // Small reactions on the original game scenery. Do not cover playback controls.
  const clearing = $('clearing');
  const campMates = $('campMates');
  const watch = $('watch');
  const trailer = document.querySelector('#trailer video');
  if (trailer) watch.addEventListener('click', e => {
    if (!e.metaKey && !e.ctrlKey && !e.shiftKey && !e.altKey) trailer.play().catch(() => {});
  });
  let helloUntil = 0;
  const sayHello = () => {
    if (still) return;
    helloUntil = Date.now() + 1300;
    drawMates(Date.now());
    [...campMates.querySelectorAll('canvas')].forEach((c, i) => {
      c.animate([{ transform: 'none' }, { transform: 'translateY(-16px)', offset: .42 }, { transform: 'none' }],
        { duration: 440, delay: i * 120, easing: 'ease-out' });
    });
  };
  campMates.addEventListener('click', sayHello);
  if (!still) {
    // Keep the canopy in motion without covering the sign, video or text.
    for (let i = 0; i < 12; i++) {
      const leaf = document.createElement('i');
      leaf.className = 'canopy-leaf';
      leaf.style.cssText = 'left:' + (4 + i * 8) + '%;--life:' + (6 + (i * 7 % 5)) +
        's;--delay:-' + (i * 3.2) + 's;--wind:' + (i % 2 ? -18 : 18) + 'px';
      clearing.append(leaf);
    }
    const setDrift = (x, y) => {
      clearing.style.setProperty('--drift-x', Math.round(x * 5) + 'px');
      clearing.style.setProperty('--drift-y', Math.round(y * 3) + 'px');
    };
    clearing.addEventListener('pointermove', e => {
      if (e.pointerType === 'mouse') setDrift(e.clientX / innerWidth * 2 - 1, e.clientY / innerHeight * 2 - 1);
    }, { passive: true });
    clearing.addEventListener('pointerleave', () => setDrift(0, 0));
    clearing.addEventListener('click', e => {
      if (e.target.closest('a, video, .camp-feature, .camp-dialogue, .camp-say > p:not(.camp-go)')) return;
      const rect = clearing.getBoundingClientRect();
      const buddy = campMates.getBoundingClientRect();
      const x = (e.detail ? e.clientX : buddy.left + buddy.width / 2) - rect.left;
      const y = (e.detail ? e.clientY : buddy.top + buddy.height / 2) - rect.top;
      const colors = e.target.closest('button, .board') ? ['#ffce52','#fff1a0','#fff'] : ['#87cc63','#c8d963','#ffe788'];
      for (let i = 0; i < 9; i++) {
        const el = document.createElement('i');
        el.className = 'fleck';
        el.style.setProperty('--gold', colors[i % colors.length]);
        el.style.left = x + 'px'; el.style.top = y + 'px';
        clearing.append(el);
        const dx = Math.max(4 - x, Math.min(rect.width - x - 8, (i - 4) * 11));
        const anim = el.animate([{ transform: 'translate(0,0)' },
          { transform: 'translate(' + dx * .6 + 'px, -' + (17 + i % 4 * 8) + 'px)', opacity: 1, offset: .37 },
          { transform: 'translate(' + dx + 'px, 26px)', opacity: 0 }],
          { duration: 540 + i % 3 * 90, easing: 'steps(15)' });
        anim.onfinish = () => el.remove();
      }
    });
    for (let i = 0; i < 6; i++) {
      const spark = document.createElement('i');
      spark.className = 'ember';
      spark.style.cssText = 'left:calc(50% + ' + (i * 3 - 9) + 'px);bottom:24%;--wind:' + (i % 2 ? i * 4 : -i * 5) +
        'px;--life:' + (1.7 + i * .17) + 's;--delay:-' + (i * .75) + 's';
      campMates.append(spark);
    }
  }

  // ---- Buddies: two beside the island, one on the stage ---------------------------------
  const ACTS = { code: 'type', art: 'paint', music: 'dance', read: 'read', break: 'rest', away: 'sleep' };
  const mates = [
    { canvas: $('mateLeft'), skin: 'office', facing: 1, col: null, pose: () => ACTS[picked('act')] || 'type' },
    { canvas: $('mateRight'), skin: 'cat', facing: -1, col: null, pose: () => 'rest' },
    { canvas: $('sampleMate'), skin: 'office', facing: -1, col: null, pose: () => watch.matches(':hover, :focus-visible') ? 'dance' : 'type' },
    { canvas: $('actor'), skin: 'office', facing: 1, col: null, pose: () => ACTS[picked('act')] || 'type' },
    // Guests from our game, at the studio's card, standing as the game draws them.
    { canvas: $('mia'), skin: 'mia', facing: 1, col: null, pose: t => t < helloUntil ? 'done' : 'idle' },
    { canvas: $('bunbun'), skin: 'bunbun', facing: -1, col: null, pose: t => t < helloUntil ? 'dance' : 'idle' },
  ];
  // The speakers use the same pixel art as the two guests at the campfire.
  for (const portrait of document.querySelectorAll('[data-portrait]')) {
    const skin = portrait.dataset.portrait;
    // Frame the head and shoulders on a 32 x 28 grid, displayed at exactly 2x.
    portrait.width = 32;
    portrait.height = 28;
    const ctx = portrait.getContext('2d');
    Sprites.drawCharacterAt(ctx, Sprites.RES, -16, skin === 'mia' ? -16 : -14, skin, 'idle', 0,
      Sprites.colorsFor(skin), skin === 'mia' ? 1 : -1, {});
  }
  let cheering = false;
  function drawMates(now) {
    const step = Math.floor(now / 420);
    for (const m of mates) {
      if (!m.col) {
        m.col = Sprites.colorsFor(m.skin);
        m.canvas.width = Sprites.W * Sprites.RES;
        m.canvas.height = Sprites.H * Sprites.RES;
      }
      const ctx = m.canvas.getContext('2d');
      ctx.clearRect(0, 0, m.canvas.width, m.canvas.height);
      const island = m.canvas === mates[0].canvas || m.canvas === mates[1].canvas;
      const pose = island && cheering ? 'done' : m.pose(now);
      Sprites.drawCharacterAt(ctx, Sprites.RES, 0, 0, m.skin, pose, step, m.col, m.facing, {});
    }
  }
  const say = $('actSay');
  $('acts').addEventListener('change', () => {
    say.textContent = T.say?.[picked('act')] || '';
    drawMates(Date.now());
  });
  for (const a of document.querySelectorAll('[data-dl]')) {
    const on = () => { cheering = true; drawMates(Date.now()); };
    const off = () => { cheering = false; drawMates(Date.now()); };
    a.addEventListener('pointerenter', on);
    a.addEventListener('pointerleave', off);
    a.addEventListener('focus', on);
    a.addEventListener('blur', off);
  }

  // ---- The loop: ten frames a second, only while the tab is showing ---------------------
  let paintClearing = null;
  let clearingShowing = false;
  if (!still) new IntersectionObserver(([e]) => { clearingShowing = e.isIntersecting; }).observe(clearing);
  let heroShowing = true;
  new IntersectionObserver(([e]) => { heroShowing = e.isIntersecting; }).observe(roomCanvas);
  let last = 0;
  function loop(t) {
    if (t - last >= 100 && !document.hidden) {
      last = t;
      const now = Date.now();
      if (heroShowing) drawRoom(now);
      drawFar(now);
      if (clearingShowing) paintClearing?.(t);
      drawMates(now);
    }
    requestAnimationFrame(loop);
  }

  $('controls').addEventListener('input', changed);
  new ResizeObserver(fitRoom).observe($('controls'));
  let resizeTimer = 0;
  addEventListener('resize', () => {
    clearTimeout(resizeTimer);
    resizeTimer = setTimeout(() => { fitRoom(); sizeFall(); placeFar(); }, 120);
  });
  sizeFall();
  onLoad(placeFar);
  document.fonts?.ready.then(placeFar);
  new ResizeObserver(placeFar).observe(document.body);

  // The visitor's own hour, so the house starts in their time of day.
  hourInput.value = String(new Date().getHours());
  changed();
  drawMates(Date.now());
  if (!still) { requestAnimationFrame(loop); requestAnimationFrame(fallLoop); }

  // ---- The studio's logo: the animated lockup from the studio's kit, played when it comes into view --
  // media/sunscar.png is its 67 frames in rows of 8, 487 by 226 each, at the size it is drawn.
  const sunCanvas = $('sunscar');
  if (sunCanvas) {
    const FW = 487, FH = 226, COLS = 8;
    const MS = Array.from({ length: 67 }, (_, i) => (i === 23 || i === 58 ? 140 : 70));
    const sheet = new Image();
    const sctx = sunCanvas.getContext('2d');
    sunCanvas.width = FW; sunCanvas.height = FH;
    const frame = (i) => {
      sctx.clearRect(0, 0, FW, FH);
      sctx.drawImage(sheet, (i % COLS) * FW, Math.floor(i / COLS) * FH, FW, FH, 0, 0, FW, FH);
    };
    let playing = false;
    const play = () => {
      if (playing || !sheet.complete) return;
      playing = true;
      let i = 0;
      const next = () => { frame(i); if (i < MS.length - 1) setTimeout(next, MS[i++]); else playing = false; };
      next();
    };
    sheet.onload = () => {
      if (still) { frame(MS.length - 1); return; }
      frame(0);
      const io = new IntersectionObserver(([e]) => { if (e.isIntersecting) { io.disconnect(); setTimeout(play, 200); } }, { threshold: 0.6 });
      io.observe(sunCanvas);
      sunCanvas.parentElement.addEventListener('pointerenter', play);
    };
    sheet.src = sunCanvas.dataset.src;
  }

  // ---- The studio's clearing: a forest from sunscargames.com round its board ------------------------
  // Laid out the way that site lays out its own page: one stretch of grass seen from above, the board on
  // bare earth in the middle, trees thickening the further they stand from it, and in the corner of the
  // clearing a camp (a tent, a fire, Mia and Bunbun, a sign). Everything stands on the same ground and is
  // drawn back to front; what stands below the board is drawn in front of it. The pieces are that site's
  // (media/meadow/, art from Monster Meal Time). Lit for the hour the page shows, the fire too.
  if (clearing) {
    const back = $('sceneBack');
    const front = $('sceneFront');
    const board = $('studio');
    const matesBox = campMates;
    const note = $('campNote');
    const NAMES = ['tree', 'pine', 'bush', 'bushDim', 'blob1', 'blob2', 'blob3', 'blob4', 'tuft1', 'tuft2', 'tuft3', 'tuft4', 'tuft5',
      'flowerK', 'flowerP', 'flowerY', 'shroom', 'stone1', 'stone2', 'stone3', 'stone4', 'stone5', 'tent'];
    const art = {};
    let left = NAMES.length;
    const put = (g, p) => g.drawImage(p.a, Math.round(p.x) - (p.a.width >> 1), Math.round(p.y) - p.a.height); // by the middle of its foot
    const GRASS = [[80, 122, 56], [108, 152, 70], [94, 138, 62]];
    const EARTH = [[150, 106, 64], [184, 138, 86], [168, 122, 75]];
    const BAYER = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5];
    const hash = (x, y) => { let h = Math.imul(x, 374761393) + Math.imul(y, 668265263); h = Math.imul(h ^ (h >>> 13), 1274126177); return ((h ^ (h >>> 16)) >>> 0) / 4294967296; };
    const vn = (x, y, s) => { // smooth noise, 0 to 1, features about s wide
      const X = Math.floor(x / s); const Y = Math.floor(y / s); let fx = x / s - X; let fy = y / s - Y;
      fx = fx * fx * (3 - 2 * fx); fy = fy * fy * (3 - 2 * fy);
      const a = hash(X, Y); const b = hash(X + 1, Y); const c = hash(X, Y + 1); const d = hash(X + 1, Y + 1);
      return a + (b - a) * fx + (c - a) * fy + (a - b - c + d) * fx * fy;
    };
    // The light: white by day, warm at dusk, blue at night; the fire lights the ground round it after dark.
    const lightAt = (hour) => {
      const night = hour >= 20.5 || hour < 5 ? 1 : hour >= 19 ? (hour - 19) / 1.5 : hour < 6 ? 6 - hour : 0;
      const dusk = Math.max(0, 1 - Math.abs(hour - 18.2) / 1.6) * (1 - night);
      const c = [1, 1, 1].map((v, i) => v + ([1, 0.8, 0.66][i] - v) * dusk * 0.7).map((v, i) => v + ([0.52, 0.58, 0.86][i] - v) * night);
      return { c, night: Math.max(night, dusk * 0.4) };
    };
    // Keep the roots on the ground. Each bend is a small, reusable pixel-art pose.
    function bend(a, dx) {
      if (!dx) return a;
      const out = document.createElement('canvas');
      const pad = Math.abs(dx);
      out.width = a.width + 2 * pad;
      out.height = a.height;
      const g = out.getContext('2d');
      for (let y = 0; y < a.height; y++) {
        const x = pad + Math.round(dx * (1 - y / a.height) ** 1.4);
        g.drawImage(a, 0, y, a.width, 1, x, y, a.width, 1);
      }
      return out;
    }

    let rustle = null;
    if (!still) {
      const stir = (e, press) => {
        if (e.target.closest('a, button, video, #studio')) return;
        const rect = back.getBoundingClientRect();
        if (!rect.width || !rect.height) return;
        rustle = {
          x: (e.clientX - rect.left) * back.width / rect.width,
          y: (e.clientY - rect.top) * back.height / rect.height,
          start: performance.now(), press
        };
      };
      clearing.addEventListener('pointermove', e => {
        if (e.pointerType === 'mouse' && (!rustle?.press || performance.now() - rustle.start > 600)) stir(e, false);
      }, { passive: true });
      clearing.addEventListener('click', e => stir(e, true));
    }
    function breeze(ms, x, y, phase) {
      // A slow lean with shorter gusts travelling across neighbouring clumps.
      const wave = ms * .0019 - x * .047 - y * .021;
      let wind = .75 * Math.sin(wave + phase) + .32 * Math.sin(wave * 1.72 + phase * 2);
      if (rustle) {
        const age = (ms - rustle.start) / (rustle.press ? 750 : 420);
        const reach = Math.max(0, 1 - Math.hypot(x - rustle.x, y - rustle.y) / 55);
        wind += (x < rustle.x ? -1 : 1) * reach * (1 - age) *
          (rustle.press ? 3.5 * Math.sin(age * Math.PI * 3) : 1.8);
      }
      return wind;
    }
    function draw() {
      if (left) return;
      const dpr = window.devicePixelRatio || 1;
      const u = Math.max(1, Math.round(2 * dpr)) / dpr; // one pixel of the art: a whole number of device pixels, about two page pixels
      const page = document.documentElement.clientWidth;
      const cr = clearing.getBoundingClientRect();
      const br = board.getBoundingClientRect();
      if (!cr.height) return;
      const W = Math.ceil(page / u); const H = Math.ceil(cr.height / u);
      for (const c of [back, front]) { c.width = W; c.height = H; c.style.width = `${W * u}px`; c.style.height = `${H * u}px`; c.style.left = `${-cr.left}px`; }
      // The board, in pixels of the art.
      const x0 = br.left / u; const x1 = br.right / u; const y0 = (br.top - cr.top) / u; const y1 = (br.bottom - cr.top) / u;
      const wide = page >= 900;
      const M = 9; // bare earth round the board
      const top = 74; // above this, sky behind the treetops (the tallest tree is 70)
      // The camp, above the board's top left corner (in the middle on a narrow page).
      const gy = Math.round(y0 - 9); // its ground line
      const fireX = Math.round(wide ? x0 + 142 : (x0 + x1) / 2);
      const camp = { x: wide ? x0 + 128 : fireX, y: gy - 3, rx: wide ? 150 : 70, ry: 17 };
      const hour = +hourInput.value;
      const L = lightAt(hour);

      // How far a point is from bare earth (negative on it).
      const fromEarth = (x, y) => {
        const dx = Math.max(x0 - M - x, 0, x - x1 - M); const dy = Math.max(y0 - M - y, 0, y - y1 - M);
        const inBox = x > x0 - M && x < x1 + M && y > y0 - M && y < y1 + M;
        const r = inBox ? -Math.min(x - x0 + M, x1 + M - x, y - y0 + M, y1 + M - y) : Math.hypot(dx, dy);
        const e = Math.hypot((x - camp.x) / camp.rx, (y - camp.y) / camp.ry);
        return Math.min(r, (e - 1) * camp.ry * 1.4);
      };
      const groundTop = (x) => top + Math.round(vn(x, 3, 11) * 7);
      const groundEnd = (x) => H - 2 - Math.round(vn(x, 77, 9) * 6);

      // The ground: grass, worn to earth round the board and the camp, the edge between them dithered.
      const fireY = gy - 4;
      // Cache the terrain and the lighting once per hour/size change.
      const ground = document.createElement('canvas');
      ground.width = W; ground.height = H;
      const groundCtx = ground.getContext('2d');
      const img = groundCtx.createImageData(W, H); const d = img.data;
      const light = (px, i, x, y) => {
        const r = Math.hypot(x - fireX, (y - fireY) * 1.7);
        const glow = L.night * Math.max(0, 1 - r / 90) ** 2 * 1.3;
        px[i] *= L.c[0] + glow;
        px[i + 1] *= L.c[1] + glow * .66;
        px[i + 2] *= L.c[2] + glow * .3;
      };
      for (let y = 0; y < H; y++) {
        for (let x = 0; x < W; x++) {
          if (y < groundTop(x) || y > groundEnd(x)) continue;
          const q = fromEarth(x, y) + (vn(x, y, 6) - 0.5) * 5;
          const earth = q < 0 || (q < 3 && BAYER[(y & 3) * 4 + (x & 3)] / 16 < 1 - q / 3);
          const n = vn(x + 99, y + 57, 5);
          const col = (earth ? EARTH : GRASS)[n > 0.64 ? 0 : n < 0.3 ? 1 : 2];
          const o = (y * W + x) * 4;
          d[o] = col[0]; d[o + 1] = col[1]; d[o + 2] = col[2]; d[o + 3] = 255;
          if (L.night) light(d, o, x, y);
        }
      }
      groundCtx.putImageData(img, 0, 0);
      const blades = [];
      let sd = 11;
      const R = () => ((sd = (sd * 16807) % 2147483647) / 2147483647);
      for (let k = 0; k < W * H / 60; k++) {
        const x = Math.floor(R() * W); const y = Math.floor(R() * H);
        if (y < groundTop(x) + 1 || y > groundEnd(x) - 2 || fromEarth(x, y) < 4) continue;
        blades.push({ x, y, phase: hash(x, y) * .9 });
      }

      // What grows on it.
      const BIG = ['tree', 'pine', 'bush', 'bushDim', 'pine', 'tree', 'blob1', 'blob3', 'pine'];
      const LOW = ['bush', 'bushDim', 'blob1', 'blob2', 'blob3', 'blob4'];
      const SMALL = ['tuft1', 'tuft2', 'tuft3', 'tuft4', 'tuft5', 'tuft1', 'tuft3', 'flowerK', 'flowerP', 'flowerY', 'stone3', 'stone4', 'blob2', 'blob4', 'shroom'];
      const pick = (list) => art[list[Math.floor(R() * list.length)]];
      const behind = []; const ahead = [];
      const clearOfBoard = (a, x, y) => x + a.width / 2 < x0 - 3 || x - a.width / 2 > x1 + 3 || y - a.height > y1 + 2 || y < y0 - 3;
      const place = (a, x, y) => {
        if (y > y1 + M) { if (y - a.height < y1 - 6 && x + a.width / 2 > x0 && x - a.width / 2 < x1) return false; ahead.push({ a, x, y }); return true; }
        if (!clearOfBoard(a, x, y)) return false;
        behind.push({ a, x, y }); return true;
      };
      // Keep the skyline broken, with open grass around the sign and tent.
      for (let x = -5; x < W + 15; x += 31 + R() * 34) {
        const y = top + 9 + R() * 22;
        if (fromEarth(x, y) > 8) place(pick(BIG), x, y);
      }
      // Match the studio site's meadow density (one large prop per 2600–3600
      // pixels, one small accent per 700). Jittered cells keep trees apart.
      for (let y = top + 43; y < H - 20; y += 54) {
        for (let x = -6; x < W + 12; x += 60) {
          const px = x + R() * 40, py = y + R() * 32;
          if (py < H - 14 && fromEarth(px, py) > 22) place(pick(py > y1 + M ? LOW : BIG), px, py);
        }
      }
      for (let i = 0; i < W * (H - top) / 700; i++) {
        const x = R() * W, y = top + 8 + R() * (H - top - 18);
        if (fromEarth(x, y) > 4) place(pick(SMALL), x, y);
      }
      for (let x = 0; x < W; x += 25 + R() * 46) {
        place(pick(LOW), x, H - 2 - R() * 7);
      }
      // The camp: the tent, a ring of stones round two logs, a few things lying about.
      if (wide) {
        behind.push({ a: art.tent, x: x0 + 52, y: gy });
        behind.push({ a: art.tuft4, x: x0 + 4, y: gy + 1 }, { a: art.stone4, x: x0 + 102, y: gy + 2 }, { a: art.flowerY, x: x0 + 12, y: gy - 6 });
      }
      for (let k = 0; k < 8; k++) {
        const t = (k / 8) * Math.PI * 2 + 0.2; const st = k % 2 ? art.stone5 : art.stone2;
        behind.push({ a: st, x: fireX + Math.cos(t) * 13, y: gy - 3 + Math.sin(t) * 5 + st.height / 2 });
      }
      const shaded = new Map();
      const poses = new Map();
      const fixed = new Set([art.tent, art.shroom, art.stone1, art.stone2, art.stone3, art.stone4, art.stone5]);
      function prepare(p) {
        const { a, x, y } = p;
        p.sway = fixed.has(a) ? 0 : a.height > 38 ? 2.5 : 1.4;
        p.phase = hash(Math.round(x), Math.round(y)) * 1.35;
        if (!L.night) return;
        const near = Math.abs(x - fireX) < 90 + a.width / 2 && Math.abs(y - fireY) < 54 + a.height;
        if (!near && shaded.has(a)) { p.a = shaded.get(a); return; }
        const lit = document.createElement('canvas');
        lit.width = a.width; lit.height = a.height;
        const g = lit.getContext('2d');
        g.drawImage(a, 0, 0);
        const im = g.getImageData(0, 0, a.width, a.height);
        for (let i = 0; i < im.data.length; i += 4) {
          if (im.data[i + 3]) light(im.data, i, x - (a.width >> 1) + (i / 4) % a.width, y - a.height + Math.floor(i / 4 / a.width));
        }
        g.putImageData(im, 0, 0);
        if (!near) shaded.set(a, lit);
        p.a = lit;
      }
      for (const layer of [behind, ahead]) {
        layer.sort((p, q) => p.y - q.y);
        layer.forEach(prepare);
      }
      const paint = (g, layer, ms) => {
        for (const p of layer) {
          const { a, x, y } = p;
          const dx = still || !p.sway ? 0 : Math.round(Math.max(-4, Math.min(4,
            p.sway * breeze(ms, x, y - a.height / 2, p.phase))));
          if (!dx) { put(g, p); continue; }
          if (!poses.has(a)) poses.set(a, new Map());
          const bank = poses.get(a);
          if (!bank.has(dx)) bank.set(dx, bend(a, dx));
          put(g, { a: bank.get(dx), x, y });
        }
      };
      const flies = [];
      if (L.night && !still) {
        for (let i = 0; i < W * H / 3200; i++) {
          const x = R() * W; const y = top + R() * (H - top - 6);
          if (fromEarth(x, y) > 5) flies.push({ x, y, phase: R() * 9 });
        }
      }
      const bg = back.getContext('2d'); const fg = front.getContext('2d');
      const bladeColor = 'rgb(' + [140, 192, 92].map((c, i) => Math.round(c * L.c[i])).join(',') + ')';
      paintClearing = ms => {
        if (rustle && ms - rustle.start > (rustle.press ? 750 : 420)) rustle = null;
        bg.clearRect(0, 0, W, H);
        bg.drawImage(ground, 0, 0);
        bg.fillStyle = bladeColor;
        for (const { x, y, phase } of blades) {
          const dx = still ? 0 : Math.round(breeze(ms, x, y, phase));
          bg.fillRect(x, y, 1, 2); bg.fillRect(x + 2, y, 1, 2);
          bg.fillRect(x + 1, y - 1, 1, 2);
          bg.fillRect(x + 1 + dx, y - 2, 1, 1);
          bg.fillRect(x + 2 + dx, y - 1, 1, 1);
        }
        paint(bg, behind, ms);
        bg.fillStyle = '#5a3a22'; bg.fillRect(fireX - 7, gy - 5, 14, 3);
        bg.fillStyle = '#7a5230'; bg.fillRect(fireX - 4, gy - 7, 8, 3);
        flame(bg, fireX, gy - 7, still ? 0 : ms);
        fg.clearRect(0, 0, W, H);
        paint(fg, ahead, ms);
        for (const f of flies) {
          const alpha = .5 + .5 * Math.sin(ms * .0017 + f.phase);
          if (alpha < .3) continue;
          const x = Math.round(f.x + 16 * Math.sin(ms * .00035 + f.phase));
          const y = Math.round(f.y + 6 * Math.sin(ms * .0008 + f.phase));
          fg.globalAlpha = alpha * L.night;
          fg.fillStyle = '#ffec96'; fg.fillRect(x, y, 2, 2);
          fg.fillStyle = '#ffdd6233'; fg.fillRect(x - 2, y - 2, 6, 6);
        }
        fg.globalAlpha = 1;
      };
      paintClearing(performance.now());

      // Mia and Bunbun either side of the fire, facing it, at the size of everything else here.
      const cw = 64; const ch = 56; const feet = 53;
      matesBox.style.left = `${(fireX - 26 - cw / 2) * u + cr.left - cr.left}px`;
      matesBox.style.top = `${(gy + 1 - feet) * u}px`;
      [...matesBox.querySelectorAll('canvas')].forEach((m, k) => { m.style.width = `${cw * u}px`; m.style.height = `${ch * u}px`; m.style.marginLeft = k ? `${(52 - cw) * u}px` : '0'; });
      matesBox.style.filter = L.night > 0.2 ? `brightness(${(1 - 0.32 * L.night).toFixed(2)}) sepia(${(0.25 * L.night).toFixed(2)})` : '';
      // The sign beside them, its post down to the camp's ground.
      if (wide) {
        note.style.left = `${(fireX + 60 - x0) * u}px`;
        const post = 16 * u;
        note.style.setProperty('--post', `${post + (y0 - gy) * u - 3}px`);
        note.style.bottom = `calc(100% + ${(y0 - gy) * u + post}px)`;
      } else { note.style.left = ''; note.style.bottom = ''; }
    }
    // The fire: three tongues of flame over the logs.
    function flame(g, x, y, ms) {
      const F = [[0, -9, 1, 1, 2], [-1, -8, 3, 1, 1], [-2, -7, 5, 2, 1], [-3, -5, 7, 4, 1], [-1, -6, 3, 4, 2], [0, -4, 1, 2, 3], [-1, -3, 3, 2, 3]];
      const C = ['#c0650a', '#f39a12', '#ffd27a', '#fff1c4'];
      const tip = Math.round(Math.sin(ms * .013));
      const lift = Math.round(Math.sin(ms * .017));
      for (const [dx, dy, w, h, k] of F) {
        g.fillStyle = C[k - 1];
        g.fillRect(x + dx + (dy < -6 ? tip : 0), y + dy + 3 - (dy < -6 ? lift : 0), w, h + (dy === -8 ? lift : 0));
      }
    }
    let timer = 0;
    sceneLater = () => { clearTimeout(timer); timer = setTimeout(draw, 160); };
    for (const n of NAMES) {
      const im = new Image();
      im.onload = () => { left -= 1; draw(); };
      im.src = `${back.dataset.src}${n}.webp`;
      art[n] = im;
    }
    new ResizeObserver(() => sceneLater()).observe(clearing);
  }

  // ---- Recordings: play while on screen ---------------------------------------------------
  const videos = [...document.querySelectorAll('video:not([data-own])')]; // the trailer plays when asked, with its sound
  if (still) {
    for (const v of videos) v.controls = true;
  } else {
    const io = new IntersectionObserver((entries) => {
      for (const e of entries) {
        if (e.isIntersecting) e.target.play().catch(() => { e.target.controls = true; });
        else e.target.pause();
      }
    }, { threshold: 0.35 });
    for (const v of videos) io.observe(v);
  }

  // ---- Motion between states -------------------------------------------------------------
  const fine = matchMedia('(hover: hover) and (pointer: fine)').matches;

  // Light on the glass: a soft glow where the pointer is.
  if (fine) {
    for (const glass of document.querySelectorAll('.sheet, .widget')) {
      let raf = 0;
      glass.addEventListener('pointermove', (e) => {
        if (raf) return;
        raf = requestAnimationFrame(() => {
          raf = 0;
          const r = glass.getBoundingClientRect();
          glass.style.setProperty('--mx', `${e.clientX - r.left}px`);
          glass.style.setProperty('--my', `${e.clientY - r.top}px`);
        });
      });
    }
  }

  // Each part of a row comes in as it reaches the screen, one after another.
  if (!still) {
    const parts = [...document.querySelectorAll('.row > h2, .row > .body > *, .intro > *')];
    const seen = new IntersectionObserver((entries) => {
      for (const e of entries) {
        if (!e.isIntersecting) continue;
        e.target.classList.add('in');
        seen.unobserve(e.target);
      }
    }, { rootMargin: '0px 0px -8% 0px' });
    for (const el of parts) {
      const sibs = [...el.parentElement.children];
      el.style.setProperty('--n', Math.min(sibs.indexOf(el), 6));
      el.classList.add('rise');
      seen.observe(el);
    }
  }

  // Option rows: one light capsule that slides to the picked option.
  const thumbs = [];
  for (const set of document.querySelectorAll('fieldset.set')) {
    const thumb = document.createElement('span');
    thumb.className = 'thumb';
    thumb.setAttribute('aria-hidden', 'true');
    set.prepend(thumb);
    set.classList.add('sliding');
    const place = () => {
      const tab = set.querySelector('input:checked + .tab');
      if (!tab) return;
      // Where the capsule sits untranslated (a fieldset's legend can move it), then the distance to the
      // tab. Read with its slide switched off: while it slides, its rectangle is the sliding one.
      const was = thumb.style.transform;
      thumb.style.transition = 'none';
      thumb.style.transform = 'none';
      const b = thumb.getBoundingClientRect();
      thumb.style.transform = was;
      void thumb.offsetWidth;
      thumb.style.transition = '';
      const r = tab.getBoundingClientRect();
      thumb.style.transform = `translate(${r.left - b.left}px, ${r.top - b.top}px)`;
      thumb.style.width = `${tab.offsetWidth}px`;
      thumb.style.height = `${tab.offsetHeight}px`;
    };
    set.addEventListener('change', place);
    thumbs.push(place);
    place();
    requestAnimationFrame(() => set.classList.add('ready'));
  }
  // The options can move after the first placing (fonts arriving, the page settling): place again
  // whenever a row of options changes its size or the page does.
  const placeAll = () => thumbs.forEach((f) => f());
  addEventListener('resize', placeAll);
  onLoad(placeAll);
  document.fonts?.ready.then(placeAll);
  if (window.ResizeObserver) {
    const ro = new ResizeObserver(placeAll);
    for (const set of document.querySelectorAll('fieldset.set')) { ro.observe(set); for (const l of set.querySelectorAll('legend, label')) ro.observe(l); }
  }
  setTimeout(placeAll, 400);

  // A new house settles in; a new activity's words slide in.
  if (!still) {
    $('houses').addEventListener('change', () => {
      roomCanvas.animate([{ opacity: 0, transform: 'translateY(10px) scale(0.97)' }, { opacity: 1, transform: 'none' }],
        { duration: 420, easing: 'cubic-bezier(0.32, 1.32, 0.5, 1)' });
    });
    $('acts').addEventListener('change', () => {
      say.animate([{ opacity: 0, transform: 'translateY(6px)' }, { opacity: 1, transform: 'none' }], { duration: 260, easing: 'ease-out' });
      $('actor').animate([{ transform: 'translateY(0)' }, { transform: 'translateY(-8px)' }, { transform: 'translateY(0)' }],
        { duration: 300, easing: 'ease-out' });
    });
  }

  // ---- Downloads: point the buttons straight at the newest files ------------------------
  const isMac = /Mac|iPhone|iPad/.test(navigator.userAgentData?.platform || navigator.platform || '');
  if (isMac) {
    for (const row of document.querySelectorAll('.dl-row')) {
      row.prepend(row.querySelector('[data-dl="mac"]'), ' ');
    }
  }
  // The Mac first-launch steps: open on a Mac, open when a link points at them, and shown right after a Mac download
  const macGuide = $('mac');
  if (macGuide) {
    const showMacGuide = (scroll) => {
      macGuide.open = true;
      if (scroll) macGuide.scrollIntoView({ behavior: still ? 'auto' : 'smooth', block: 'start' });
    };
    if (isMac || location.hash === '#mac') showMacGuide(location.hash === '#mac');
    addEventListener('hashchange', () => { if (location.hash === '#mac') showMacGuide(true); });
    for (const a of document.querySelectorAll('a[href="#mac"]')) a.addEventListener('click', () => showMacGuide(false));
    for (const a of document.querySelectorAll('[data-dl="mac"]')) a.addEventListener('click', () => setTimeout(() => showMacGuide(true), 400));
    // The acted-out steps (mac-install.html) say how tall they are
    const anim = macGuide.querySelector('.mac-anim');
    addEventListener('message', (e) => {
      if (anim && e.source === anim.contentWindow && e.data && e.data.deskmatesMacGuide) anim.style.height = Math.ceil(e.data.deskmatesMacGuide) + 'px';
    });
  }
  fetch(`https://api.github.com/repos/${T.repo}/releases?per_page=10`)
    .then((r) => (r.ok ? r.json() : Promise.reject(r.status)))
    .then((list) => {
      // The newest release that has one; within it the first pattern that matches (Mac: the DMG, else the zip)
      const find = (...res) => {
        for (const rel of list) {
          if (rel.draft || rel.prerelease) continue;
          for (const re of res) {
            const a = rel.assets.find((x) => re.test(x.name));
            if (a) return { url: a.browser_download_url, version: rel.tag_name.replace(/^(mac-)?v/, '') };
          }
        }
        return null;
      };
      const downloads = { win: find(/Setup.*\.exe$/i), mac: find(/mac.*\.dmg$/i, /mac.*\.zip$/i) };
      for (const a of document.querySelectorAll('[data-dl]')) {
        const download = downloads[a.dataset.dl];
        if (download) a.href = download.url;
      }
      const { mac, win } = downloads;
      const v = $('version');
      if (mac && win && v) {
        const versions = mac.version === win.version ? mac.version : `Mac ${mac.version} · Windows ${win.version}`;
        v.textContent = `${v.dataset.prefix} ${versions}`;
      }
    })
    .catch(() => { /* the buttons already lead to the releases page */ });
})();
