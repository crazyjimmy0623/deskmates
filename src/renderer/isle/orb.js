const button = document.querySelector('button');
let press = null;
let moving = false;
let hoverEnabled = true;
let alertTimer;
let hint = button.title;
let tip = '';
const ring = document.querySelector('.ring circle');
const RIM = 2 * Math.PI * 20.6;
ring.style.strokeDasharray = RIM;
// What the island would show in its lobes (isle.js orbBadge).
function badge(b) {
  if ('mate' in b) setMate(b.mate);
  if (!('ring' in b)) return;
  tip = b.tip || '';
  button.classList.toggle('timing', b.ring !== null && b.ring !== undefined);
  if (b.ring !== null && b.ring !== undefined) {
    ring.style.strokeDashoffset = RIM * (1 - b.ring);
    if (b.color) ring.style.color = b.color;
  }
  button.classList.toggle('work', b.mood === 'work');
  button.classList.toggle('wait', b.mood === 'wait');
  button.classList.toggle('low', !!b.low);
  if (b.time && timeEl.textContent !== b.time) timeEl.textContent = b.time;
  timeLobe.classList.toggle('timing', !!b.timing);
  if (b.timing && b.color) timeLobe.style.setProperty('--pomo', b.color);
  if (`${b.up}|${b.upColor}` !== up) {
    up = `${b.up}|${b.upColor}`;
    for (const el of ups) el.innerHTML = b.up ? window.IsleUpdate.ring(b.up, 14, b.upColor) : '';
  }
  // The card is open: it shows all of this itself, and may reach over the mate.
  // Back under a pointer that never left this spot: that is not the pointer arriving (no card again).
  if (document.body.classList.contains('away') && !b.open) quietUntil = performance.now() + 600;
  document.body.classList.toggle('away', !!b.open);
  lobes();
}

