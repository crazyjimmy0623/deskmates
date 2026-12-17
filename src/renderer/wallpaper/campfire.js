/* global Sprites */
// The moving pixel wallpaper (mac/Sources/Deskmates/Wallpaper/Wallpaper.swift): stars twinkle, the fire
// dances, sparks drift up, the pot steams, fireflies wander, and 邦邦 stands by the campfire.
// One background cell = 4 points on screen, one 邦邦 cell = 2 points (as fine as the island's mates).
// 10 frames a second. The Mac reads its painted background from ~/.deskmates/wallpaper/static.png +
// layout.json; when those are there (copied over from a Mac) they are used here too, otherwise the
// same kind of night is painted from code, sized to the screen.
(function (root) {
  // Resurrect 64, the palette the island's colours come from.
  const COLORS = {
    white: '#ffffff', cream: '#fdcbb0', pale: '#fbff86', sun: '#f9c22b', fire_org: '#fb6b1d', fire_red: '#e83b3b', mist: '#c7dcd0',
    blue: '#8fd3ff', lilac: '#a884f3',
  };
  const hex = (h) => [parseInt(h.slice(1, 3), 16), parseInt(h.slice(3, 5), 16), parseInt(h.slice(5, 7), 16)];
  const rand = (a, b) => a + Math.random() * (b - a);
  const randInt = (a, b) => Math.floor(rand(a, b + 1));
  const clamp = (v, lo, hi) => Math.min(Math.max(v, lo), hi);

  // A seeded random: the painted night is the same every time.
  function seeded(seed) {
    let s = seed >>> 0;
    return () => {
      s = (s + 0x6D2B79F5) >>> 0;
      let t = s;
      t = Math.imul(t ^ (t >>> 15), t | 1);
      t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }

  // ---- The painted background (what static.png is on the Mac) ----------------------------------
  function paint(W, H) {
    const R = seeded(7);
    const data = new Uint8ClampedArray(W * H * 4);
    const put = (x, y, c) => {
      x = Math.round(x);
      y = Math.round(y);
      if (x < 0 || y < 0 || x >= W || y >= H) return;
      const [r, g, b] = typeof c === 'string' ? hex(c) : c;
      const i = (y * W + x) * 4;
      data[i] = r; data[i + 1] = g; data[i + 2] = b; data[i + 3] = 255;
    };
    const get = (x, y) => { const i = (y * W + x) * 4; return `#${[data[i], data[i + 1], data[i + 2]].map((v) => v.toString(16).padStart(2, '0')).join('')}`; };
    const dither = (x, y) => (x + y) % 2 === 0;
    const BAYER = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5];
    const bayer = (x, y) => (BAYER[(y & 3) * 4 + (x & 3)] + 0.5) / 16;
    // Smooth 1-D noise for skylines.
    const ridge = (amp, step, rnd) => {
      const pts = [];
      for (let i = 0; i <= Math.ceil(W / step) + 1; i++) pts.push(rnd());
      return (x) => {
        const f = x / step;
        const i = Math.floor(f);
        const t = f - i;
        const k = t * t * (3 - 2 * t);
        return (pts[i] * (1 - k) + pts[i + 1] * k) * amp;
      };
    };

    const fx = Math.round(W * 4 / 5);
    const fy = H - 34;
    const groundTop = fy - 14;

    // Sky: dark at the top, bluer down to the horizon; the bands meet in an ordered (Bayer) dither.
    const SKY = ['#2e222f', '#323353', '#484a77'];
    for (let y = 0; y < H; y++) {
      for (let x = 0; x < W; x++) {
        const v = Math.min(1, y / groundTop) * 2.4 + (bayer(x, y) - 0.5) * 0.7;
        put(x, y, SKY[clamp(Math.floor(v), 0, 2)]);
      }
    }

    // The moon: a crescent, top left.
    const mx = Math.round(W * 0.16);
    const my = Math.round(groundTop * 0.24);
    const mr = Math.max(6, Math.round(H * 0.035));
    for (let y = -mr - 3; y <= mr + 3; y++) {
      for (let x = -mr - 3; x <= mr + 3; x++) {
        const d = Math.hypot(x, y);
        const shade = Math.hypot(x - mr * 0.55, y - mr * 0.25);
        if (d <= mr && shade > mr * 0.92) put(mx + x, my + y, shade < mr * 1.12 ? '#9babb2' : '#c7dcd0');
        else if (d > mr && d <= mr + 2.5 && dither(mx + x, my + y) && shade > mr) put(mx + x, my + y, '#484a77');
      }
    }

    // Stars, kept off the moon and above the hills.
    const stars = [];
    const STAR_COLORS = ['white', 'cream', 'blue', 'mist', 'lilac'];
    const count = Math.round((W * groundTop) / 520);
    for (let i = 0; i < count; i++) {
      const x = Math.floor(R() * W);
      const y = Math.floor(R() * groundTop * 0.7);
      if (Math.hypot(x - mx, y - my) < mr + 6) continue;
      stars.push([x, y, STAR_COLORS[Math.floor(R() * STAR_COLORS.length)], R() < 0.18 ? 1 : 0]);
    }

    // Far mountains with moonlit left slopes, then nearer hills, then the trees.
    const far = ridge(groundTop * 0.34, 46, R);
    const farFine = ridge(groundTop * 0.06, 9, R);
    const farTop = (x) => Math.round(groundTop - groundTop * 0.12 - far(x) - farFine(x));
    for (let x = 0; x < W; x++) {
      const top = farTop(x);
      const lit = farTop(x - 1) > top; // rising to the right: faces the moon on the left
      for (let y = top; y < groundTop; y++) put(x, y, y === top && lit ? '#625565' : y < top + 3 && lit && dither(x, y) ? '#625565' : '#3e3546');
    }
    const hill = ridge(groundTop * 0.12, 30, R);
    const hillTop = (x) => Math.round(groundTop - 4 - hill(x));
    for (let x = 0; x < W; x++) for (let y = hillTop(x); y < groundTop; y++) put(x, y, '#313638');
    // Pines: stacked triangles, darker than the hills.
    const pine = (cx, base, h, col) => {
      for (let y = 0; y < h; y++) {
        const t = y / h;
        const tier = (y * 3 / h) % 1; // three tiers, each wider at its bottom
        const half = Math.round((1.5 + tier * 3 + t * h * 0.22) * 0.9);
        for (let x = -half; x <= half; x++) put(cx + x, base - h + y, col);
      }
      put(cx, base, '#2e222f');
      put(cx, base + 1, '#2e222f');
    };
    for (let x = 4; x < W; x += 5 + Math.floor(R() * 9)) {
      if (Math.abs(x - fx) < 70) continue; // leave the camp clear
      if (R() < 0.3) continue;
      const h = 10 + Math.floor(R() * groundTop * 0.16);
      pine(x, hillTop(x) + 4 + Math.floor(R() * 4), h, R() < 0.5 ? '#2e222f' : '#252030');
    }

    // Ground, warmed by the fire: a dithered glow fading out from the flames.
    const GROUND = '#374e4a';
    for (let y = groundTop; y < H; y++) {
      for (let x = 0; x < W; x++) {
        const d = Math.hypot((x - fx) / 1.8, (y - (fy + 3)) * 1.2);
        // Fire light: up to three steps warmer near the flames, dithered between steps.
        const level = Math.floor(3.2 - d / 11 + (bayer(x, y) - 0.5));
        const c = level >= 3 ? '#9e4539' : level === 2 ? '#7a3045' : level === 1 ? '#694f62' : R() < 0.06 ? '#313638' : GROUND;
        put(x, y, c);
      }
    }
    // The hill line meets the ground softly.
    for (let x = 0; x < W; x++) if (dither(x, groundTop)) put(x, groundTop, '#313638');
    // Grass tufts.
    for (let i = 0; i < W / 6; i++) {
      const x = Math.floor(R() * W);
      const y = groundTop + 3 + Math.floor(R() * (H - groundTop - 4));
      if (Math.abs(x - fx) < 16 && Math.abs(y - fy) < 8) continue;
      const lit = Math.hypot((x - fx) / 1.7, y - fy) < 30;
      const c = lit ? '#cd683d' : '#547e64';
      put(x, y, c); put(x - 1, y - 1, c); put(x + 1, y - 1, c);
    }

    // The camp round the fire (src/art/ui/camp.png): a tent with its right face lit by the fire, a log to
    // sit on, stones and logs in the fire, a tripod and the pot hanging from it.
    const camp = root.Art?.ui('camp');
    if (camp) {
      for (let y = 0; y < camp.h; y++) {
        for (let x = 0; x < camp.w; x++) {
          const o = (y * camp.w + x) * 4;
          if (camp.data[o + 3]) put(fx + camp.dx + x, fy + camp.dy + y, [camp.data[o], camp.data[o + 1], camp.data[o + 2]]);
        }
      }
    }
    const potTop = fy - 27;

    return {
      W, H, data,
      layout: {
        colors: COLORS, stars, fire: [fx, fy], potTop,
        fireflies: { top: Math.round(groundTop * 0.55), bottom: H - 8, count: Math.round(W / 26) },
        bunbun: [fx - 27, fy + 6],
      },
      get,
    };
  }

  // ---- The animation (Wallpaper.swift tick) ------------------------------------------------------
  class Campfire {
    // art: { W, H, data (RGBA), layout } — painted here or read from the Mac's files.
    constructor(art) {
      const { W, H } = art;
      const j = art.layout || {};
      this.W = W;
      this.H = H;
      this.base = art.data;
      this.img = new ImageData(new Uint8ClampedArray(art.data), W, H);
      this.buf = this.img.data;
      this.color = {};
      for (const [k, v] of Object.entries({ ...COLORS, ...(j.colors || {}) })) this.color[k] = hex(v);
      this.stars = (j.stars || []).filter((s) => s.length === 4).map((s) => ({
        x: clamp(s[0] | 0, 0, W - 1), y: clamp(s[1] | 0, 0, H - 1), c: s[2] || 'white', cross: s[3] === 1, phase: rand(0, 6.28), speed: rand(0.4, 1.6),
      }));
      const fire = Array.isArray(j.fire) && j.fire.length >= 2 ? j.fire : [Math.floor(W * 4 / 5), H - 34];
      this.fx = clamp(fire[0], 0, W - 1);
      this.fy = clamp(fire[1], 0, H - 1);
      this.potTop = clamp(j.potTop ?? this.fy - 27, -H, H);
      const ff = j.fireflies || {};
      this.flyTop = clamp(ff.top ?? Math.floor(H / 2), 0, H - 1);
      this.flyBottom = Math.max(Math.min(ff.bottom ?? H - 8, H - 1), this.flyTop);
      this.flies = [];
      for (let i = 0; i < clamp(ff.count ?? 20, 0, 200); i++) this.flies.push({ x: rand(10, W - 10), y: rand(this.flyTop, this.flyBottom), vx: 0, vy: 0, phase: rand(0, 6.28) });
      const b = Array.isArray(j.bunbun) && j.bunbun.length >= 2 ? j.bunbun : [this.fx - 27, this.fy + 6];
      this.bunbunAt = { x: clamp(b[0], -W, 2 * W), y: clamp(b[1], -H, 2 * H) };
      this.puffs = [];
      this.sparks = [];
      this.frame = 0;
    }

    put(x, y, name) {
      const { W, H } = this;
      const c = this.color[name];
      if (!c || x < 0 || x >= W || y < 0 || y >= H) return;
      const i = (y * W + x) * 4;
      this.buf[i] = c[0]; this.buf[i + 1] = c[1]; this.buf[i + 2] = c[2]; this.buf[i + 3] = 255;
    }

    // One frame: the background, then everything that moves, into this.img.
    tick(t) {
      this.frame += 1;
      this.buf.set(this.base);
      this.drawStars(t);
      this.drawFire();
      this.drawSteam();
      this.drawFlies(t);
      return this.img;
    }

    // Stars: mostly their own colour, now and then a flash (a cross star grows four rays), now and then dark.
    drawStars(t) {
      for (const s of this.stars) {
        const v = Math.sin(t * s.speed + s.phase);
        if (v < -0.92) continue;
        this.put(s.x, s.y, v > 0.85 ? 'white' : s.c);
        if (s.cross && v > 0.2) for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) this.put(s.x + dx, s.y + dy, 'cream');
      }
    }

    // Flames: each frame a new width per row (narrower and brighter going up, shaky edges); sparks float up.
    drawFire() {
      const { fx, fy } = this;
      for (let dy = 0; dy < 14; dy++) {
        const half = Math.floor(6 * Math.pow(1 - dy / 14, 0.8) + rand(0, 1.6));
        for (let dx = -half; dx <= half; dx++) {
          const edge = Math.abs(dx) / Math.max(half, 1);
          let n;
          if (dy > 9 || (edge < 0.3 && dy > 5)) n = 'pale';
          else if (edge < 0.5 && dy > 2) n = 'sun';
          else if (edge < 0.8) n = 'fire_org';
          else n = 'fire_red';
          this.put(fx + dx, fy + 3 - dy, n);
        }
      }
      if (randInt(0, 3) === 0) this.sparks.push({ x: fx + randInt(-3, 3), y: fy - 9, age: 0, life: randInt(6, 12) });
      this.sparks = this.sparks.filter((s) => {
        if (s.age >= s.life) return false;
        s.x += rand(-0.6, 0.6);
        s.y -= 1;
        s.age += 1;
        if (Math.trunc(s.y) <= this.potTop + 12 && Math.abs(Math.round(s.x) - fx) <= 11) return false; // out against the pot
        this.put(Math.round(s.x), Math.trunc(s.y), s.age < s.life / 2 ? 'sun' : 'fire_org');
        return true;
      });
    }

    // Steam: out of the pot, slowly up and leaning left, thinner the higher it goes.
    drawSteam() {
      if (this.frame % 2 === 0) this.puffs.push({ x: this.fx + randInt(-3, 2), y: this.potTop - 2, age: 0, life: randInt(40, 60) });
      this.puffs = this.puffs.filter((p) => {
        if (p.age >= p.life) return false;
        p.x += Math.sin(p.age * 0.25 + p.y) * 0.25 - 0.12;
        p.y -= 0.5;
        p.age += 1;
        if (Math.random() < 1 - (p.age / p.life) * 0.75) {
          const x = Math.round(p.x);
          const y = Math.round(p.y);
          this.put(x, y, p.age < 22 ? 'mist' : 'cream');
          if (p.age < 14) this.put(x + 1, y, 'mist');
        }
        return true;
      });
    }

    // Fireflies: slow wandering, glowing on and off, one more pixel of light at their brightest.
    drawFlies(t) {
      const { W } = this;
      for (const f of this.flies) {
        f.vx = clamp(f.vx + rand(-0.05, 0.05), -0.3, 0.3);
        f.vy = clamp(f.vy + rand(-0.04, 0.04), -0.2, 0.2);
        f.x += f.vx;
        f.y += f.vy;
        if (f.x < 10 || f.x > W - 10) { f.vx = -f.vx; f.x = clamp(f.x, 10, W - 10); }
        if (f.y < this.flyTop || f.y > this.flyBottom) { f.vy = -f.vy; f.y = clamp(f.y, this.flyTop, this.flyBottom); }
        const glow = Math.sin(t * 1.3 + f.phase);
        if (glow > -0.2) {
          this.put(Math.trunc(f.x), Math.trunc(f.y), 'pale');
          if (glow > 0.7) this.put(Math.trunc(f.x) + 1, Math.trunc(f.y), 'sun');
        }
      }
    }
  }

  // 邦邦 (Sprites DRAWN.bunbun, from our game), breathing (the island mates' 8-frame rest), unit device pixels a cell.
  function drawBunbun(canvas, unit, now) {
    const w = Sprites.MINI.W * unit;
    const h = Sprites.MINI.H * unit;
    if (canvas.width !== w || canvas.height !== h) {
      canvas.width = w;
      canvas.height = h;
    }
    const g = canvas.getContext('2d');
    g.imageSmoothingEnabled = false;
    g.clearRect(0, 0, w, h);
    const frame = Math.floor(now / 160) % 8;
    Sprites.drawMiniAt(g, unit, 0, 0, 'bunbun', 'rest', frame, Sprites.colorsFor('bunbun'), 1, {});
    return frame;
  }

  root.Campfire = { paint, Campfire, drawBunbun };
})(typeof window !== 'undefined' ? window : globalThis);
