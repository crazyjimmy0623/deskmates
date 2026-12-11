// The page's moving parts. The house and the buddies are drawn by the game's own code
// (src/shared/catalog.js, sprites.js, iso.js, copied to game/ by build.mjs), so the site always
// shows what the app shows.
(() => {
  const T = window.DM || {};
  const $ = (id) => document.getElementById(id);
  const still = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const picked = (name) => document.querySelector(`input[name="${name}"]:checked`)?.value;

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
  document.addEventListener('keydown', (e) => { if (e.key === 'Escape') setOpen(false); });

  // ---- Sky: follows the hour and the weather of the house below it ----------------------
  // [hour, top, bottom]
  const SKY = [
    [0, [16, 19, 52], [38, 44, 96]],
    [4.5, [22, 26, 66], [58, 58, 118]],
    [6, [92, 108, 170], [246, 178, 140]],
    [8, [120, 184, 232], [206, 232, 246]],
    [13, [104, 176, 236], [200, 232, 248]],
    [16, [124, 172, 222], [246, 214, 170]],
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
    return { top, bottom, stars: weather === 'rain' ? 0 : night * (weather === 'snow' ? 0.4 : 1) };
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
  function paintSky(hour, weather) {
    const s = skyAt(hour, weather);
    sky.style.background = `linear-gradient(rgb(${s.top}), rgb(${s.bottom}))`;
    stars.style.opacity = s.stars.toFixed(2);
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

  function fitRoom() {
    if (!scene) return;
    const { size } = scene;
    const w = size.w * Z;
    const h = size.h * Z;
    if (roomCanvas.width !== w || roomCanvas.height !== h) { roomCanvas.width = w; roomCanvas.height = h; }
    // Whole device pixels per canvas pixel, as many as fit.
    const dpr = window.devicePixelRatio || 1;
    const box = roomCanvas.parentElement.getBoundingClientRect();
    const maxH = Math.max(280, Math.min(window.innerHeight * 0.62, 640));
    const fit = Math.min((box.width * dpr) / w, (maxH * dpr) / h);
    // Too big for a phone even at one device pixel each: shrink to fit, a little soft.
    const m = fit >= 1 ? Math.floor(fit) : fit;
    roomCanvas.style.width = `${(w * m) / dpr}px`;
    roomCanvas.style.height = `${(h * m) / dpr}px`;
  }

  function drawRoom(now) {
    if (!scene) return;
    const { room, people } = scene;
    const hour = +hourInput.value;
    const w = picked('weather');
    const weather = w === 'clear' ? null : w;
    const ctx = roomCanvas.getContext('2d');
    const M = Sprites.MINI;
    const TU = Iso.TU;
    const st = { frame: Math.floor(now / 500) % 2, active: true, now, hour, weather, meeting: true };
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, roomCanvas.width, roomCanvas.height);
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
    const id = picked('house');
    if (!scene || scene.id !== id) { scene = sceneFor(id); fitRoom(); }
    drawRoom(Date.now());
  }

  // ---- Buddies: two beside the island, one on the stage ---------------------------------
  const ACTS = { code: 'type', art: 'paint', music: 'dance', read: 'read', break: 'rest', away: 'sleep' };
  const mates = [
    { canvas: $('mateLeft'), skin: 'office', facing: 1, col: null, pose: () => ACTS[picked('act')] || 'type' },
    { canvas: $('mateRight'), skin: 'cat', facing: -1, col: null, pose: () => 'rest' },
    { canvas: $('actor'), skin: 'office', facing: 1, col: null, pose: () => ACTS[picked('act')] || 'type' },
  ];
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
      const island = m.canvas !== mates[2].canvas;
      const pose = island && cheering ? 'done' : m.pose();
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
  let heroShowing = true;
  new IntersectionObserver(([e]) => { heroShowing = e.isIntersecting; }).observe(roomCanvas);
  let last = 0;
  function loop(t) {
    if (t - last >= 100 && !document.hidden) {
      last = t;
      const now = Date.now();
      if (heroShowing) drawRoom(now);
      drawMates(now);
    }
    requestAnimationFrame(loop);
  }

  $('controls').addEventListener('input', changed);
  let resizeTimer = 0;
  addEventListener('resize', () => { clearTimeout(resizeTimer); resizeTimer = setTimeout(fitRoom, 120); });

  // The visitor's own hour, so the house starts in their time of day.
  hourInput.value = String(new Date().getHours());
  changed();
  drawMates(Date.now());
  if (!still) requestAnimationFrame(loop);

  // ---- Recordings: play while on screen ---------------------------------------------------
  const videos = [...document.querySelectorAll('video')];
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

  // ---- Downloads: point the buttons straight at the newest files ------------------------
  const isMac = /Mac|iPhone|iPad/.test(navigator.userAgentData?.platform || navigator.platform || '');
  if (isMac) {
    for (const row of document.querySelectorAll('.dl-row')) {
      const mac = row.querySelector('[data-dl="mac"]');
      const win = row.querySelector('[data-dl="win"]');
      mac.classList.add('primary');
      win.classList.remove('primary');
      row.prepend(mac, ' ');
    }
  }
  fetch(`https://api.github.com/repos/${T.repo}/releases?per_page=10`)
    .then((r) => (r.ok ? r.json() : Promise.reject(r.status)))
    .then((list) => {
      const find = (re) => {
        for (const rel of list) {
          if (rel.draft) continue;
          const a = rel.assets.find((x) => re.test(x.name));
          if (a) return a.browser_download_url;
        }
        return null;
      };
      const urls = { win: find(/Setup.*\.exe$/i), mac: find(/mac.*\.(zip|dmg)$/i) };
      for (const a of document.querySelectorAll('[data-dl]')) if (urls[a.dataset.dl]) a.href = urls[a.dataset.dl];
      const newest = list.find((r) => !r.draft);
      const v = $('version');
      if (newest && v) v.textContent = `${v.dataset.prefix} ${newest.tag_name.replace(/^v/, '')}`;
    })
    .catch(() => { /* the buttons already lead to the releases page */ });
})();