// ---- The lobes: the time, and the song while one plays -----------------------------------------
// Black water out of the ball (orb.html, .goo). Each is a shape in the goo layer, reaching from the
// ball's middle out past what it says, and the words on top of it.
const timeLobe = document.querySelector('.lobe.time');
const songLobe = document.querySelector('.lobe.song');
const ups = [...document.querySelectorAll('.lobe .up')]; // a newer version: a small ring, with the clock or the song
let up = '';
const timeEl = timeLobe.querySelector('.clock');
const artEl = songLobe.querySelector('.art');
const gTime = document.querySelector('.g-time');
const gSong = document.querySelector('.g-song');
// Until the island sends its own (isle.js barTime): the same clock, the hour without 上午/下午.
timeEl.textContent = new Intl.DateTimeFormat(navigator.language, { hour: 'numeric', minute: '2-digit' }).formatToParts(new Date()).filter(p => p.type !== 'dayPeriod').map(p => p.value).join('').trim();
let media = null;
let where = ''; // 'both' (time left, song right), 'left' or 'right' (both that way)
function setMedia(m) {
  media = m && m.title ? m : null;
  const playing = !!media?.playing;
  const art = playing && typeof media.art === 'string' && media.art.startsWith('data:') ? media.art : '';
  if (artEl.getAttribute('src') !== art) { if (art) artEl.src = art; else artEl.removeAttribute('src'); }
  artEl.classList.toggle('has', !!art);
  songLobe.title = media ? [media.title, media.artist].filter(Boolean).join(' — ') : '';
  lobes();
}
desk.on('media', setMedia);
desk.invoke('media:get').then(m => { if (m !== undefined) setMedia(m); }).catch(() => {});
for (const el of [timeLobe, songLobe]) el.addEventListener('click', () => desk.send('orb:gesture', 'activate'));
function side(s) {
  if (s !== 'left' && s !== 'right' && s !== 'both') return;
  where = s;
  lobes();
}
const CX = 156;              // the ball's middle across the window
const MID = 8, PAD = 12;     // from the middle to the words (with a song: time left, song right); past them
// At rest it is a bar, never a ball: two halves of water from the middle out, the ball drawn flat
// inside them. Picked up, the halves run back into the middle and it is a round drop; set down, they
// spring out again (orb.html .g-lobe).
function lobes() {
  const body = document.body.classList;
  const carried = body.contains('dragging') || body.contains('docking');
  const words = !carried && !body.contains('away');
  const playing = !!media?.playing;
  ups.forEach((el, i) => el.classList.toggle('on', !!el.firstChild && playing === (i === 1)));
  const tw = timeLobe.querySelector('.in').offsetWidth, sw = songLobe.querySelector('.in').offsetWidth;
  const half = playing ? MID + Math.max(tw, sw) + PAD : Math.max(30, tw / 2 + PAD + 2);
  for (const [g, dir] of [[gTime, -1], [gSong, 1]]) {
    // Each half reaches a bar's height past the middle, under the other: two rounded ends meeting
    // there would pinch the bar in.
    g.style.left = `${dir < 0 ? CX - half : CX - 30}px`;
    g.style.width = `${half + 30}px`;
    g.style.transformOrigin = dir < 0 ? 'calc(100% - 30px) 50%' : '30px 50%';
    if (carried && g.classList.contains('on')) {
      // Run back in from wherever it is now (the spread may still be playing): a transition would not
      // start from a CSS animation's value, and the bar would vanish at once.
      // As scale(): from a matrix to a flat (singular) one there is no interpolating, only a jump.
      const m = getComputedStyle(g).transform.match(/^matrix\(([^,]+),[^,]+,[^,]+,([^,]+),/);
      const from = m ? `scale(${+m[1]}, ${+m[2]})` : 'scale(1, 1)';
      g.classList.remove('on');
      if (!matchMedia('(prefers-reduced-motion: reduce)').matches) {
        g.animate([{ transform: from }, { transform: 'scale(0, 1)' }], { duration: 280, easing: 'cubic-bezier(.45,0,.3,1)' });
      }
    } else g.classList.toggle('on', !carried);
  }
  // The words: the time in the middle on its own, or the time left and the song right.
  const box = (el, x, w, on) => {
    el.style.left = `${x}px`;
    el.style.width = `${w}px`;
    el.classList.toggle('on', on);
  };
  if (playing) {
    box(timeLobe, CX - half, half - MID, words);
    box(songLobe, CX + MID, half - MID, words);
  } else {
    box(timeLobe, CX - half, 2 * half, words);
    box(songLobe, CX + MID, half - MID, false);
  }
  body.toggle('flat', !carried);
  barWidth = 2 * half;
  reshape();
}

// ---- The mate on top ---------------------------------------------------------------------------
const mateEl = document.querySelector('.mate');
const mateImg = mateEl.querySelector('img');
const FEET = 38 + 5; // the ball's top at rest (its 44 drawn at .91 inside the 48)
function setMate(m) {
  mateEl.classList.toggle('has', !!m);
  if (!m) { reshape(); return; }
  if (mateImg.getAttribute('src') !== m.src) mateImg.src = m.src;
  mateImg.style.width = `${m.w}px`;
  mateImg.style.height = `${m.h}px`;
  mateEl.style.left = `${156 - m.w / 2}px`;
  mateEl.style.top = `${FEET - m.h + m.rim}px`;
  mateEl.title = m.name || '';
  reshape();
}

// ---- What takes the pointer: the ball (main knows it), the capsule and the mate ------------------
let shapeKey = '';
let barWidth = 60; // the bar at rest, for the card to grow out of (orb-motion.js)
let shapeFrame = 0;
function reshape() {
  if (shapeFrame) return;
  shapeFrame = requestAnimationFrame(() => {
    shapeFrame = 0;
    const rects = [];
    const away = document.body.classList.contains('away');
    for (const el of [timeLobe, songLobe, mateEl]) {
      if (away || (el === mateEl ? !el.classList.contains('has') : !el.classList.contains('on'))) continue;
      // Where it is laid out, not where an animation has it this frame (that would reshape every frame).
      const r = { x: el.offsetLeft, y: el.offsetTop, width: el.offsetWidth, height: el.offsetHeight };
      if (r.width && r.height) rects.push({ x: r.x - 1, y: r.y - 1, width: r.width + 2, height: r.height + 2 });
    }
    const full = sim.run || moving || document.body.classList.contains('docking');
    const key = JSON.stringify([full, barWidth, rects.map(r => [r.x, r.y, r.width, r.height].map(Math.round))]);
    if (key === shapeKey) return;
    shapeKey = key;
    desk.send('orb:shape', { full, rects, bar: barWidth });
  });
}
const sizes = new ResizeObserver(() => lobes());
for (const el of document.querySelectorAll('.lobe .in')) sizes.observe(el);
setInterval(reshape, 2000); // a lobe that grew while the window was busy

let quietUntil = 0, pulled = false; // just set down after being pulled off the bar: the pointer is on it, not arriving
// Pointed at and held still a moment: the card. Reached for to be picked up (pressed before then),
// no card starting to grow only to be cut off by the drag.
let hoverTimer = 0;
button.addEventListener('pointerenter', e => {
  if (performance.now() < quietUntil) return;
  if (!hoverEnabled || moving || e.buttons || e.pointerType === 'touch') return;
  clearTimeout(hoverTimer);
  hoverTimer = setTimeout(() => { if (!press && !moving) desk.send('orb:gesture', 'hover'); }, 180);
});
button.addEventListener('pointerleave', () => { clearTimeout(hoverTimer); desk.send('orb:gesture', 'leave'); });
// Files dragged onto it: the card opens at once, whichever way it usually does, to drop them on.
document.addEventListener('dragenter', e => {
  if (e.relatedTarget || moving || ![...(e.dataTransfer?.types || [])].includes('Files')) return;
  desk.send('orb:gesture', 'hover', { files: true });
});
document.addEventListener('dragleave', e => { if (!e.relatedTarget) desk.send('orb:gesture', 'leave'); });
// ---- Dragging: a drop of water ------------------------------------------------------------------
// The window follows the pointer (main, Orb.step, asked once a frame). The drop stretches along the
// way it moves and trails a little behind; let go, it wobbles back round and settles with a squash.
const drop = document.querySelector('.drop');
const gDrop = document.querySelector('.g-drop'); // its black, in the goo layer with the bar
const sim = {
  run: false, last: 0, wx: 0, wy: 0, vx: 0, vy: 0, px: 0, py: 0, // px/py: the pointer on the screen
  d: { x: 0, y: 0, vx: 0, vy: 0 }, // stretch, a vector along the motion
  o: { x: 0, y: 0, vx: 0, vy: 0 }, // trailing offset, px
  q: { x: 0, vx: 0 },              // squash on landing
  m: { y: 0, vy: 0, x: 0, vx: 0 },   // the mate: its hop, and how far it lags
};
const clampLen = (x, y, max) => { const l = Math.hypot(x, y); return l > max ? [x * max / l, y * max / l] : [x, y]; };
function spring(s, key, target, k, c, h) {
  const a = -k * (s[key] - target) - c * s['v' + key];
  s['v' + key] += a * h;
  s[key] += s['v' + key] * h;
}
function tick(t) {
  const dt = Math.min(0.05, sim.last ? (t - sim.last) / 1000 : 1 / 60);
  sim.last = t;
  if (moving) desk.send('orb:gesture', 'step');
  // How fast the pointer (and the ball with it) moves, CSS px/s, smoothed. The window's own
  // screenX lags behind moves made from the main process, so the pointer is the measure.
  const x = sim.px, y = sim.py;
  if (dt > 0) {
    const f = moving ? 0.35 : 1;
    sim.vx += ((moving ? (x - sim.wx) / dt : 0) - sim.vx) * f;
    sim.vy += ((moving ? (y - sim.wy) / dt : 0) - sim.vy) * f;
  }
  sim.wx = x; sim.wy = y;
  // The window itself trails the pointer on a spring (main, Orb.step); here the drop stretches along
  // the way it goes, the faster the longer, and jiggles when that changes.
  const [tx, ty] = moving ? clampLen(sim.vx / 900, sim.vy / 900, 0.34) : [0, 0];
  const [ox, oy] = [0, 0];
  // Held: quick but springy. Let go: a loose, bouncy spring (the wobble).
  const resp = moving ? 0.2 : 0.42, damp = moving ? 0.42 : 0.28;
  const k = (2 * Math.PI / resp) ** 2, c = 4 * Math.PI * damp / resp;
  for (let h = 1 / 240, left = dt; left > 1e-6; left -= h) {
    const step = Math.min(h, left);
    spring(sim.d, 'x', tx, k, c, step); spring(sim.d, 'y', ty, k, c, step);
    // Let go mid-swing, the drop slides home quickly (a small overshoot), so the bar has a drop to run
    // out of where it lands (orb.html .g-lobe.on's delay).
    const ko = moving ? k : (2 * Math.PI / 0.24) ** 2, co = moving ? c : 4 * Math.PI * 0.55 / 0.24;
    spring(sim.o, 'x', ox, ko, co, step); spring(sim.o, 'y', oy, ko, co, step);
    spring(sim.q, 'x', 0, (2 * Math.PI / 0.34) ** 2, 4 * Math.PI * 0.3 / 0.34, step);
    // The mate: a softer spring than the drop, so it trails the ball and leans into the carry.
    spring(sim.m, 'y', moving ? -3 : 0, (2 * Math.PI / 0.38) ** 2, 4 * Math.PI * 0.42 / 0.38, step);
    spring(sim.m, 'x', moving ? Math.max(-9, Math.min(9, -sim.vx * 0.008)) : 0, (2 * Math.PI / 0.3) ** 2, 4 * Math.PI * 0.35 / 0.3, step);
  }
  const mag = Math.min(0.36, Math.hypot(sim.d.x, sim.d.y));
  const ang = Math.atan2(sim.d.y, sim.d.x) * 180 / Math.PI;
  const q = Math.max(-0.2, Math.min(0.2, sim.q.x));
  drop.style.transform = gDrop.style.transform = `translate(${sim.o.x.toFixed(2)}px, ${sim.o.y.toFixed(2)}px) `
    + `rotate(${ang.toFixed(1)}deg) scale(${(1 + mag).toFixed(4)}, ${(1 - mag * 0.65).toFixed(4)}) rotate(${(-ang).toFixed(1)}deg) `
    + `scale(${(1 + q).toFixed(4)}, ${(1 - q).toFixed(4)})`;
  const lean = Math.max(-14, Math.min(14, sim.m.x * 2.2));
  mateEl.style.transform = `translate(${(sim.o.x + sim.m.x).toFixed(2)}px, ${(sim.o.y + sim.m.y + 22 * q * 0.9).toFixed(2)}px) rotate(${lean.toFixed(1)}deg)`;
  const still = Math.abs(sim.m.y) + Math.abs(sim.m.vy) + Math.abs(sim.m.x) + Math.abs(sim.m.vx) + Math.abs(sim.d.x) + Math.abs(sim.d.y) + Math.abs(sim.d.vx) + Math.abs(sim.d.vy)
    + Math.abs(sim.o.x) + Math.abs(sim.o.y) + Math.abs(sim.q.x) + Math.abs(sim.q.vx) < 0.002;
  if (moving || !still) requestAnimationFrame(tick);
  else { sim.run = false; document.body.classList.remove('wobble'); drop.style.transform = gDrop.style.transform = ''; mateEl.style.transform = ''; reshape(); }
}
function animate() {
  if (sim.run) return;
  sim.run = true;
  document.body.classList.add('wobble');
  sim.last = 0;
  sim.wx = sim.px; sim.wy = sim.py;
  reshape();
  requestAnimationFrame(tick);
}
function endDrag() {
  if (!moving) return;
  moving = false;
  button.classList.remove('dragging');
  document.body.classList.remove('dragging');
  lobes();
  desk.send('orb:gesture', 'drop');
  // The window lands under the pointer: that is not the pointer arriving, so no card for a moment.
  quietUntil = performance.now() + 1500;
  // Landing: flattens a little (more after a slow drop, the stretch carries a fast one), and the
  // mate gets bounced up off it.
  sim.q.vx += 2.2;
  sim.m.vy -= 70;
  animate();
}

let held = button; // what was picked up: the ball or the mate on it
for (const el of [button, mateEl]) el.addEventListener('pointerdown', e => {
  if (e.button !== 0 || !e.isPrimary || moving) return;
  clearTimeout(hoverTimer);
  press = { id: e.pointerId, x: e.clientX, y: e.clientY };
  held = el;
  el.setPointerCapture(e.pointerId);
  button.classList.add('pressing');
});
const onMove = e => {
  sim.px = e.screenX; sim.py = e.screenY;
  if (!press || e.pointerId !== press.id || !(e.buttons & 1)) return;
  if (Math.max(Math.abs(e.clientX - press.x), Math.abs(e.clientY - press.y)) < 3) return;
  moving = true;
  const at = { x: press.x, y: press.y };
  press = null;
  button.classList.remove('pressing');
  button.classList.add('dragging');
  document.body.classList.add('dragging');
  lobes();
  desk.send('orb:gesture', 'move', at);
  // Picked up: the mate hops.
  sim.m.vy -= 90;
  animate();
};
const onUp = e => {
  if (moving) { endDrag(); return; }
  if (press?.id !== e.pointerId) return;
  press = null;
  button.classList.remove('pressing');
  if (document.elementFromPoint(e.clientX, e.clientY)?.closest('button, .mate')) desk.send('orb:gesture', 'activate');
};
for (const el of [button, mateEl]) {
  el.addEventListener('pointermove', onMove);
  el.addEventListener('pointerup', onUp);
}
function cancelPress() {
  press = null;
  button.classList.remove('pressing');
}
for (const el of [button, mateEl]) {
  el.addEventListener('lostpointercapture', () => { if (el === held) { endDrag(); cancelPress(); } });
  el.addEventListener('pointercancel', () => { endDrag(); cancelPress(); });
}
button.addEventListener('click', e => { if (e.detail === 0) desk.send('orb:gesture', 'activate'); });
// Loaded ahead to be pulled off the bar (windows.js warmOrb): a drop from its first frame, never the
// bar for a moment. Not pulled off after all, main says so ('rest') and it spreads into the bar.
if (new URLSearchParams(location.search).has('spare')) {
  for (const el of [gTime, gSong, timeLobe, songLobe]) el.classList.add('instant');
  button.classList.add('dragging');
  document.body.classList.add('dragging');
}
desk.on('isle', data => {
  if (data.rest && !moving) {
    button.classList.remove('dragging');
    document.body.classList.remove('dragging');
    for (const el of [gTime, gSong, timeLobe, songLobe]) el.classList.remove('instant');
    lobes();
  }
  if ('orbHover' in data) hoverEnabled = data.orbHover;
  if (data.pointer) { sim.px = data.pointer.x; sim.py = data.pointer.y; } // carried off the bar: main says where the pointer is
  // Pulled off the bar at the top of the screen (windows.js isle:undock): already held.
  if (data.grabbed && !moving) {
    moving = true;
    pulled = true;
    press = null;
    // Just torn off the bar (isle.js peel): no bar here, a drop, long from the snap and still
    // springing back up toward where it came from, that rounds itself off.
    const all = [gTime, gSong, timeLobe, songLobe];
    for (const el of all) el.classList.add('instant');
    for (const g of [gTime, gSong]) g.classList.remove('on');
    button.classList.add('dragging');
    document.body.classList.add('dragging');
    lobes();
    void document.body.offsetWidth;
    for (const el of all) el.classList.remove('instant');
    // The snap: tall and thin, then a jelly wobble (the squash spring, loose, its own: the carry's
    // stretch would swallow it), drawn back up toward the bar a little and dropping into place.
    Object.assign(sim.d, { x: 0, y: 0, vx: 0, vy: 0 });
    Object.assign(sim.o, { x: 0, y: -5, vx: 0, vy: 0 });
    Object.assign(sim.q, { x: -0.2, vx: -0.6 });
    sim.m.vy -= 120;
    animate();
    // On the screen as a drop: the island can stop drawing its own (isle.js peel).
    requestAnimationFrame(() => desk.send('orb:gesture', 'shown'));
  }
  // Let go into the bar at the top: no landing, the docking comes with it (below).
  if (data.moveEnded && data.docking && moving) {
    moving = false;
    pulled = false;
    cancelPress();
  }
  if (data.moveEnded && moving) {
    quietUntil = performance.now() + 1500;
    pulled = false;
    sim.q.vx += 2.2; // landing
    sim.m.vy -= 70;
    moving = false;
    button.classList.remove('dragging');
    document.body.classList.remove('dragging');
    lobes();
    cancelPress();
    animate();
  }
  // Let go mid-swing: main put the window where the pointer is; the drop is drawn where it really
  // was and slides the rest of the way, overshooting, stretched by how fast it went.
  if (data.fling) {
    const f = data.fling, roomX = 120, up = 30, down = 4;
    sim.o.x = Math.max(-roomX, Math.min(roomX, f.x || 0));
    sim.o.y = Math.max(-up, Math.min(down, f.y || 0));
    sim.o.vx = Math.max(-1500, Math.min(1500, f.vx || 0));
    sim.o.vy = Math.max(-1500, Math.min(1500, f.vy || 0));
    const [sx, sy] = clampLen((f.vx || 0) / 900, (f.vy || 0) / 900, 0.34);
    sim.d.x = sx; sim.d.y = sy;
    sim.q.vx += Math.min(2.5, Math.hypot(f.vx || 0, f.vy || 0) / 900); // a hard stop squashes more
    animate();
  }
  // Let go by the bar at the top: it glides up there (main) and spreads into the bar's shape, which
  // then takes over (windows.js dockIfAtTop).
  if (data.dock) {
    document.body.style.setProperty('--dock-w', `${data.dock.w}px`);
    document.body.style.setProperty('--dock-h', `${data.dock.h}px`);
    document.body.classList.add('docking');
    // Sucked up into the top: long along the way up, no slide left over from the throw.
    Object.assign(sim.d, { x: 0, y: 0.3, vx: 0, vy: 0 });
    Object.assign(sim.o, { vx: 0, vy: 0 });
    animate();
    lobes();
  }
  if (data.side) side(data.side);
  if (data.orbHint) hint = data.orbHint;
  if (data.badge) badge(data.badge);
  if (data.orbHint || data.badge) {
    button.ariaLabel = tip ? `${tip}
${hint}` : hint;
    button.title = document.body.classList.contains('away') ? '' : button.ariaLabel; // no tooltip over the open card
  }
  if (data.alert) {
    button.classList.add('alert');
    clearTimeout(alertTimer);
    alertTimer = setTimeout(() => button.classList.remove('alert'), 2200);
  }
});
