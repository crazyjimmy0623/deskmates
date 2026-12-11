// The page's moving parts. The house and the buddies are drawn by the game's own code
// (src/shared/catalog.js, sprites.js, iso.js, copied to app/shared/ by build.mjs), so the site always
// shows what the app shows. "Try it here" goes further: the app's own room page, in a frame, with
// demo/hub.js standing in for the main process.
(() => {
  const T = window.DM || {};
  const HERE = new URL('.', document.currentScript.src); // the site's root, from either language's page
  const V = new URL(document.currentScript.src).searchParams.get('v') || '';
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
  document.addEventListener('keydown', (e) => { if (e.key === 'Escape') setOpen(false); });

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
    // Words straight on the wallpaper turn dark when the sky is bright.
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

  function fitRoom() {
    if (!scene) return;
    const { size } = scene;
    const w = size.w * Z;
    const h = size.h * Z;
    if (roomCanvas.width !== w || roomCanvas.height !== h) { roomCanvas.width = w; roomCanvas.height = h; }
    // Whole device pixels per canvas pixel, as many as fit.
    const dpr = window.devicePixelRatio || 1;
    const box = roomCanvas.parentElement.getBoundingClientRect();
    const maxH = Math.max(260, Math.min(window.innerHeight * 0.58, 600));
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
    const hour = playing ? playHour() : +hourInput.value;
    const w = picked('weather');
    hourOut.textContent = hourText(hour);
    paintSky(hour, w === 'clear' ? null : w);
    if (playing) return;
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

  // ---- Play: the app's own room, running here ---------------------------------------------
  // Nothing of it is fetched until asked for. The hub (demo/hub.js) lives in this page; the room
  // page in the frame talks to it as it would to the app.
  const deskEl = document.querySelector('.desk');
  const frame = $('playFrame');
  const startBtn = $('playStart');
  const TOD = { day: 13, dusk: 18, night: 22 }; // the hours room.js shows for each setting
  let hub = null;
  let playing = false;
  const zh = document.documentElement.lang.startsWith('zh');
  const playHour = () => TOD[picked('tod')] ?? new Date().getHours() + new Date().getMinutes() / 60;
  const load = (src) => new Promise((done, failed) => {
    const el = document.createElement('script');
    el.src = new URL(`${src}?v=${V}`, HERE);
    el.onload = done;
    el.onerror = failed;
    document.head.append(el);
  });
  const fill = (text, values) => text.replace(/\{(\w+)\}/g, (m, k) => values[k] ?? m);
  const pick = (name, value) => {
    const el = document.querySelector(`input[name="${name}"][value="${value}"]`);
    if (el) el.checked = true;
    return !!el;
  };
  // The room has its own switches for these (the House shelf): what it holds shows here too.
  const mirror = (s) => {
    pick('tod', s.timeOfDay in TOD ? s.timeOfDay : 'clock');
    pick('weather', s.weather);
    changed();
  };

  async function startPlay() {
    if (playing || startBtn.disabled) return;
    const label = startBtn.textContent;
    startBtn.disabled = true;
    startBtn.textContent = T.say.loading;
    try {
      if (!hub) {
        if (!window.__deskHub) { await load('demo/main.js'); await load('demo/hub.js'); }
        hub = window.__deskHub.start(zh ? 'zh' : 'en');
        hub.listen('progress', (p) => { $('coins').textContent = p.coins; });
        $('coins').textContent = hub.progress.snapshot().coins;
        hub.listen('settings', mirror);
        frame.src = new URL(`app/renderer/room/index.html?lang=${hub.lang}`, HERE);
      }
    } catch {
      startBtn.disabled = false;
      startBtn.textContent = label;
      return;
    }
    startBtn.disabled = false;
    startBtn.textContent = label;
    playing = true;
    frame.hidden = false;
    deskEl.classList.add('playing');
    // The save's own time and weather; a new save (weather: auto) takes the weather showing here.
    const s = hub.store.settings;
    if (['clear', 'rain', 'snow', 'petals', 'leaves'].includes(s.weather)) mirror(s);
    else hub.call('settings:set', { weather: picked('weather') });
    document.querySelector('.house').scrollIntoView({ block: 'start', behavior: still ? 'auto' : 'smooth' });
  }
  startBtn.addEventListener('click', startPlay);
  $('playBack').addEventListener('click', () => {
    playing = false;
    frame.hidden = true;
    deskEl.classList.remove('playing');
    changed();
    fitRoom();
  });

  // A small picture of anything in the catalog, as the app's own lists draw it.
  function pictureOf(id) {
    const [type, rest] = id.split(/:(.*)/s);
    const c = document.createElement('canvas');
    const x = c.getContext('2d');
    let src = null;
    if (type === 'skin' || type === 'acc') {
      c.width = Sprites.W * Sprites.RES;
      c.height = Sprites.H * Sprites.RES;
      Sprites.drawCharacterAt(x, Sprites.RES, 0, 0, type === 'skin' ? rest : 'office', 'rest', 0, Sprites.colorsFor(210), 1, type === 'acc' ? { accessory: rest } : {});
    } else if (type === 'obj') src = Iso.objectSprite(rest, false, { frame: 0, active: true, now: Date.now(), hour: 12, meeting: true })?.canvas;
    else if (type === 'block' && Iso.BLOCKS[rest]) src = Iso.blockSprite(rest)?.canvas;
    else if (type === 'floor' || type === 'wall') {
      const f = (type === 'floor' ? Iso.FLOORS : Iso.WALLS)[rest];
      c.width = c.height = 32;
      x.fillStyle = f?.base || '#888';
      if (type === 'floor') { x.beginPath(); x.moveTo(16, 6); x.lineTo(31, 14); x.lineTo(16, 22); x.lineTo(1, 14); x.fill(); } else {
        x.fillRect(4, 3, 24, 24);
        x.fillStyle = f?.trim || '#444';
        x.fillRect(4, 23, 24, 4);
      }
    }
    if (src) { c.width = src.width; c.height = src.height; x.drawImage(src, 0, 0); }
    if (!c.width) return null;
    // Only the drawing itself: the app's sprites leave room above for the tallest thing.
    const px = x.getImageData(0, 0, c.width, c.height).data;
    let x0 = c.width, y0 = c.height, x1 = -1, y1 = -1;
    for (let yy = 0; yy < c.height; yy++) {
      for (let xx = 0; xx < c.width; xx++) {
        if (!px[(yy * c.width + xx) * 4 + 3]) continue;
        if (xx < x0) x0 = xx;
        if (xx > x1) x1 = xx;
        if (yy < y0) y0 = yy;
        if (yy > y1) y1 = yy;
      }
    }
    if (x1 < 0) return null;
    const out = document.createElement('canvas');
    out.width = x1 - x0 + 1;
    out.height = y1 - y0 + 1;
    out.getContext('2d').drawImage(c, -x0, -y0);
    // Whole or half size when that fits the tile, squeezed in when not even half does.
    const fit = Math.min(38 / out.width, 38 / out.height);
    const k = fit >= 1 ? 1 : fit >= 0.5 ? 0.5 : fit;
    out.style.width = `${out.width * k}px`;
    out.style.height = `${out.height * k}px`;
    return out;
  }

  // Recruiting: the app's own machine (progress.js pull). A new buddy moves in right away, so there
  // is someone to see; in the app you invite them yourself.
  function pull(n) {
    const got = $('got');
    got.hidden = false;
    got.textContent = '';
    const r = hub.call('gacha:pull', n);
    const line = document.createElement('p');
    if (!r || r.error) { line.textContent = T.say.noCoins; got.append(line); return; }
    const row = document.createElement('div');
    row.className = 'got-row';
    const moved = [];
    let fresh = 0;
    for (const { id, duplicate } of r.results) {
      const item = Catalog.ITEMS.find((i) => i.id === id);
      const cell = document.createElement('span');
      cell.className = `got-item${duplicate ? ' again' : ''}`;
      cell.style.setProperty('--rare', Catalog.RARITY[item.rarity]?.color || '#888');
      if (duplicate) cell.title = T.say.again;
      else if (zh) cell.title = item.name;
      const pic = pictureOf(id);
      if (pic) cell.append(pic);
      row.append(cell);
      if (duplicate) continue;
      fresh += 1;
      if (id.startsWith('skin:')) {
        const skin = id.slice(5);
        const name = zh ? item.name : skin[0].toUpperCase() + skin.slice(1);
        if (hub.call('resident:add', { name, skin })?.id) moved.push(name);
      }
    }
    line.textContent = [fill(T.say.new, { n: fresh }), ...moved.map((name) => fill(T.say.movedIn, { name }))].join(' · ');
    got.append(row, line);
  }
  $('pull1').addEventListener('click', () => pull(1));
  $('pull10').addEventListener('click', () => pull(10));

  // "You are in this program": what the app learns from the system, said by hand here.
  $('apps').addEventListener('change', () => {
    const app = picked('app');
    if (app === 'away') hub.away();
    else hub.use(app);
  });
  // The app's show-and-tell: three made-up Claude Code sessions, about half a minute.
  $('playAI').addEventListener('click', (e) => {
    e.currentTarget.disabled = true;
    hub.playAI();
    setTimeout(() => { $('playAI').disabled = false; }, 27000);
  });
  // Start over asks once more on the button itself.
  let sure = 0;
  $('playReset').addEventListener('click', (e) => {
    const b = e.currentTarget;
    if (!sure) {
      const label = b.textContent;
      b.textContent = b.dataset.ask;
      sure = setTimeout(() => { sure = 0; b.textContent = label; }, 3000);
      return;
    }
    hub.reset();
    location.hash = 'play';
    location.reload();
  });

  // ---- The loop: ten frames a second, only while the tab is showing ---------------------
  let heroShowing = true;
  new IntersectionObserver(([e]) => { heroShowing = e.isIntersecting; }).observe(roomCanvas);
  let last = 0;
  function loop(t) {
    if (t - last >= 100 && !document.hidden) {
      last = t;
      const now = Date.now();
      if (heroShowing && !playing) drawRoom(now);
      drawMates(now);
    }
    requestAnimationFrame(loop);
  }

  $('controls').addEventListener('input', (e) => {
    changed();
    if (!playing) return;
    if (e.target.name === 'tod') hub.call('settings:set', { timeOfDay: e.target.value });
    if (e.target.name === 'weather') hub.call('settings:set', { weather: e.target.value });
  });
  let resizeTimer = 0;
  addEventListener('resize', () => { clearTimeout(resizeTimer); resizeTimer = setTimeout(fitRoom, 120); });

  // The visitor's own hour, so the house starts in their time of day.
  hourInput.value = String(new Date().getHours());
  changed();
  drawMates(Date.now());
  if (!still) requestAnimationFrame(loop);
  if (location.hash === '#play') startPlay(); // a link straight into the room, and where Start over comes back to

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
      row.prepend(row.querySelector('[data-dl="mac"]'), ' ');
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
