// Isometric room: a street-corner diorama of cut-away layers joined by stairs, with furniture
// drawn pixel by pixel in 2:1 isometric. Loaded by renderers (<script>, exposes window.Iso) and Node.
//
// World units: a floor tile is 16x16 units, z is height in the same units. Screen (fine pixels):
//   sx = x - y,  sy = (x + y) / 2 - z
// so a tile is a 32x16 diamond. Furniture art is drawn once against the back-right wall (y = 0),
// facing +y; mirroring the sprite left-to-right swaps x and y, which puts it on the left wall.
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory(require('./sprites'), require('./art'));
  else root.Iso = factory(root.Sprites, root.Art);
})(typeof self !== 'undefined' ? self : this, (Sprites, Art) => {
  const TU = 16; // world units per tile
  const WALL_H = 64; // the height wall patterns are painted for
  const SLAB = 8; // thickness of the ground plate
  const { shade } = Sprites;

  // ---- Colour steps -------------------------------------------------------------
  const cache = new Map();
  function rgb(c) {
    if (c[0] === '*') c = c.slice(1);
    let m = /^#([0-9a-f]{6})$/i.exec(c);
    if (m) return [parseInt(m[1].slice(0, 2), 16), parseInt(m[1].slice(2, 4), 16), parseInt(m[1].slice(4, 6), 16)];
    m = /^rgba?\(\s*([\d.]+)[,\s]+([\d.]+)[,\s]+([\d.]+)/i.exec(c);
    if (m) return [+m[1], +m[2], +m[3]];
    return [128, 128, 128];
  }
  // Translucent colours (glass, water) are 'rgba(...)'; everything else is opaque.
  const alphaOf = (c) => {
    const m = /^rgba\([^)]*,\s*([\d.]+)\s*\)$/i.exec(c);
    return m ? +m[1] : 1;
  };
  const hex = (r, g, b) => `#${[r, g, b].map((v) => Math.max(0, Math.min(255, Math.round(v))).toString(16).padStart(2, '0')).join('')}`;
  // Mix toward a tint: darker steps lean violet-blue, lighter steps lean warm.
  function step(c, k) {
    const key = `${c}|${k}`;
    if (cache.has(key)) return cache.get(key);
    const [r, g, b] = rgb(c);
    const out = k < 0
      ? hex(r * (1 + k) + 30 * -k * 0.25, g * (1 + k) + 20 * -k * 0.25, b * (1 + k) + 60 * -k * 0.25)
      : hex(r + (255 - r) * k + 10 * k, g + (255 - g) * k, b + (255 - b) * k * 0.7);
    cache.set(key, out);
    return out;
  }
  const lt = (c, k = 0.18) => step(c, k);
  const dk = (c, k = 0.22) => step(c, -k);

  // ---- Pixel canvas ---------------------------------------------------------------
  // A sprite is painted into a grid of colour strings, then edge-shaded and turned into a canvas.
  class Pix {
    constructor(w, h, ox, oy) {
      this.w = w;
      this.h = h;
      this.ox = ox;
      this.oy = oy;
      this.px = new Array(w * h).fill(null);
      this.glows = [];
    }

    p(x, y, z) {
      return [x - y + this.ox, (x + y) / 2 - z + this.oy];
    }

    // c is a colour, or a function of the colour already there (null leaves the pixel empty).
    set(x, y, c) {
      x = Math.floor(x);
      y = Math.floor(y);
      if (x < 0 || y < 0 || x >= this.w || y >= this.h) return;
      const i = y * this.w + x;
      if (typeof c === 'function') {
        if (!this.px[i]) return;
        c = c(this.px[i]);
      }
      // A translucent colour over something solid mixes into it.
      const a = alphaOf(c);
      const under = this.px[i];
      if (a < 1 && under && alphaOf(under) === 1) {
        const [r1, g1, b1] = rgb(under);
        const [r2, g2, b2] = rgb(c);
        c = hex(r1 + (r2 - r1) * a, g1 + (g2 - g1) * a, b1 + (b2 - b1) * a);
      }
      this.px[i] = c;
    }

    // Fill a convex polygon (screen points) by pixel centres.
    poly(pts, c) {
      let y0 = Infinity;
      let y1 = -Infinity;
      for (const [, y] of pts) { y0 = Math.min(y0, y); y1 = Math.max(y1, y); }
      for (let y = Math.floor(y0); y < Math.ceil(y1); y++) {
        const cy = y + 0.5;
        const xs = [];
        for (let i = 0; i < pts.length; i++) {
          const [ax, ay] = pts[i];
          const [bx, by] = pts[(i + 1) % pts.length];
          if ((ay <= cy && by > cy) || (by <= cy && ay > cy)) xs.push(ax + ((cy - ay) / (by - ay)) * (bx - ax));
        }
        xs.sort((a, b) => a - b);
        for (let i = 0; i + 1 < xs.length; i += 2) {
          for (let x = Math.ceil(xs[i] - 0.5); x < Math.ceil(xs[i + 1] - 0.5); x++) this.set(x, y, c);
        }
      }
    }

    // Rectangles on the three visible planes, in world units.
    left(x, z, w, h, c, y) { // plane y = const, facing the viewer's lower left
      this.poly([this.p(x, y, z), this.p(x + w, y, z), this.p(x + w, y, z + h), this.p(x, y, z + h)], c);
    }

    right(y, z, d, h, c, x) { // plane x = const, facing lower right; u runs toward the viewer's right (-y)
      this.poly([this.p(x, y, z), this.p(x, y - d, z), this.p(x, y - d, z + h), this.p(x, y, z + h)], c);
    }

    top(x, y, w, d, c, z) {
      this.poly([this.p(x, y, z), this.p(x + w, y, z), this.p(x + w, y + d, z), this.p(x, y + d, z)], c);
    }

    // A box with lit top, mid left face and dark right face; `c` is one colour or {t, l, r}.
    box(x, y, z, w, d, h, c, rim = true) {
      const col = typeof c === 'string' ? { t: lt(c, 0.16), l: c, r: dk(c, 0.32) } : c;
      this.right(y + d, z, d, h, col.r, x + w);
      this.left(x, z, w, h, col.l, y + d);
      this.top(x, y, w, d, col.t, z + h);
      if (rim) {
        this.left(x, z + h - 1, w, 1, lt(col.l, 0.16), y + d);
        this.right(y + d, z + h - 1, d, 1, lt(col.r, 0.1), x + w);
      }
    }

    disc(x, y, z, r, c) {
      const [cx, cy] = this.p(x, y, z);
      for (let py = Math.floor(cy - r); py <= Math.ceil(cy + r); py++) {
        for (let px = Math.floor(cx - r); px <= Math.ceil(cx + r); px++) {
          if ((px + 0.5 - cx) ** 2 + (py + 0.5 - cy) ** 2 <= r * r) this.set(px, py, c);
        }
      }
    }

    dot(x, y, z, c, w = 1, h = 1) {
      const [sx, sy] = this.p(x, y, z);
      for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) this.set(sx + i, sy + j, c);
    }

    // A light's bloom; a pool lies flat on the floor, twice as wide as it is deep.
    glow(x, y, z, r, c, pool = false) {
      const [sx, sy] = this.p(x, y, z);
      this.glows.push({ x: sx, y: sy, r, c, pool });
    }

    // What `draw` paints here marks pixels edge() leaves alone (where the picture carries on into
    // the next sprite) instead of colouring them.
    keepEdge(draw) {
      const px = this.px;
      this.px = this.keep || new Array(this.w * this.h).fill(null);
      draw();
      this.keep = this.px;
      this.px = px;
    }

    // Outer pixels take a deeper shade of their own colour: no black outlines.
    edge() {
      const { w, h, px, keep } = this;
      const out = px.slice();
      for (let y = 0; y < h; y++) {
        for (let x = 0; x < w; x++) {
          const c = px[y * w + x];
          // Lit pixels ('*') stay lit: a one-pixel beacon or bulb is all edge.
          if (!c || c[0] === '*' || alphaOf(c) < 1 || keep?.[y * w + x]) continue;
          const empty = (dx, dy) => {
            const nx = x + dx;
            const ny = y + dy;
            return nx < 0 || ny < 0 || nx >= w || ny >= h || !px[ny * w + nx];
          };
          if (empty(-1, 0) || empty(1, 0) || empty(0, -1) || empty(0, 1)) out[y * w + x] = shade(c);
        }
      }
      this.px = out;
    }

    canvas(flip = false) {
      const c = makeCanvas(this.w, this.h);
      const g = c.getContext('2d');
      const img = g.createImageData(this.w, this.h);
      for (let y = 0; y < this.h; y++) {
        for (let x = 0; x < this.w; x++) {
          const col = this.px[y * this.w + (flip ? this.w - 1 - x : x)];
          if (!col) continue;
          const [r, gg, b] = rgb(col);
          const i = (y * this.w + x) * 4;
          img.data[i] = r; img.data[i + 1] = gg; img.data[i + 2] = b; img.data[i + 3] = Math.round(alphaOf(col) * 255);
        }
      }
      g.putImageData(img, 0, 0);
      return c;
    }
  }
  const makeCanvas = (w, h) => {
    if (typeof OffscreenCanvas !== 'undefined') return new OffscreenCanvas(w, h);
    const c = document.createElement('canvas');
    c.width = w;
    c.height = h;
    return c;
  };

  // ---- Palettes ---------------------------------------------------------------------

  // Floors: the colour of each, for the edge of a slab and the editor's swatches; the tiles
  // themselves are pictures in src/art (floorTile).
  const FLOORS = {
    wood: { base: '#8a5a38' },
    tile: { base: '#d9d2c4' },
    carpet: { base: '#5a6fa8' },
    stone: { base: '#77737a' },
    marble: { base: '#e8e4ec' },
    cyber: { base: '#262b40' },
    neon: { base: '#2a1f3d' },
    terra: { base: '#b35f3c' },
    magic: { base: '#3e2f63' },
    plank: { base: '#b07a4a' },
    sand: { base: '#e8d29a' },
    grass: { base: '#5f9a4e' },
    checker: { base: '#e8e2d6' },
    tatami: { base: '#d4ca96' },
    arcade: { base: '#262b4c' },
    boardwalk: { base: '#d8d0c0' },
    deck: { base: '#6a7284' },
    asphalt: { base: '#2e2e36' },
    parquet: { base: '#b88a5a' },
  };

  // Walls: base, trim and cap colours (glass walls are see-through); the pattern on each is a
  // picture in src/art (wallPattern).
  const WALLS = {
    synth: { base: '#2a1d3f', trim: '#140e22' },
    plum: { base: '#7a3442', trim: '#4e1f2b' },
    cream: { base: '#e8d9bd', trim: '#a5825a' },
    brick: { base: '#a14b38', trim: '#5c2a1f' },
    navy: { base: '#2f3e66', trim: '#1b2440' },
    mint: { base: '#a8e0cf', trim: '#5f9c8c' },
    wood: { base: '#8a5a36', trim: '#5c3a22', cap: '#4a2e1a' },
    bamboo: { base: '#cfae6e', trim: '#8a6a3a', cap: '#7a5a30' },
    log: { base: '#8f5e38', trim: '#5c3a22', cap: '#4a2e1a' },
    stone: { base: '#6f6c78', trim: '#4c4a55' },
    glass: { base: 'rgba(170,230,215,0.22)', trim: '#4f7a52', cap: '#5f8f5f', glass: true },
    cyber: { base: '#161b30', trim: '#0b0e1a' },
    trellis: { base: '#dde4d0', trim: '#7a8466', cap: '#5f6a4e' },
    shoji: { base: '#f2ecdc', trim: '#6e4c30', cap: '#5a3c24' },
    slats: { base: '#3a3634', trim: '#22201e', cap: '#1a1816' },
    pine: { base: '#d2ac80', trim: '#8a5e3a', cap: '#6a4628' },
    hull: { base: '#4a5470', trim: '#2e3448', cap: '#262b3c' },
  };

  // ---- Furniture ------------------------------------------------------------------
  // Footprint w x d tiles, h units tall, facing +y; its pictures are in src/art (see Art).
  // stations: tiles in front (dx, dy) where a character works; sit: offset once seated there.
  const front = (w, d) => Array.from({ length: w }, (_, i) => ({ dx: i, dy: d }));
  const OBJECTS = {
    desk: { anim: true, w: 2, d: 1, h: 40, station: 'code', stations: front(2, 1) },
    server: { anim: true, w: 1, d: 1, h: 46, station: 'terminal', stations: front(1, 1) },
    bookshelf: { w: 2, d: 1, h: 52, station: 'read', stations: front(2, 1) },
    globe: { anim: true, w: 1, d: 1, h: 30, station: 'web', stations: front(1, 1) },
    table: { w: 2, d: 2, h: 20, station: 'meeting', stations: [{ dx: -1, dy: 0 }, { dx: -1, dy: 1 }, { dx: 2, dy: 0 }, { dx: 2, dy: 1 }, { dx: 0, dy: 2 }, { dx: 1, dy: 2 }] },
    bell: { anim: true, w: 2, d: 1, h: 26, station: 'wait', stations: front(2, 1) },
    sofa: { w: 2, d: 1, h: 24, station: 'rest', stations: front(2, 1), sit: [0, -8, 6] },
    bed: { w: 3, d: 2, h: 26, station: 'rest', stations: front(3, 2), sit: [0, -12, 10] },
    coffee: { anim: true, w: 1, d: 1, h: 34, station: 'coffee', stations: front(1, 1) },
    vending: { anim: true, w: 1, d: 1, h: 48, station: 'coffee', stations: front(1, 1) },
    plant: { w: 1, d: 1, h: 34 },
    lamp: { w: 1, d: 1, h: 46 },
    rug: { w: 2, d: 2, h: 1, flat: true },
    easel: { anim: true, w: 1, d: 1, h: 40, station: 'art', stations: front(1, 1) },
    arcade: { anim: true, w: 1, d: 1, h: 44, station: 'game', stations: front(1, 1) },
    tv: { anim: true, w: 2, d: 1, h: 34, station: 'game', stations: front(2, 1) },
    piano: { w: 2, d: 1, h: 34, station: 'music', stations: front(2, 1) },
    aquarium: { anim: true, w: 2, d: 1, h: 38 },
    trophy: { w: 1, d: 1, h: 40 },
    fireplace: { anim: true, w: 2, d: 1, h: 40 },
    catbed: { anim: true, w: 1, d: 1, h: 14 },
    boxes: { w: 1, d: 1, h: 24 },
    workstation: { anim: true, w: 2, d: 1, h: 46, station: 'code', stations: front(2, 1) },
    holo: { anim: true, w: 1, d: 1, h: 40, station: 'web', stations: front(1, 1) },
    bin: { w: 1, d: 1, h: 20 },
    streetlamp: { w: 1, d: 1, h: 76 },
    telescope: { anim: true, w: 1, d: 1, h: 34, station: 'web', stations: [{ dx: 0, dy: 1 }] },
    tree: { w: 1, d: 1, h: 84, plant: true },
    bush: { w: 1, d: 1, h: 22, plant: true },
    // Trees and greenery to plant anywhere, the same ones as the scenery behind.
    pine: { w: 1, d: 1, h: 92, plant: true },
    birch: { w: 1, d: 1, h: 80, plant: true },
    maple: { w: 1, d: 1, h: 78, plant: true },
    sakura: { w: 1, d: 1, h: 78, plant: true },
    bamboo: { w: 1, d: 1, h: 88, plant: true },
    jungle: { w: 1, d: 1, h: 30, plant: true },
    rock: { w: 1, d: 1, h: 20, plant: true },
    lilypad: { w: 1, d: 1, h: 4, flat: true, onWater: true },
    boat: { w: 2, d: 1, h: 14, onWater: true },
    cauldron: { anim: true, w: 1, d: 1, h: 26, station: 'art', stations: front(1, 1) },
    planter: { w: 2, d: 1, h: 26 },
    crate: { w: 1, d: 1, h: 20 },
    barrel: { w: 1, d: 1, h: 20 },
    chair: { w: 1, d: 1, h: 22 },
    stool: { w: 1, d: 1, h: 16 },
    signboard: { w: 1, d: 1, h: 24 },
    watertank: { w: 1, d: 1, h: 46 },
    antenna: { anim: true, w: 1, d: 1, h: 56 },
    books: { w: 1, d: 1, h: 14 },
    palm: { w: 1, d: 1, h: 96, plant: true },
    umbrella: { w: 1, d: 1, h: 46 },
    lounger: { w: 1, d: 1, h: 18, station: 'rest', stations: front(1, 1) },
    surfboard: { w: 1, d: 1, h: 40 },
    tiki: { anim: true, w: 1, d: 1, h: 46 },
    campfire: { anim: true, w: 1, d: 1, h: 26 },
    logpile: { w: 1, d: 1, h: 16 },
    mushroom: { w: 1, d: 1, h: 14, plant: true },
    lantern: { anim: true, w: 1, d: 1, h: 46 },
    waterfall: { anim: true, w: 1, d: 1, h: 52, onWater: true },
    // ---- Home comforts: somewhere to flop, to talk, to write and to play music.
    beanbag: { w: 1, d: 1, h: 16, station: 'rest', stations: front(1, 1), sit: [0, -9, 5] },
    armchair: { w: 1, d: 1, h: 24, station: 'rest', stations: front(1, 1), sit: [0, -7, 6] },
    // A low table under a quilt with oranges on top: where everyone sits and talks.
    kotatsu: { w: 2, d: 2, h: 18, station: 'chat', stations: [{ dx: -1, dy: 0 }, { dx: -1, dy: 1 }, { dx: 2, dy: 0 }, { dx: 2, dy: 1 }, { dx: 0, dy: 2 }, { dx: 1, dy: 2 }] },
    nightstand: { w: 1, d: 1, h: 26 },
    wardrobe: { w: 2, d: 1, h: 58 },
    dresser: { w: 2, d: 1, h: 34 },
    // A writing desk with a typewriter: where diaries and documents get written.
    writingdesk: { anim: true, w: 2, d: 1, h: 34, station: 'write', stations: front(2, 1) },
    turntable: { anim: true, w: 1, d: 1, h: 30, station: 'music', stations: front(1, 1) },
    // An acoustic guitar leaning on its stand.
    guitar: { w: 1, d: 1, h: 42, station: 'music', stations: front(1, 1) },
    fan: { anim: true, w: 1, d: 1, h: 36 },
    lavalamp: { anim: true, w: 1, d: 1, h: 26 },
    candles: { anim: true, w: 1, d: 1, h: 20 },
    plush: { w: 1, d: 1, h: 20 },
    // A kitchen counter: sink, stove and kettle. Residents come to make tea.
    kitchen: { anim: true, w: 2, d: 1, h: 32, station: 'coffee', stations: front(2, 1) },
    waterdispenser: { anim: true, w: 1, d: 1, h: 46, station: 'coffee', stations: front(1, 1) },
    // ---- Garden and yard.
    bench: { w: 2, d: 1, h: 24, station: 'rest', stations: front(2, 1), sit: [0, -7, 5] },
    mailbox: { w: 1, d: 1, h: 32 },
    fence: { w: 1, d: 1, h: 20 },
    swing: { anim: true, w: 2, d: 1, h: 46, station: 'rest', stations: front(2, 1), sit: [0, -12, 8] },
    fountain: { anim: true, w: 2, d: 2, h: 40 },
    well: { w: 1, d: 1, h: 44 },
    birdhouse: { anim: true, w: 1, d: 1, h: 46 },
    snowman: { w: 1, d: 1, h: 36 },
    gnome: { w: 1, d: 1, h: 24 },
    flowerbed: { w: 1, d: 1, h: 14, plant: true },
    sunflower: { w: 1, d: 1, h: 42, plant: true },
    cactus: { w: 1, d: 1, h: 34, plant: true },
    hedge: { w: 1, d: 1, h: 20, plant: true },
    // Pumpkins; after dark the big one turns into a lantern.
    pumpkin: { w: 1, d: 1, h: 16, plant: true },
    // Wall-mounted: mount height z, on the wall plane y = 0; `top` is the top of the picture.
    hangplant: { w: 1, d: 0, h: 60, top: 58, wall: true, z: 30 },
    walllamp: { anim: true, w: 1, d: 0, h: 50, top: 46, wall: true, z: 28 },
    meter: { w: 1, d: 0, h: 34, top: 30, wall: true, z: 10 },
    ivy: { w: 1, d: 0, h: 60, top: 56, wall: true, z: 0 },
    windowbox: { w: 1, d: 0, h: 36, top: 32, wall: true, z: 14 },
    banner: { w: 1, d: 0, h: 60, top: 56, wall: true, z: 24 },
    potions: { anim: true, w: 1, d: 0, h: 60, top: 58, wall: true, z: 30 },
    aircon: { anim: true, w: 1, d: 0, h: 80, top: 76, wall: true, z: 60 },
    fridge: { w: 2, d: 0, h: 60, top: 58, wall: true, z: 0 },
    shopdoor: { w: 1, d: 0, h: 40, top: 34, wall: true, z: 0 },
    sign: { w: 1, d: 0, h: 60, top: 54, wall: true, z: 40 },
    // Wall-mounted: mount height z, on the wall plane y = 0.
    screens: { w: 2, d: 0, h: 60, wall: true, z: 40 },
    pipes: { w: 2, d: 0, h: 64, wall: true, z: 6 },
    window: { w: 2, d: 0, h: 70, wall: true, z: 22 },
    clock: { w: 1, d: 0, h: 60, wall: true, z: 40 },
    poster: { w: 1, d: 0, h: 60, wall: true, z: 34 },
    whiteboard: { w: 2, d: 0, h: 60, wall: true, z: 30 },
    neon: { w: 2, d: 0, h: 60, wall: true, z: 36 },
    shelf: { w: 2, d: 0, h: 60, wall: true, z: 38 },
    // ---- More for the walls.
    painting: { w: 2, d: 0, h: 64, top: 58, wall: true, z: 34 },
    // Photos pegged on a line of twine, and a row taped under it.
    photowall: { w: 2, d: 0, h: 64, top: 58, wall: true, z: 30 },
    calendar: { w: 1, d: 0, h: 60, top: 54, wall: true, z: 34 },
    stringlights: { anim: true, w: 2, d: 0, h: 64, top: 60, wall: true, z: 48 },
    dartboard: { w: 1, d: 0, h: 60, top: 54, wall: true, z: 36 },
    corkboard: { w: 2, d: 0, h: 60, top: 54, wall: true, z: 32 },
    // ---- Christmas.
    xmastree: { anim: true, w: 1, d: 1, h: 64 },
    gifts: { w: 1, d: 1, h: 22 },
    stockings: { w: 2, d: 0, h: 64, top: 58, wall: true, z: 38 },
    wreath: { w: 1, d: 0, h: 64, top: 58, wall: true, z: 36 },
    candycane: { w: 1, d: 1, h: 30 },
    gingerbread: { w: 1, d: 1, h: 26 },
    // ---- New Year.
    balloons: { anim: true, w: 1, d: 1, h: 62 },
    champagne: { w: 1, d: 1, h: 50 },
    sparklers: { anim: true, w: 1, d: 1, h: 34 },
    countdown: { anim: true, w: 1, d: 1, h: 58 },
    discoball: { anim: true, w: 1, d: 0, h: 64, top: 63, wall: true, z: 40 },
    confetti: { anim: true, w: 1, d: 1, h: 42 },
    nybanner: { w: 2, d: 0, h: 64, top: 58, wall: true, z: 36 },
    djbooth: { anim: true, w: 2, d: 1, h: 30 },
    snacks: { w: 1, d: 1, h: 26 },
    photobooth: { w: 1, d: 1, h: 50 },
    starballoons: { anim: true, w: 1, d: 1, h: 60 },
    carpet: { w: 1, d: 2, h: 2, flat: true },
    velvetrope: { w: 1, d: 1, h: 24 },
    cake: { anim: true, w: 1, d: 1, h: 40 },
    glowsticks: { w: 1, d: 1, h: 26 },
    // ---- Christmas.
    sleigh: { w: 2, d: 1, h: 30 },
    nutcracker: { w: 1, d: 1, h: 50 },
    snowglobe: { anim: true, w: 1, d: 1, h: 30 },
    xmaslights: { anim: true, w: 2, d: 0, h: 64, top: 58, wall: true, z: 44 },
    poinsettia: { w: 1, d: 1, h: 26, plant: true },
    cookies: { w: 1, d: 1, h: 22 },
    mistletoe: { w: 1, d: 0, h: 64, top: 60, wall: true, z: 44 },
    reindeer: { w: 1, d: 1, h: 42 },
    bells: { w: 1, d: 0, h: 64, top: 56, wall: true, z: 40 },
    advent: { w: 1, d: 0, h: 64, top: 56, wall: true, z: 34 },
    // ---- Lunar New Year.
    lanterns: { w: 1, d: 0, h: 64, top: 61, wall: true, z: 34 },
    couplets: { w: 2, d: 0, h: 64, top: 60, wall: true, z: 28 },
    fu: { w: 1, d: 0, h: 64, top: 53, wall: true, z: 36 },
    firecrackers: { w: 1, d: 0, h: 64, top: 61, wall: true, z: 28 },
    kumquat: { w: 1, d: 1, h: 36, plant: true },
    plumblossom: { w: 1, d: 1, h: 42, plant: true },
    narcissus: { w: 1, d: 1, h: 26, plant: true },
    candybox: { w: 1, d: 1, h: 12 },
    redpackets: { w: 1, d: 1, h: 10 },
    liondance: { anim: true, w: 1, d: 1, h: 30 },
    palacelantern: { w: 1, d: 1, h: 48 },
    goldingots: { w: 1, d: 1, h: 14 },
    mahjong: { w: 1, d: 1, h: 22 },
    hotpot: { anim: true, w: 1, d: 1, h: 34 },
    gong: { w: 1, d: 1, h: 40 },
    tea: { w: 1, d: 1, h: 14 },
    mandarins: { w: 1, d: 1, h: 12 },
    // ---- Valentine's Day.
    heartballoons: { anim: true, w: 1, d: 1, h: 58 },
    roses: { w: 1, d: 1, h: 30 },
    chocolates: { w: 1, d: 1, h: 16 },
    rosearch: { w: 1, d: 1, h: 60 },
    loveseat: { w: 2, d: 1, h: 30 },
    candledinner: { anim: true, w: 1, d: 1, h: 30 },
    teddy: { w: 1, d: 1, h: 26 },
    heartgarland: { w: 2, d: 0, h: 64, top: 58, wall: true, z: 46 },
    cupid: { w: 1, d: 1, h: 48 },
    heartneon: { w: 1, d: 0, h: 64, top: 54, wall: true, z: 34 },
    rosepetals: { w: 1, d: 1, h: 1, flat: true },
    macarons: { w: 1, d: 1, h: 24 },
    lovelock: { w: 1, d: 1, h: 22 },
    musicbox: { anim: true, w: 1, d: 1, h: 26 },
    tulips: { w: 1, d: 1, h: 26, plant: true },
    lovebirds: { anim: true, w: 1, d: 1, h: 44 },
    // ---- Easter.
    eggbasket: { w: 1, d: 1, h: 22 },
    chicks: { anim: true, w: 1, d: 1, h: 10 },
    // The room's parcel (open: active) and the bug a mate fights: drawn by room.js, never sold.
    parcel: { w: 1, d: 1, h: 20 },
    ladybug: { anim: true, w: 1, d: 1, h: 8 },
    picnic: { w: 1, d: 1, h: 12 },
    bigegg: { w: 1, d: 1, h: 36 },
    bunnystatue: { w: 1, d: 1, h: 34 },
    eggtree: { w: 1, d: 1, h: 40, plant: true },
    hyacinth: { w: 1, d: 1, h: 22, plant: true },
    carrots: { w: 1, d: 1, h: 10 },
    eggcart: { w: 1, d: 1, h: 24 },
    nest: { w: 1, d: 1, h: 8 },
    paintkit: { w: 1, d: 1, h: 10 },
    burrow: { anim: true, w: 1, d: 1, h: 14 },
    springwreath: { w: 1, d: 0, h: 64, top: 58, wall: true, z: 36 },
    buntings: { w: 2, d: 0, h: 64, top: 60, wall: true, z: 48 },
    lamb: { w: 1, d: 1, h: 18 },
    carrotcake: { w: 1, d: 1, h: 16 },
    birdbath: { anim: true, w: 1, d: 1, h: 28 },
    // ---- Dragon Boat Festival.
    dragonboat: { w: 2, d: 1, h: 26, onWater: true },
    zongzi: { w: 1, d: 1, h: 10 },
    sachets: { w: 1, d: 0, h: 64, top: 58, wall: true, z: 38 },
    mugwort: { w: 1, d: 0, h: 64, top: 60, wall: true, z: 40 },
    boatdrum: { w: 1, d: 1, h: 30 },
    realgar: { w: 1, d: 1, h: 18 },
    eggstand: { w: 1, d: 1, h: 14 },
    zongzipot: { anim: true, w: 1, d: 1, h: 30 },
    dragonhead: { w: 1, d: 1, h: 40 },
    paddles: { w: 1, d: 1, h: 34 },
    raceflag: { anim: true, w: 1, d: 1, h: 48 },
    calamus: { w: 1, d: 1, h: 40, plant: true },
    threads: { w: 1, d: 0, h: 64, top: 56, wall: true, z: 40 },
    pavilion: { w: 2, d: 2, h: 60 },
    lotus: { w: 1, d: 1, h: 10, onWater: true },
    paperfan: { w: 1, d: 0, h: 64, top: 56, wall: true, z: 36 },
    koi: { anim: true, w: 1, d: 1, h: 4, onWater: true, flat: true },
    // ---- Summer Festival.
    goldfish: { anim: true, w: 1, d: 1, h: 12 },
    windchime: { anim: true, w: 1, d: 0, h: 64, top: 60, wall: true, z: 42 },
    watermelon: { w: 1, d: 1, h: 12 },
    floatring: { anim: true, w: 1, d: 1, h: 8, onWater: true },
    yatai: { w: 2, d: 1, h: 52 },
    paperlanterns: { w: 2, d: 0, h: 64, top: 60, wall: true, z: 44 },
    shavedice: { w: 1, d: 1, h: 20 },
    yoyoballoons: { w: 1, d: 1, h: 12 },
    taikodrum: { w: 1, d: 1, h: 28 },
    ringtoss: { w: 1, d: 1, h: 14 },
    cottoncandy: { w: 1, d: 1, h: 30 },
    uchiwa: { w: 1, d: 0, h: 64, top: 56, wall: true, z: 36 },
    katori: { anim: true, w: 1, d: 1, h: 16 },
    pool: { w: 1, d: 1, h: 8 },
    morningglory: { w: 1, d: 1, h: 36, plant: true },
    ramune: { w: 1, d: 1, h: 16 },
    // ---- Mid-Autumn Festival.
    mooncakes: { w: 1, d: 1, h: 12 },
    pomelos: { w: 1, d: 1, h: 14 },
    rabbitlantern: { w: 1, d: 1, h: 26 },
    bbqgrill: { anim: true, w: 1, d: 1, h: 26 },
    moonrabbit: { anim: true, w: 1, d: 1, h: 18 },
    osmanthus: { w: 1, d: 1, h: 36, plant: true },
    moongate: { w: 2, d: 1, h: 48 },
    moonviewing: { w: 1, d: 1, h: 30 },
    lanternpole: { w: 1, d: 1, h: 56 },
    starfruitlantern: { w: 1, d: 1, h: 30 },
    riverlanterns: { w: 1, d: 1, h: 8, onWater: true },
    cloudscreen: { w: 1, d: 1, h: 22 },
    grillskewers: { w: 1, d: 1, h: 8 },
    riddles: { w: 2, d: 0, h: 64, top: 58, wall: true, z: 40 },
    mooncakebox: { w: 1, d: 1, h: 10 },
    skylantern: { anim: true, w: 1, d: 1, h: 52 },
    moonlamp: { w: 1, d: 1, h: 22 },
    // ---- Halloween.
    gravestone: { w: 1, d: 1, h: 26 },
    cobweb: { anim: true, w: 1, d: 0, h: 64, top: 62, wall: true, z: 40 },
    ghost: { anim: true, w: 1, d: 1, h: 30 },
    candybowl: { w: 1, d: 1, h: 14 },
    jackolanterns: { w: 1, d: 1, h: 30 },
    skeleton: { w: 1, d: 1, h: 30 },
    coffin: { w: 1, d: 1, h: 40 },
    scarecrow: { w: 1, d: 1, h: 46 },
    hauntedtree: { w: 1, d: 1, h: 60 },
    skullcandles: { anim: true, w: 1, d: 1, h: 22 },
    broom: { w: 1, d: 1, h: 40 },
    blackcat: { anim: true, w: 1, d: 1, h: 18 },
    crystalball: { anim: true, w: 1, d: 1, h: 22 },
    batgarland: { w: 2, d: 0, h: 64, top: 58, wall: true, z: 46 },
    // Lv11 咖啡廳 (the café)
    espressobar: { anim: true, w: 2, d: 1, h: 44, station: 'coffee', stations: front(2, 1) },
    grinder: { w: 1, d: 1, h: 36 },
    menuboard: { w: 2, d: 0, h: 60, top: 54, wall: true, z: 28 },
    pastrycase: { anim: true, w: 1, d: 1, h: 40 },
    cafetable: { w: 1, d: 1, h: 24 },
    beansacks: { w: 1, d: 1, h: 22 },
    mugshelf: { w: 1, d: 0, h: 56, top: 52, wall: true, z: 30 },
    cafesign: { w: 1, d: 1, h: 30 },
    pourover: { w: 1, d: 1, h: 30 },
    // Lv12 溫室花園 (the greenhouse)
    plantwall: { w: 2, d: 0, h: 62, top: 58, wall: true, z: 24 },
    wateringcan: { w: 1, d: 1, h: 18 },
    pottingbench: { w: 2, d: 1, h: 42 },
    monstera: { w: 1, d: 1, h: 50, plant: true },
    orchids: { w: 1, d: 1, h: 36, plant: true },
    seedlings: { w: 1, d: 1, h: 12 },
    terrarium: { w: 1, d: 1, h: 26 },
    tomatoes: { w: 1, d: 1, h: 42, plant: true },
    flowercart: { w: 1, d: 1, h: 34 },
    fernstand: { w: 1, d: 1, h: 40, plant: true },
    succulents: { w: 1, d: 1, h: 16, plant: true },
    lemontree: { w: 1, d: 1, h: 52, plant: true },
    birdofparadise: { w: 1, d: 1, h: 54, plant: true },
    herbbox: { w: 1, d: 1, h: 24, plant: true },
    // Lv13 和風 (Japanese room)
    chabudai: { w: 1, d: 1, h: 16, station: 'chat', stations: front(1, 1) },
    bonsai: { w: 1, d: 1, h: 32, plant: true },
    andon: { w: 1, d: 1, h: 34 },
    kakejiku: { w: 1, d: 0, h: 64, top: 60, wall: true, z: 20 },
    toro: { w: 1, d: 1, h: 42 },
    tsukubai: { anim: true, w: 1, d: 1, h: 24 },
    noren: { w: 2, d: 0, h: 56, top: 54, wall: true, z: 22 },
    daruma: { w: 1, d: 1, h: 18 },
    futon: { w: 1, d: 2, h: 12 },
    // Lv14 復古電玩 (retro games)
    crtdesk: { anim: true, w: 1, d: 1, h: 40, station: 'game', stations: front(1, 1) },
    pinball: { anim: true, w: 1, d: 2, h: 46 },
    cartshelf: { w: 1, d: 1, h: 46 },
    clawmachine: { anim: true, w: 1, d: 1, h: 60 },
    handhelds: { w: 1, d: 1, h: 30 },
    joysticklamp: { w: 1, d: 1, h: 30 },
    pixelposter: { w: 1, d: 0, h: 62, top: 58, wall: true, z: 26 },
    airhockey: { anim: true, w: 2, d: 1, h: 22 },
    retropc: { anim: true, w: 1, d: 1, h: 40 },
    // Lv15 樂團 (the band)
    drumkit: { anim: true, w: 2, d: 1, h: 40, station: 'music', stations: front(2, 1) },
    electricguitar: { w: 1, d: 1, h: 34 },
    synthkeys: { anim: true, w: 2, d: 1, h: 28, station: 'music', stations: front(2, 1) },
    vinylwall: { w: 2, d: 0, h: 60, top: 56, wall: true, z: 24 },
    vocalmic: { w: 1, d: 1, h: 46 },
    speakerstack: { anim: true, w: 1, d: 1, h: 58 },
    stagelight: { w: 1, d: 1, h: 58 },
    gigposter: { w: 1, d: 0, h: 62, top: 58, wall: true, z: 26 },
    cajon: { w: 1, d: 1, h: 20 },
    // Lv16 海邊度假 (beach holiday)
    hammock: { anim: true, w: 2, d: 1, h: 30, station: 'rest', stations: front(2, 1) },
    sandcastle: { w: 1, d: 1, h: 26 },
    lifebuoy: { w: 1, d: 0, h: 48, top: 44, wall: true, z: 28 },
    cooler: { w: 1, d: 1, h: 18 },
    juicecart: { w: 2, d: 1, h: 46, station: 'coffee', stations: front(2, 1) },
    beachtoys: { w: 1, d: 1, h: 14 },
    driftwoodtable: { w: 1, d: 1, h: 24 },
    footshower: { anim: true, w: 1, d: 1, h: 44 },
    seawindow: { anim: true, w: 1, d: 0, h: 58, top: 54, wall: true, z: 22 },
    // Lv17 森林小屋 (forest cabin)
    woodstove: { anim: true, w: 1, d: 1, h: 58 },
    rockingchair: { w: 1, d: 1, h: 30, station: 'rest', stations: front(1, 1) },
    wallcanoe: { w: 2, d: 0, h: 48, top: 44, wall: true, z: 29 },
    jamshelf: { w: 1, d: 1, h: 46 },
    stumptable: { w: 1, d: 1, h: 18 },
    toadstoollamp: { w: 1, d: 1, h: 26 },
    cabinbed: { w: 1, d: 2, h: 22 },
    fishinggear: { w: 1, d: 1, h: 50 },
    choppingblock: { w: 1, d: 1, h: 26 },
    // Lv18 科幻太空 (space station)
    navconsole: { anim: true, w: 2, d: 1, h: 38, station: 'code', stations: front(2, 1) },
    cryopod: { anim: true, w: 1, d: 1, h: 58 },
    rocketmodel: { w: 1, d: 1, h: 58 },
    spacesuit: { w: 1, d: 1, h: 54 },
    porthole: { anim: true, w: 2, d: 0, h: 52, top: 48, wall: true, z: 24 },
    robotpal: { anim: true, w: 1, d: 1, h: 30 },
    plasmalamp: { anim: true, w: 1, d: 1, h: 26 },
    hydroponics: { w: 1, d: 1, h: 52 },
    meteorite: { anim: true, w: 1, d: 1, h: 30 },
    // Lv19 賽博龐克 (cyberpunk)
    hackerdesk: { anim: true, w: 2, d: 1, h: 40, station: 'code', stations: front(2, 1) },
    cyberbike: { anim: true, w: 2, d: 1, h: 30 },
    holokoi: { anim: true, w: 1, d: 1, h: 44 },
    rainwindow: { anim: true, w: 2, d: 0, h: 56, top: 52, wall: true, z: 22 },
    graffiti: { w: 2, d: 0, h: 44, top: 40, wall: true, z: 8 },
    fusebox: { anim: true, w: 1, d: 0, h: 48, top: 44, wall: true, z: 0 },
    drone: { anim: true, w: 1, d: 1, h: 26 },
    fiberplant: { anim: true, w: 1, d: 1, h: 34 },
    steamvent: { anim: true, w: 1, d: 1, h: 34 },
    // Lv20 王者殿堂 (hall of kings, a prize stop)
    throne: { anim: true, w: 1, d: 1, h: 48, station: 'rest', stations: front(1, 1), sit: [0, -11, 6] },
    // Lv21 傳說巨龍 (the dragon, a prize stop)
    sleepydragon: { anim: true, w: 2, d: 1, h: 34 },
    // Lv22 星空天文台 (the observatory, a prize stop)
    observatory: { anim: true, w: 2, d: 2, h: 48 },
    // Lv9 收藏 (a collector's things), filled out
    shipbottle: { w: 1, d: 1, h: 16 },
    dinofossil: { w: 2, d: 1, h: 40 },
    mineralcase: { anim: true, w: 1, d: 1, h: 40 },
    figureshelf: { w: 1, d: 1, h: 44 },
    stampwall: { w: 1, d: 0, h: 48, top: 44, wall: true, z: 22 },
    capsuletoy: { anim: true, w: 1, d: 1, h: 30 },
    cameracase: { w: 1, d: 1, h: 38 },
    // Lv10 傳說角色 (the legend's statue)
    commanderstatue: { w: 1, d: 1, h: 40 },
  };

  // Which shelf of the editor a piece is kept on: plants, things on the wall, things for outside
  // (the yard, the street, the beach, the water), or furniture for indoors.
  const YARD = new Set(['rock', 'streetlamp', 'telescope', 'planter', 'crate', 'barrel', 'signboard', 'watertank', 'antenna', 'bin',
    'umbrella', 'lounger', 'surfboard', 'tiki', 'campfire', 'logpile', 'lantern', 'bench', 'mailbox', 'fence', 'swing',
    'fountain', 'well', 'birdhouse', 'snowman', 'gnome', 'candycane', 'sleigh', 'rosearch', 'cupid', 'lovelock', 'bigegg', 'bunnystatue', 'carrots', 'eggcart', 'burrow', 'birdbath', 'dragonhead', 'paddles', 'raceflag', 'pavilion', 'bbqgrill', 'moongate', 'gravestone', 'scarecrow', 'hauntedtree', 'cafesign', 'wateringcan', 'flowercart', 'toro', 'tsukubai', 'sandcastle', 'cooler', 'beachtoys', 'footshower', 'choppingblock', 'steamvent']);
  // Anything that lights up gets its own shelf, wherever it stands or hangs.
  const LIGHTS = new Set(['lamp', 'lavalamp', 'candles', 'walllamp', 'stringlights', 'neon', 'streetlamp', 'lantern', 'tiki', 'sparklers', 'discoball', 'djbooth', 'glowsticks', 'xmaslights', 'reindeer', 'lanterns', 'palacelantern', 'candledinner', 'heartneon', 'yatai', 'paperlanterns', 'rabbitlantern', 'lanternpole', 'starfruitlantern', 'riverlanterns', 'skylantern', 'moonlamp', 'jackolanterns', 'skullcandles', 'crystalball', 'andon', 'toro', 'joysticklamp', 'stagelight', 'toadstoollamp', 'plasmalamp', 'holokoi', 'fiberplant', 'mineralcase']);
  function shelfOf(type) {
    const def = OBJECTS[type];
    if (!def) return null;
    return LIGHTS.has(type) ? 'lights' : YARD.has(type) ? 'yard' : def.plant || type === 'plant' ? 'plants' : def.wall ? 'hang' : def.onWater ? 'yard' : 'furniture';
  }

  // ---- Room model -----------------------------------------------------------------
  // The room is built, not drawn: the player decides the shape and the engine dresses it.
  //   zones: what each layer is - height z, materials, and how it is finished:
  //     kind 'room' grows walls on its back edges, 'outdoor' and 'street' stay open;
  //     thin: a floor on joists over the space below (else a solid brick base to the ground);
  //     rails: railing on open edges; lights: fairy lights on them;
  //   tiles: [x, y, zone] - one per floor tile.
  //   flights: stairs between zones, bottom step first.
  // From these the engine derives everything else (see derive): rects to draw, walls on back
  // edges, brick facades where a floor steps down (wall items can hang on them), railings and
  // shadows. Walls: [plane, at, from, to, height, facade?] - plane 'y' runs along x at y = at
  // (face toward +y), plane 'x' runs along y at x = at (face toward +x).
  const STEP_Z = 32; // heights come in steps of half a storey

  // Blueprints: finished little worlds to start from, like showrooms - shape, materials and
  // furniture - for anyone who would rather move in than build. Zones are given as rects;
  // objects as [zone, type, x, y, flip].
  const BLUEPRINTS = {
    shop: {
      name: '街角小店',
      desc: '墊高一層的磚造小店，樓下是街道，上面有露台、閣樓和屋頂花園',
      zones: [
        { name: '街道', z: 0, kind: 'street', wall: 'brick', floor: 'stone', rects: [[2, 6, 5, 2], [0, 8, 7, 1]] },
        { name: '樓梯平台', z: 32, kind: 'outdoor', wall: 'brick', floor: 'stone', rects: [[0, 6, 2, 2]] },
        { name: '店內', z: 64, kind: 'room', wall: 'brick', floor: 'terra', rects: [[0, 0, 2, 3], [2, 0, 5, 6], [7, 1, 2, 3]] },
        { name: '露台', z: 128, kind: 'outdoor', rails: true, lights: true, wall: 'navy', floor: 'stone', rects: [[0, 3, 2, 3]] },
        { name: '閣樓', z: 128, kind: 'room', thin: true, rails: true, wall: 'cream', floor: 'wood', rects: [[2, 0, 5, 3], [2, 3, 1, 1]] },
        { name: '屋頂花園', z: 192, kind: 'outdoor', thin: true, rails: true, lights: true, wall: 'navy', floor: 'grass', rects: [[3, 0, 3, 2]] },
      ],
      flights: [
        // The front stairs switch back: up from the street to the landing, then on into the shop.
        { from: 0, to: 1, style: 'solid', cells: [[3, 7], [2, 7]], bottom: [4, 7], top: [1, 7] },
        { from: 1, to: 2, style: 'solid', cells: [[2, 6], [3, 6]], bottom: [1, 6], top: [3, 5] },
        // Inside, up the back-left corner onto the terrace.
        { from: 2, to: 3, style: 'open', cells: [[1, 0], [1, 1], [1, 2]], bottom: [2, 0], top: [1, 3] },
        // From the loft up its right side to the garden.
        { from: 4, to: 5, style: 'open', cells: [[6, 2], [6, 1], [6, 0]], bottom: [5, 2], top: [5, 0] },
      ],
      door: [6, 7],
      objects: [
        [0, 'signboard', 3, 8], [0, 'crate', 2, 8], [2, 'stool', 6, 5], [4, 'walllamp', 2, 2, true], [5, 'antenna', 5, 1],
        // Street: a little shop under the big one, two vending machines, a lamp and the bins.
        [0, 'shopdoor', 6, 6], [0, 'sign', 6, 6], [0, 'vending', 4, 6], [0, 'vending', 5, 6],
        [0, 'streetlamp', 6, 8], [0, 'bin', 0, 8], [0, 'plant', 1, 8],
        // Landing: a plant where the stairs turn, the neon sign and an aircon on the block.
        [1, 'plant', 0, 6], [1, 'neon', 0, 6], [1, 'aircon', 1, 6],
        // Shop: workbench along the back, the glowing fridge on the block, counter in the middle.
        [2, 'workstation', 3, 0], [2, 'coffee', 5, 0], [2, 'server', 6, 0], [2, 'screens', 3, 0], [2, 'window', 5, 0],
        [2, 'clock', 2, 0], [2, 'fridge', 2, 4, true], [2, 'poster', 2, 3, true], [2, 'holo', 2, 2], [2, 'bell', 3, 4],
        [2, 'table', 5, 3], [2, 'bookshelf', 7, 1], [2, 'plant', 8, 3], [2, 'plant', 0, 0], [2, 'boxes', 0, 1],
        [2, 'lamp', 0, 2], [2, 'shelf', 0, 0, true],
        // Terrace: a sofa under the sky. Loft: a bed under the garden. Garden: a telescope.
        [3, 'chair', 0, 4], [3, 'plant', 0, 3], [3, 'planter', 0, 5],
        [4, 'bed', 3, 0], [4, 'lamp', 2, 0], [4, 'poster', 2, 1, true], [4, 'window', 3, 0], [4, 'neon', 5, 0],
        // The garden is full, so the telescope turns to face the top of the stairs, the one free tile.
        [5, 'telescope', 4, 0, true], [5, 'plant', 3, 0], [5, 'plant', 4, 1], [5, 'catbed', 3, 1],
      ],
    },
    cyber: {
      name: '賽博公寓',
      desc: '霓虹街道上方的公寓，附發光陽台、頂樓、加蓋小房和後巷',
      zones: [
        { name: '街道', z: 0, kind: 'street', wall: 'navy', floor: 'stone', rects: [[0, 5, 8, 3]] },
        { name: '公寓', z: 64, kind: 'room', wall: 'cyber', floor: 'cyber', rects: [[0, 0, 6, 5]] },
        { name: '陽台', z: 64, kind: 'outdoor', rails: true, lights: true, wall: 'synth', floor: 'neon', rects: [[6, 1, 2, 4]] },
        { name: '頂樓', z: 128, kind: 'outdoor', thin: true, rails: true, lights: true, wall: 'synth', floor: 'neon', rects: [[0, 0, 3, 2]] },
        { name: '加蓋小房', z: 128, kind: 'room', thin: true, rails: true, wall: 'synth', floor: 'carpet', rects: [[3, 0, 3, 2]] },
        { name: '後巷', z: 0, kind: 'street', wall: 'navy', floor: 'stone', rects: [[8, 0, 2, 8]] },
      ],
      flights: [
        { from: 0, to: 2, style: 'solid', cells: [[6, 6], [6, 5]], bottom: [6, 7], top: [6, 4] },
        { from: 1, to: 4, style: 'open', cells: [[3, 3], [3, 2]], bottom: [3, 4], top: [3, 1] },
      ],
      door: [1, 7],
      objects: [
        [0, 'meter', 1, 5], [0, 'walllamp', 2, 5], [3, 'watertank', 2, 0], [5, 'barrel', 9, 7], [5, 'crate', 8, 7],
        [0, 'vending', 0, 5], [0, 'shopdoor', 3, 5], [0, 'sign', 3, 5], [0, 'neon', 4, 5], [0, 'streetlamp', 7, 5], [0, 'bin', 5, 5],
        [1, 'workstation', 3, 0], [1, 'server', 5, 0], [1, 'screens', 3, 0], [1, 'bed', 0, 0, true], [1, 'tv', 0, 3, true],
        [1, 'arcade', 5, 2], [1, 'neon', 0, 1, true], [1, 'window', 1, 0], [1, 'poster', 0, 3, true],
        [2, 'bell', 6, 1], [2, 'holo', 7, 3], [2, 'plant', 7, 2],
        [3, 'table', 0, 0],
        [4, 'bookshelf', 3, 0], [4, 'aquarium', 5, 0, true], [4, 'neon', 3, 0],
        [5, 'vending', 8, 0], [5, 'arcade', 9, 0], [5, 'boxes', 8, 3], [5, 'bin', 9, 6], [5, 'streetlamp', 9, 5],
      ],
    },
    lake: {
      name: '湖畔溫室',
      desc: '湖面上的高腳木平台，兩間玻璃溫室種滿植物，還有釣魚碼頭和屋頂露台',
      zones: [
        { name: '湖', z: 0, kind: 'water', depth: 40, wall: 'brick', floor: 'stone', rects: [[0, 0, 9, 9]] },
        { name: '下層平台', z: 24, kind: 'outdoor', thin: true, base: 'stilts', rails: true, wall: 'wood', floor: 'plank', rects: [[2, 5, 4, 3]] },
        { name: '木平台', z: 48, kind: 'outdoor', thin: true, base: 'stilts', rails: true, wall: 'wood', floor: 'plank', rects: [[3, 0, 3, 3], [0, 3, 6, 2]] },
        { name: '溫室', z: 48, kind: 'room', thin: true, base: 'stilts', wall: 'glass', floor: 'plank', rects: [[0, 0, 3, 3]] },
        { name: '側翼溫室', z: 48, kind: 'room', thin: true, base: 'stilts', wall: 'glass', floor: 'plank', rects: [[6, 0, 3, 3]] },
        { name: '釣魚碼頭', z: 24, kind: 'outdoor', thin: true, base: 'stilts', rails: true, lights: true, wall: 'wood', floor: 'plank', rects: [[6, 3, 3, 4]] },
        { name: '屋頂露台', z: 112, kind: 'outdoor', thin: true, rails: true, lights: true, wall: 'wood', floor: 'plank', rects: [[0, 0, 4, 2]] },
      ],
      flights: [
        { from: 1, to: 2, style: 'open', cells: [[3, 5]], bottom: [3, 6], top: [3, 4] },
        { from: 2, to: 6, style: 'open', cells: [[3, 3], [3, 2]], bottom: [3, 4], top: [3, 1] },
      ],
      door: [5, 7, 1],
      objects: [
        [5, 'barrel', 8, 4], [3, 'walllamp', 2, 0], [4, 'walllamp', 8, 0],
        [0, 'lilypad', 0, 6], [0, 'lilypad', 1, 7], [0, 'lilypad', 7, 7], [0, 'lilypad', 8, 2], [0, 'boat', 5, 8],
        [3, 'lamp', 0, 0], [3, 'bookshelf', 1, 0], [3, 'desk', 0, 1, true],
        [2, 'table', 4, 0], [2, 'coffee', 0, 3, true], [2, 'plant', 0, 4],
        [1, 'sofa', 2, 6, true], [1, 'bush', 2, 5], [1, 'bell', 4, 5],
        [4, 'planter', 6, 0], [4, 'plant', 8, 0], [4, 'planter', 7, 2],
        [5, 'streetlamp', 8, 6], [5, 'boxes', 8, 3], [5, 'plant', 8, 5],
        [6, 'telescope', 0, 0], [6, 'plant', 2, 0],
      ],
    },
    beach: {
      name: '熱帶海邊小屋',
      desc: '白沙灘上的竹子高腳屋，椰子樹、陽傘和躺椅，木棧橋一路伸進藍綠色的淺海',
      zones: [
        { name: '沙灘', z: 16, kind: 'outdoor', base: 'earth', wall: 'bamboo', floor: 'sand', rects: [[0, 0, 5, 6]] },
        { name: '海', z: 0, kind: 'water', depth: 40, wall: 'bamboo', floor: 'sand', rects: [[5, 0, 4, 9], [0, 6, 5, 3]] },
        { name: '竹屋', z: 48, kind: 'room', thin: true, base: 'stilts', wall: 'bamboo', floor: 'plank', rects: [[5, 0, 4, 3]] },
        { name: '露台', z: 48, kind: 'outdoor', thin: true, base: 'stilts', rails: true, lights: true, wall: 'bamboo', floor: 'plank', rects: [[5, 3, 4, 3]] },
        { name: '棧橋', z: 24, kind: 'outdoor', thin: true, base: 'stilts', rails: true, wall: 'bamboo', floor: 'plank', rects: [[5, 6, 2, 3]] },
      ],
      flights: [
        { from: 0, to: 3, style: 'open', cells: [[4, 4]], bottom: [3, 4], top: [5, 4] },
        { from: 4, to: 3, style: 'open', cells: [[5, 6]], bottom: [5, 7], top: [5, 5] },
      ],
      door: [0, 5],
      objects: [
        // Beach: palms, a parasol over two loungers, a board and torches.
        [0, 'palm', 0, 0], [0, 'palm', 2, 5], [0, 'umbrella', 1, 2], [0, 'lounger', 1, 3], [0, 'lounger', 2, 3],
        [0, 'surfboard', 0, 2], [0, 'tiki', 2, 1], [0, 'tiki', 4, 5],
        // Sea: a little boat.
        [1, 'boat', 1, 7],
        // Hut: desk and coffee on the back wall, a sofa looking out.
        [2, 'desk', 5, 0], [2, 'coffee', 7, 0], [2, 'books', 8, 0], [2, 'sofa', 7, 2], [2, 'window', 6, 0],
        [2, 'walllamp', 5, 1, true],
        // Deck: a table in the breeze, a torch at the corner. Pier: a lantern at the end.
        [3, 'table', 7, 4], [3, 'tiki', 8, 3],
        [4, 'lantern', 6, 8],
      ],
    },
    cabin: {
      name: '森林溫馨木屋',
      desc: '森林裡的圓木小屋，屋前有營火和門廊，後面的小山丘有瀑布流進池塘',
      zones: [
        { name: '草地', z: 0, kind: 'outdoor', base: 'earth', wall: 'stone', floor: 'grass', rects: [[0, 0, 1, 9], [1, 5, 5, 4], [6, 6, 3, 3]] },
        { name: '木屋', z: 16, kind: 'room', wall: 'log', floor: 'wood', rects: [[1, 0, 5, 4]] },
        { name: '門廊', z: 16, kind: 'outdoor', rails: true, lights: true, wall: 'log', floor: 'plank', rects: [[1, 4, 5, 1]] },
        { name: '閣樓', z: 80, kind: 'room', thin: true, rails: true, wall: 'log', floor: 'carpet', rects: [[1, 0, 4, 2]] },
        { name: '山丘', z: 32, kind: 'outdoor', base: 'earth', wall: 'stone', floor: 'grass', rects: [[6, 0, 3, 3]] },
        { name: '池塘', z: 0, kind: 'water', depth: 32, wall: 'stone', floor: 'stone', rects: [[6, 3, 3, 3]] },
      ],
      flights: [
        { from: 0, to: 2, style: 'solid', cells: [[3, 5]], bottom: [3, 6], top: [3, 4] },
        { from: 1, to: 3, style: 'open', cells: [[4, 2]], bottom: [4, 3], top: [4, 1] },
        { from: 1, to: 4, style: 'solid', cells: [[5, 1]], bottom: [4, 1], top: [6, 1] },
      ],
      door: [0, 8],
      objects: [
        // Yard: trees and mushrooms at the edge, a campfire with stools, the woodpile, a lantern.
        [0, 'tree', 0, 0], [0, 'mushroom', 8, 6], [0, 'bush', 0, 6], [0, 'campfire', 2, 7],
        [0, 'stool', 1, 7], [0, 'stool', 3, 7], [0, 'logpile', 5, 5], [0, 'lantern', 6, 6], [0, 'tree', 8, 8],
        [0, 'bush', 7, 8], [0, 'mushroom', 6, 8],
        // Cabin: the fire on the back wall, books, a desk under the loft, a table by the window.
        [1, 'fireplace', 1, 0], [1, 'desk', 3, 0], [1, 'bookshelf', 1, 2, true], [1, 'coffee', 5, 2],
        [1, 'lamp', 5, 0], [1, 'catbed', 2, 3], [1, 'window', 3, 0], [1, 'walllamp', 1, 1, true], [1, 'hangplant', 5, 0],
        // Porch: a chair, a plant and a lantern.
        [2, 'chair', 1, 4], [2, 'plant', 2, 4], [2, 'lantern', 5, 4],
        // Loft: the sofa under the roof.
        [3, 'sofa', 1, 0], [3, 'catbed', 3, 0], [3, 'window', 2, 0], [3, 'walllamp', 1, 1, true],
        // Hill: a tree and the telescope. Pond: the waterfall and lily pads.
        [4, 'tree', 8, 0], [4, 'bush', 8, 2], [4, 'telescope', 7, 0], [4, 'mushroom', 6, 0],
        [5, 'waterfall', 7, 3], [5, 'lilypad', 6, 5], [5, 'lilypad', 8, 4],
      ],
    },
  };

  // Split a set of tiles ("x,y") into rects, greedily: widest run first, then as deep as it goes.
  function toRects(tiles) {
    const left = new Set(tiles);
    const rects = [];
    const sorted = [...left].map((k) => k.split(',').map(Number)).sort((a, b) => a[1] - b[1] || a[0] - b[0]);
    for (const [x, y] of sorted) {
      if (!left.has(`${x},${y}`)) continue;
      let w = 1;
      while (left.has(`${x + w},${y}`)) w++;
      let d = 1;
      while (Array.from({ length: w }, (_, i) => `${x + i},${y + d}`).every((k) => left.has(k))) d++;
      for (let j = 0; j < d; j++) for (let i = 0; i < w; i++) left.delete(`${x + i},${y + j}`);
      rects.push([x, y, w, d]);
    }
    return rects;
  }

  // Merge unit edges [plane, at, u, ...rest] into runs along u.
  function runs(edges) {
    const groups = new Map();
    for (const [plane, at, u, ...rest] of edges) {
      const key = JSON.stringify([plane, at, ...rest]);
      if (!groups.has(key)) groups.set(key, []);
      groups.get(key).push(u);
    }
    const out = [];
    for (const [key, us] of groups) {
      const [plane, at, ...rest] = JSON.parse(key);
      us.sort((a, b) => a - b);
      let start = us[0];
      for (let i = 1; i <= us.length; i++) {
        if (us[i] === us[i - 1] + 1) continue;
        out.push([plane, at, start, us[i - 1] + 1, ...rest]);
        start = us[i];
      }
    }
    return out;
  }

  // Everything drawable and walkable, worked out from zones, tiles and flights.
  // Walls are built by hand, one tile edge at a time: room.walls holds [plane, at, u, f, style] -
  // the edge (plane 'x' at x = at for y = u, plane 'y' at y = at for x = u), the floor it stands on
  // and its pattern. Rooms from before that get the walls they always had, worked out once by the
  // old rule: back edges of indoor floors, unless the floor carries on, rises behind, or a stair
  // leads off there.
  function autoWalls(room) {
    const zones = room.zones || [];
    const at = new Map();
    const mine = zones.map(() => new Set());
    for (const [x, y, f] of room.tiles || []) {
      if (!zones[f]) continue;
      mine[f].add(`${x},${y}`);
      if (!at.has(`${x},${y}`)) at.set(`${x},${y}`, []);
      at.get(`${x},${y}`).push({ f, z: zones[f].z });
    }
    const stairAt = new Map();
    for (const fl of room.flights || []) for (const [x, y] of fl.cells) stairAt.set(`${x},${y}`, [...(stairAt.get(`${x},${y}`) || []), fl.from, fl.to]);
    const out = [];
    zones.forEach((zn, f) => {
      if (zn.kind !== 'room') return;
      for (const k of mine[f]) {
        const [x, y] = k.split(',').map(Number);
        for (const [dx, dy, plane, atv, u] of [[-1, 0, 'x', x, y], [0, -1, 'y', y, x]]) {
          const nk = `${x + dx},${y + dy}`;
          const nb = at.get(nk) || [];
          if (mine[f].has(nk) || (stairAt.get(nk) || []).includes(f)) continue;
          if (nb.some((t) => t.z >= zn.z && !zones[t.f].thin)) continue;
          if (nb.some((t) => t.z === zn.z && zones[t.f].kind !== 'water')) continue;
          out.push([plane, atv, u, f, zn.wall || 'cream']);
        }
      }
    });
    return out;
  }
  // The two tiles an edge lies between.
  const edgeSides = (plane, at, u) => (plane === 'x' ? [[at - 1, u], [at, u]] : [[u, at - 1], [u, at]]);
  // Walls standing on a floor that is still there.
  function liveWalls(room, has) {
    return (room.walls || []).filter(([plane, at, u, f]) => room.zones?.[f] && room.zones[f].kind !== 'water'
      && edgeSides(plane, at, u).some(([x, y]) => has(x, y, f)));
  }

  // Railings are put up by hand too, one tile edge at a time: room.rails holds [plane, at, u, f].
  // Rooms from before that get the railings they always had: every open edge of a layer marked
  // rails (which edges show is still worked out as it is drawn: not along a wall, nor where a
  // floor carries on at about the same height).
  function autoRails(room) {
    const zones = room.zones || [];
    const mine = zones.map(() => new Set());
    for (const [x, y, f] of room.tiles || []) if (zones[f]) mine[f].add(`${x},${y}`);
    const out = [];
    zones.forEach((zn, f) => {
      if (!zn.rails || zn.kind === 'water') return;
      for (const k of mine[f]) {
        const [x, y] = k.split(',').map(Number);
        for (const [dx, dy, plane, atv, u] of [[-1, 0, 'x', x, y], [1, 0, 'x', x + 1, y], [0, -1, 'y', y, x], [0, 1, 'y', y + 1, x]]) {
          if (!mine[f].has(`${x + dx},${y + dy}`)) out.push([plane, atv, u, f]);
        }
      }
    });
    return out;
  }

  function derive(room) {
    const hash = JSON.stringify([room.zones, room.tiles, room.flights, room.door, room.walls, room.paint || null, room.rails || null]);
    if (room._derived?.hash === hash) return room._derived;
    const zones = room.zones || [];
    const byZone = zones.map(() => []);
    const at = new Map(); // "x,y" -> [{ zone, z }]
    for (const [x, y, f] of room.tiles || []) {
      if (!zones[f]) continue;
      byZone[f].push(`${x},${y}`);
      const k = `${x},${y}`;
      if (!at.has(k)) at.set(k, []);
      at.get(k).push({ f, z: zones[f].z });
    }
    // Which zones each stair tile serves.
    const stairAt = new Map();
    for (const fl of room.flights || []) for (const [x, y] of fl.cells) stairAt.set(`${x},${y}`, [...(stairAt.get(`${x},${y}`) || []), fl.from, fl.to]);
    const tilesAt = (x, y) => at.get(`${x},${y}`) || [];
    const built = Array.isArray(room.walls) ? room.walls : autoWalls(room);
    const railed = Array.isArray(room.rails) ? room.rails : autoRails(room);
    const areas = zones.map((zn, f) => {
      const mine = new Set(byZone[f]);
      const edges = built.filter((w) => w[3] === f && zn.kind !== 'water' && edgeSides(w[0], w[1], w[2]).some(([x, y]) => mine.has(`${x},${y}`)))
        .map(([plane, atv, u, , style]) => [plane, atv, u, WALL_H, null, WALLS[style] ? style : zn.wall]);
      const rails = zn.kind === 'water' ? [] : railed.filter((rl) => rl[3] === f && edgeSides(rl[0], rl[1], rl[2]).some(([x, y]) => mine.has(`${x},${y}`)));
      return { ...zn, rects: toRects(mine), walls: runs(edges), rails };
    });
    // Facades: the front faces of solid bases, down to whatever floor lies in front. They belong
    // to the zone in front, so wall items there are placed from that zone.
    const facadeEdges = zones.map(() => []);
    zones.forEach((zn, f) => {
      if (zn.thin || zn.z <= 0) return;
      for (const k of byZone[f]) {
        const [x, y] = k.split(',').map(Number);
        for (const [dx, dy, plane, atv, u] of [[1, 0, 'x', x + 1, y], [0, 1, 'y', y + 1, x]]) {
          const nb = tilesAt(x + dx, y + dy).filter((t) => t.z < zn.z && !zones[t.f].thin).sort((a, b) => b.z - a.z)[0];
          if (!nb || byZone[f].includes(`${x + dx},${y + dy}`)) continue;
          facadeEdges[nb.f].push([plane, atv, u, zn.z - nb.z, 'facade']);
        }
      }
    });
    areas.forEach((a, f) => { a.walls = a.walls.concat(runs(facadeEdges[f])); });
    // Heights of the solid things around each tile, for railings and shadows.
    const higher = (x, y, z) => tilesAt(x, y).some((t) => t.z > z && !zones[t.f].thin);
    let id = 5381;
    for (let i = 0; i < hash.length; i++) id = ((id * 33) ^ hash.charCodeAt(i)) >>> 0;
    const out = { hash, id: id.toString(36), areas, flights: room.flights || [], door: room.door || [0, 0], tilesAt, higher };
    Object.defineProperty(room, '_derived', { value: out, enumerable: false, configurable: true, writable: true });
    return out;
  }
  const layoutOf = (room) => derive(room);

  // A blueprint's zones/tiles/flights, ready to be a room.
  function fromSpec(bp) {
    return {
      zones: bp.zones.map(({ rects, ...zn }) => ({ ...zn })),
      tiles: bp.zones.flatMap(({ rects }, f) => rects.flatMap(([x, y, w, d]) => {
        const out = [];
        for (let j = 0; j < d; j++) for (let i = 0; i < w; i++) out.push([x + i, y + j, f]);
        return out;
      })),
      flights: JSON.parse(JSON.stringify(bp.flights)),
      door: [...bp.door],
    };
  }

  // Rooms saved before the grid (iso 4) were the street corner: keep their furniture and materials.
  function migrate(room) {
    if (room?.iso === 5) {
      delete room.backdrop; // the old scenery, no longer drawn
      if (!Array.isArray(room.walls)) room.walls = autoWalls(room);
      if (!Array.isArray(room.rails)) room.rails = autoRails(room);
      return room;
    }
    if (room?.iso !== 4) return null;
    const out = { iso: 5, blueprint: 'shop', ...fromSpec(BLUEPRINTS.shop), objects: room.objects || [] };
    out.zones.forEach((zn, i) => { if (room.floors?.[i]) Object.assign(zn, { wall: room.floors[i].wall, floor: room.floors[i].floor }); });
    out.walls = autoWalls(out);
    out.rails = autoRails(out);
    return out;
  }

  const floorZ = (room, f) => room.zones?.[f]?.z || 0;
  const floorOf = (room, f) => room.zones?.[f] || { wall: 'brick', floor: 'stone' };
  // Floors can be painted one tile at a time: room.paint maps "x,y,f" to a floor style that
  // stands in for the storey's own on that tile. A tile with nothing there wears the storey's.
  const tileFloor = (room, f, x, y) => room.paint?.[`${x},${y},${f}`] || floorOf(room, f).floor;
  // Paint one tile (id null, or the storey's own style, clears it). Says whether anything changed.
  function paintTile(room, x, y, f, id) {
    const zn = room.zones?.[f];
    if (!zn || zn.kind === 'water') return false;
    const k = `${x},${y},${f}`;
    const was = room.paint?.[k] || null;
    const now = id && id !== zn.floor && FLOORS[id] ? id : null;
    if (was === now) return false;
    room.paint = { ...(room.paint || {}) };
    if (now) room.paint[k] = now; else delete room.paint[k];
    if (!Object.keys(room.paint).length) delete room.paint;
    return true;
  }
  // A whole storey repainted: the tiles painted on their own there go back to it.
  function clearPaint(room, f) {
    if (!room.paint) return;
    const keep = Object.fromEntries(Object.entries(room.paint).filter(([k]) => Number(k.split(',')[2]) !== f));
    if (Object.keys(keep).length) room.paint = keep; else delete room.paint;
  }

  // Every place a character can stand: open area tiles and each step of every open flight.
  function cells(room) {
    const L = layoutOf(room);
    const key = L.id;
    if (room._cells && room._cells.key === key) return room._cells;
    const list = [];
    const at = new Map();
    const add = (c) => {
      c.id = list.length;
      list.push(c);
      const key = `${c.x},${c.y}`;
      if (!at.has(key)) at.set(key, []);
      at.get(key).push(c);
      return c;
    };
    // A stair tile takes the place of the floor at its foot; solid steps, built up from the
    // ground, also take any lower floor beneath them.
    const taken = (x, y, f) => L.flights.some((fl) => fl.cells.some(([cx, cy]) => cx === x && cy === y)
      && (fl.style === 'solid' ? L.areas[f].z <= L.areas[fl.from].z : L.areas[f].z >= L.areas[fl.from].z && L.areas[f].z < L.areas[fl.to].z));
    L.areas.forEach((a, f) => {
      if (a.kind === 'water') return;
      for (const r of a.rects) {
        for (let y = r[1]; y < r[1] + r[3]; y++) for (let x = r[0]; x < r[0] + r[2]; x++) {
          if (!taken(x, y, f)) add({ x, y, z: a.z, f, kind: 'floor' });
        }
      }
    });
    const floorAt = (x, y, f) => (at.get(`${x},${y}`) || []).find((c) => c.kind === 'floor' && c.f === f);
    const links = new Map();
    const link = (a, b) => {
      if (!a || !b) return;
      if (!links.has(a.id)) links.set(a.id, []);
      if (!links.has(b.id)) links.set(b.id, []);
      links.get(a.id).push(b);
      links.get(b.id).push(a);
    };
    // Side by side at the same height joins, even across areas (terrace to loft).
    for (const c of [...list]) {
      for (const [dx, dy] of [[1, 0], [0, 1]]) for (const o of at.get(`${c.x + dx},${c.y + dy}`) || []) if (o.kind === 'floor' && o.z === c.z) link(c, o);
    }
    for (const fl of L.flights) {
      const z0 = L.areas[fl.from].z;
      const z1 = L.areas[fl.to].z;
      const rise = (z1 - z0) / (fl.cells.length + 1);
      let prev = floorAt(fl.bottom[0], fl.bottom[1], fl.from);
      // Treads face the way the flight climbs.
      const [c0, c1 = fl.top] = fl.cells;
      const dir = c1[0] !== c0[0] ? 'x' : 'y';
      const up = Math.sign(dir === 'x' ? c1[0] - c0[0] : c1[1] - c0[1]) || -1;
      fl.cells.forEach(([x, y], k) => {
        // Solid steps stand on the ground; open treads hang one rise deep.
        // The treads drawn on this tile run from `span[0]` to `span[1]`: the whole flight climbs from
        // the floor at its foot to the floor at its head with no step missing at either end.
        const span = [z0 + ((z1 - z0) * k) / fl.cells.length, z0 + ((z1 - z0) * (k + 1)) / fl.cells.length];
        const c = add({ x, y, z: z0 + rise * (k + 1), f: fl.from, kind: 'stair', rise, dir, up, span, style: fl.style, base: fl.style === 'solid' ? 0 : z0, from: fl.bottom, to: fl.top });
        link(prev, c);
        prev = c;
      });
      link(prev, floorAt(fl.top[0], fl.top[1], fl.to));
    }
    Object.defineProperty(room, '_cells', { value: { list, at, links, key }, enumerable: false, configurable: true });
    return room._cells;
  }
  const resetCells = (room) => { delete room._cells; };
  const cellAt = (room, x, y, f) => (cells(room).at.get(`${x},${y}`) || []).find((c) => c.kind === 'floor' && c.f === f) || null;
  const neighbours = (room, c) => cells(room).links.get(c.id) || [];
  const door = (room) => { const [x, y, f = 0] = layoutOf(room).door; return cellAt(room, x, y, f); };

  // Footprint in tiles, after flipping onto the left wall.
  function footprint(o) {
    const def = OBJECTS[o.type];
    if (!def) return null;
    return o.flip ? { x: o.x, y: o.y, w: def.d, d: def.w } : { x: o.x, y: o.y, w: def.w, d: def.d };
  }

  // The wall of area f that holds a wall item at (x, y): flipped items hang on 'x' walls.
  function wallFor(room, f, x, y, flip, w) {
    const a = layoutOf(room).areas[f];
    if (!a) return null;
    return a.walls.find(([plane, at, from, to]) => (flip
      ? plane === 'x' && at === x && y >= from && y + w <= to
      : plane === 'y' && at === y && x >= from && x + w <= to)) || null;
  }

  function canPlace(room, type, x, y, flip, f, ignoreIndex = -1) {
    const def = OBJECTS[type];
    if (!def) return false;
    const fp = footprint({ type, x, y, flip });
    if (def.wall) {
      const wall = wallFor(room, f, x, y, flip, def.w);
      if (!wall || (def.top || 60) > wall[4]) return false;
      const along = flip ? y : x;
      // Wall items may share a stretch of wall when one hangs above the other.
      return room.objects.every((o, i) => {
        const od = OBJECTS[o.type];
        if (i === ignoreIndex || !od?.wall || !!o.flip !== !!flip || (o.f || 0) !== f) return true;
        if ((flip ? o.x : o.y) !== (flip ? x : y)) return true;
        if ((od.top || 60) <= def.z || (def.top || 60) <= od.z) return true;
        const oa = o.flip ? o.y : o.x;
        return along + def.w <= oa || oa + od.w <= along;
      });
    }
    const lay = layoutOf(room);
    for (let ty = fp.y; ty < fp.y + fp.d; ty++) {
      for (let tx = fp.x; tx < fp.x + fp.w; tx++) {
        const ok = def.onWater
          ? lay.areas[f]?.kind === 'water' && lay.tilesAt(tx, ty).some((t) => t.f === f)
          : cellAt(room, tx, ty, f);
        if (!ok) return false;
      }
    }
    return room.objects.every((o, i) => {
      const od = OBJECTS[o.type];
      if (i === ignoreIndex || !od || od.wall || !!od.flat !== !!def.flat || (o.f || 0) !== f) return true;
      const g = footprint(o);
      return fp.x + fp.w <= g.x || g.x + g.w <= fp.x || fp.y + fp.d <= g.y || g.y + g.d <= fp.y;
    });
  }

  // Walkable cells (ids), with furniture taken out.
  // Tiles under a deck where one of its posts stands (matching stiltPosts), by height of the deck.
  function postTiles(room) {
    const out = [];
    layoutOf(room).areas.forEach((a) => {
      if (!a.thin || a.base !== 'stilts') return;
      for (const [x0, y0, w, d] of a.rects) {
        const cols = [];
        for (let x = 0; x <= w; x += 2) cols.push(Math.min(x, w - 1));
        cols.push(w - 1);
        for (const x of cols) out.push([x0 + x, y0 + d - 1, a.z]);
        for (let y = 0; y < d; y += 2) out.push([x0 + w - 1, y0 + y, a.z]);
      }
    });
    return out;
  }

  function walkable(room) {
    const blocked = new Set();
    for (const [x, y, z] of postTiles(room)) {
      for (const c of cells(room).at.get(`${x},${y}`) || []) if (c.kind === 'floor' && c.z < z) blocked.add(c.id);
    }
    for (const o of room.objects) {
      const def = OBJECTS[o.type];
      if (!def || def.wall || def.flat) continue;
      const fp = footprint(o);
      for (let y = fp.y; y < fp.y + fp.d; y++) for (let x = fp.x; x < fp.x + fp.w; x++) {
        const c = cellAt(room, x, y, o.f || 0);
        if (c) blocked.add(c.id);
      }
    }
    return new Set(cells(room).list.filter((c) => !blocked.has(c.id)).map((c) => c.id));
  }

  // Something nearer the viewer would hide a little thing on this tile: furniture, a post or a higher
  // floor on the tiles in front, two rows deep (parcelSpot; the room's ladybug).
  const hiddenTile = (room, open, c) => [[1, 0], [0, 1], [1, 1], [2, 1], [1, 2], [2, 2]].some(([dx, dy]) => (cells(room).at.get(`${c.x + dx},${c.y + dy}`) || [])
    .some((o) => o.z > c.z + 4 || (o.kind === 'floor' && o.z === c.z && !open.has(o.id))));
  // Where a parcel lands near a mate (room.js; RoomEngine.parcelSpot on the Mac): an open floor tile
  // within three steps, not theirs nor anyone else's (taken), best with nothing nearer the viewer to
  // hide it (furniture, a post or a higher floor on the tile in front), then the nearest.
  function parcelSpot(room, open, from, taken = new Set()) {
    const seen = new Map([[from.id, 0]]);
    const queue = [from];
    let best = null;
    let bestScore = Infinity;
    for (let i = 0; i < queue.length; i++) {
      const c = queue[i];
      const d = seen.get(c.id);
      if (c.kind === 'floor' && c.id !== from.id && !taken.has(c.id)) {
        const score = d + (hiddenTile(room, open, c) ? 10 : 0);
        if (score < bestScore) { best = c; bestScore = score; }
      }
      if (d < 3) for (const o of neighbours(room, c)) if (!seen.has(o.id) && open.has(o.id)) { seen.set(o.id, d + 1); queue.push(o); }
    }
    return best || from;
  }

  function stationSpots(room) {
    const open = walkable(room);
    const spots = [];
    room.objects.forEach((o, index) => {
      const def = OBJECTS[o.type];
      if (!def?.stations) return;
      for (const st of def.stations) {
        const x = o.x + (o.flip ? st.dy : st.dx);
        const y = o.y + (o.flip ? st.dx : st.dy);
        // The tile in front can belong to another layer at the same height (a sofa in the hut
        // facing out onto the deck): standing there is just as good.
        const z = floorZ(room, o.f || 0);
        const c = cellAt(room, x, y, o.f || 0) || (cells(room).at.get(`${x},${y}`) || []).find((k) => k.kind === 'floor' && k.z === z);
        if (!c || !open.has(c.id)) continue;
        let facing = o.flip ? -1 : 1;
        if (st.dx >= def.w) facing = o.flip ? 1 : -1;
        const sit = def.sit ? (o.flip ? [def.sit[1], def.sit[0], def.sit[2]] : def.sit) : null;
        spots.push({ type: def.station, cell: c.id, x, y, f: c.f, facing, sit, objIndex: index });
      }
    });
    return spots;
  }

  // A fresh room from a blueprint, furnished on every layer; locked layers keep their furniture.
  function generateRoom(id = 'shop') {
    const bp = BLUEPRINTS[id] || BLUEPRINTS.shop;
    const room = { iso: 5, blueprint: BLUEPRINTS[id] ? id : 'shop', ...fromSpec(bp), objects: [] };
    room.walls = autoWalls(room);
    for (const [f, type, x, y, flip = false] of bp.objects) {
      if (canPlace(room, type, x, y, flip, f)) room.objects.push({ type, x, y, flip, f });
    }
    resetCells(room);
    return room;
  }

  // ---- Land and costs ---------------------------------------------------------------------
  // Everyone starts on an 8x8 lawn. The ground is the player's own to shape: any square of it can be
  // taken away (a hole), and more laid beside it, one square at a time, up to 16 across. The first
  // 64 squares are free (more for those who drew a bigger plot back when plots came from the recruit
  // machine); each one past that costs `priceOf('land')`. Every block, flight of stairs and piece of
  // furniture on the ground has its own price (see Catalog.priceOf), and taking something away gives
  // half back.
  const LAND_SIZES = [8, 10, 12];
  const LAND_START = 8;
  const LAND_MAX = 16;
  const LAND_FREE = LAND_START * LAND_START;
  function extentOf(room) {
    let w = 0;
    let d = 0;
    for (const [x, y] of room.tiles) { w = Math.max(w, x + 1); d = Math.max(d, y + 1); }
    return { w, d };
  }
  // How far across the ground reaches, at least the starting plot.
  function landOf(room) {
    const e = extentOf(room);
    return Math.max(e.w, e.d, LAND_START);
  }
  // The squares of ground: every column with something standing in it.
  const landCols = (room) => new Set(room.tiles.map(([x, y]) => `${x},${y}`));
  const landCount = (room) => landCols(room).size;
  // Squares that cost nothing: the starting 64, or the plot drawn from the recruit machine before.
  const landFree = (owned = []) => (owned.includes('land:12') ? 144 : owned.includes('land:10') ? 100 : LAND_FREE);
  // Everything moved by (dx, dy): ground, stairs, furniture and the door.
  function shiftRoom(room, dx, dy) {
    if (!dx && !dy) return;
    const mv = ([x, y]) => [x + dx, y + dy];
    room.tiles = room.tiles.map(([x, y, f]) => [x + dx, y + dy, f]);
    for (const fl of room.flights) Object.assign(fl, { cells: fl.cells.map(mv), bottom: mv(fl.bottom), top: mv(fl.top) });
    for (const o of room.objects) { o.x += dx; o.y += dy; }
    if (Array.isArray(room.walls)) room.walls = room.walls.map(([plane, at, u, ...rest]) => (plane === 'x' ? [plane, at + dx, u + dy, ...rest] : [plane, at + dy, u + dx, ...rest]));
    room.door = mv(room.door);
  }
  // Ground laid behind or left of the plot: everything moves over so the corner stays at 0,0.
  function settle(room) {
    if (!room.tiles.length) return;
    shiftRoom(room, -Math.min(...room.tiles.map((t) => t[0])), -Math.min(...room.tiles.map((t) => t[1])));
  }
  const isLawn = (zn) => zn && zn.z === 0 && zn.base === 'earth' && zn.kind === 'outdoor' && !zn.thin;
  // Lawn on every free column of the plot.
  function fillLawn(room, n) {
    const f = zoneFor(room, 'grass', 0);
    const used = new Set(room.tiles.map(([x, y]) => `${x},${y}`));
    for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) if (!used.has(`${x},${y}`)) room.tiles.push([x, y, f]);
  }
  // Move to a plot of n x n: a bigger one grows lawn; a smaller one only when nothing but lawn is
  // left outside it.
  function setLand(room, n) {
    const out = (x, y) => x >= n || y >= n;
    if (room.tiles.some(([x, y, f]) => out(x, y) && !isLawn(room.zones[f]))) return '外圍還有蓋好的東西，先拆掉才能換小塊的地';
    if (room.objects.some((o) => { const fp = footprint(o); return out(fp.x + fp.w - 1, fp.y + fp.d - 1); })) return '外圍還有家具或植物，先收起來才能換小塊的地';
    room.tiles = room.tiles.filter(([x, y]) => !out(x, y));
    room.land = n;
    fillLawn(room, n);
    tidy(room);
    return null;
  }
  // Which block a layer is made of, for its price.
  // Walls and floors are paint: a room painted glass is still a room block, and costs as one.
  function blockOf(zn) {
    if (zn.block) return zn.block;
    if (zn.kind === 'water') return 'water';
    if (zn.thin) return zn.kind === 'room' ? 'loft' : 'deck';
    if (zn.kind === 'room') return 'room';
    return zn.base === 'earth' ? 'grass' : 'brick';
  }
  // What everything built in a room is worth: each tile by its block and height (a solid stack is
  // one block per half storey it stands above the ground, a paved tile one block), each flight by
  // its steps, each object by its price.
  function roomCost(room, priceOf, free = LAND_FREE) {
    let total = Math.max(0, landCount(room) - free) * priceOf('land');
    for (const [, , f] of room.tiles) {
      const zn = room.zones[f];
      if (!zn || isLawn(zn)) continue;
      const blocks = zn.thin || zn.kind === 'water' ? 1 : Math.max(1, Math.round(zn.z / STEP_Z));
      total += priceOf(`block:${blockOf(zn)}`) * blocks;
    }
    for (const fl of room.flights) total += fl.style === 'spiral' ? priceOf('block:spiral') : priceOf('block:stairs') * fl.cells.length;
    for (const o of room.objects) total += priceOf(`obj:${o.type}`);
    total += (Array.isArray(room.walls) ? room.walls.length : 0) * priceOf('wallpiece');
    return total;
  }
  // Everything a room needs unlocked: its blocks, stairs, furniture, floors and walls.
  function needsOf(room) {
    const need = new Set();
    for (const [, , f] of room.tiles) {
      const zn = room.zones[f];
      if (!zn) continue;
      // The lawn is free, but a floor painted on it still has to be unlocked.
      if (isLawn(zn)) { if (zn.floor !== 'grass') need.add(`floor:${zn.floor}`); continue; }
      need.add(`block:${blockOf(zn)}`);
      need.add(`floor:${zn.floor}`);
      if (zn.wall) need.add(`wall:${zn.wall}`);
    }
    for (const fl of room.flights) need.add(fl.style === 'spiral' ? 'block:spiral' : 'block:stairs');
    for (const o of room.objects) need.add(`obj:${o.type}`);
    for (const w of room.walls || []) if (w[4]) need.add(`wall:${w[4]}`);
    for (const id of Object.values(room.paint || {})) need.add(`floor:${id}`);
    return [...need];
  }
  // A blueprint built on a plot: the design, and lawn on the rest of the ground (`ground`, the
  // squares there now) or on an n x n square.
  function blueprintRoom(id, ground = LAND_START) {
    const room = generateRoom(id);
    delete room.land;
    const f = zoneFor(room, 'grass', 0);
    const used = landCols(room);
    const cols = typeof ground === 'number'
      ? Array.from({ length: ground * ground }, (_, i) => [i % ground, Math.floor(i / ground)])
      : [...landCols(ground)].map((k) => k.split(',').map(Number));
    for (const [x, y] of cols) if (!used.has(`${x},${y}`)) { used.add(`${x},${y}`); room.tiles.push([x, y, f]); }
    room.walls = autoWalls(room);
    room.rails = autoRails(room);
    tidy(room);
    return room;
  }
  // A new player's plot: an 8x8 lawn with a desk, a server, books, a counter bell, a sofa and a
  // coffee machine out under a tree, so the team has somewhere to work from the start.
  function starterRoom() {
    const room = { iso: 5, blueprint: null, zones: [], tiles: [], flights: [], walls: [], door: [7, 7], objects: [] };
    fillLawn(room, 8);
    room.zones[0].name = '草地';
    resetCells(room);
    for (const [type, x, y, flip = false] of [['desk', 1, 1], ['server', 3, 1], ['bookshelf', 5, 1], ['table', 2, 4],
      ['bell', 5, 4], ['sofa', 1, 6], ['coffee', 4, 6], ['plant', 0, 3], ['tree', 7, 0], ['bush', 6, 6], ['pine', 0, 0]]) {
      if (canPlace(room, type, x, y, flip, 0)) room.objects.push({ type, x, y, flip, f: 0 });
    }
    resetCells(room);
    return room;
  }

  // ---- Building -----------------------------------------------------------------------
  // Terrain edits for the editor. Each returns an error message, or null when it worked.
  // The tile under a screen point (fine px) on the plane z.
  function pick(room, fx, fy, z) {
    const o = origin(room);
    const sx = fx - o.x;
    const s2 = (fy - o.y + z) * 2;
    return { x: Math.floor((s2 + sx) / 2 / TU), y: Math.floor((s2 - sx) / 2 / TU) };
  }

  const tileIndex = (room, x, y, f) => room.tiles.findIndex((t) => t[0] === x && t[1] === y && t[2] === f);

  // Whether laying ground at (x, y) would take the plot wider than `max` across, either way. A plot
  // already wider (laid before the team's level capped it) keeps what it has, but grows no further.
  function growsPast(room, x, y, max) {
    if (!room.tiles.length) return false;
    const xs = room.tiles.map((t) => t[0]);
    const ys = room.tiles.map((t) => t[1]);
    const span = (v, list) => Math.max(v, ...list) - Math.min(v, ...list) + 1;
    const w = span(xs[0], xs);
    const d = span(ys[0], ys);
    const w2 = span(x, xs);
    const d2 = span(y, ys);
    return (w2 > w && w2 > max) || (d2 > d && d2 > max);
  }

  // Lay a floor tile of zone f at (x, y). A solid floor buries any lower floor in its column;
  // nothing can go under a solid floor.
  function addTile(room, x, y, f) {
    const zn = room.zones[f];
    if (!zn) return '沒有這一層';
    if (tileIndex(room, x, y, f) >= 0) return null;
    const xs = [x, ...room.tiles.map((t) => t[0])];
    const ys = [y, ...room.tiles.map((t) => t[1])];
    if (Math.max(...xs) - Math.min(...xs) >= LAND_MAX || Math.max(...ys) - Math.min(...ys) >= LAND_MAX) return `地最大 ${LAND_MAX}×${LAND_MAX}，這邊鋪不出去了`;
    const column = room.tiles.filter((t) => t[0] === x && t[1] === y);
    if (column.some((t) => room.zones[t[2]].z > zn.z && !room.zones[t[2]].thin)) return '上面有實心的地基，蓋不進去';
    room.tiles = room.tiles.filter((t) => !(t[0] === x && t[1] === y && (room.zones[t[2]].z === zn.z || (!zn.thin && room.zones[t[2]].z < zn.z))));
    room.tiles.push([x, y, f]);
    settle(room);
    tidy(room);
    return null;
  }

  // Stairs in a straight line from tile a to tile b on different heights; the steps fill the
  // tiles between. Solid stone outdoors, open metal treads indoors.
  // New steps can't go on another flight's steps or on the floor it starts or ends on, and the new
  // flight's ends can't be another's steps: either way the older stairs would lose a way on.
  function stairsClash(room, cells, ends) {
    const key = (c) => `${c[0]},${c[1]}`;
    const steps = new Set(room.flights.flatMap((fl) => fl.cells.map(key)));
    const landings = new Set(room.flights.flatMap((fl) => [key(fl.bottom), key(fl.top)]));
    if (cells.some((c) => steps.has(key(c)))) return '這裡已經有樓梯了';
    if (cells.some((c) => landings.has(key(c))) || ends.some((c) => steps.has(key(c)))) return '會擋住另一座樓梯的上下口';
    return null;
  }

  function addFlight(room, a, b) {
    const za = room.zones[a.f]?.z;
    const zb = room.zones[b.f]?.z;
    if (za === undefined || zb === undefined || za === zb) return '樓梯要連接兩個不同高度的地方';
    if (tileIndex(room, a.x, a.y, a.f) < 0 || tileIndex(room, b.x, b.y, b.f) < 0) return '樓梯兩端都要是地板';
    const [lo, hi] = za < zb ? [a, b] : [b, a];
    if (lo.x !== hi.x && lo.y !== hi.y) return '樓梯要走直線：兩端要在同一排';
    const n = Math.abs(hi.x - lo.x) + Math.abs(hi.y - lo.y) - 1;
    const dz = Math.abs(zb - za);
    if (n < 1 || dz / (n + 1) > STEP_Z) return `太陡了：這個高度至少要隔 ${Math.ceil(dz / STEP_Z)} 格`;
    const dx = Math.sign(hi.x - lo.x);
    const dy = Math.sign(hi.y - lo.y);
    const cells = Array.from({ length: n }, (_, k) => [lo.x + dx * (k + 1), lo.y + dy * (k + 1)]);
    const clash = stairsClash(room, cells, [[lo.x, lo.y], [hi.x, hi.y]]);
    if (clash) return clash;
    const from = room.zones[lo.f];
    const style = !from.thin && from.kind !== 'room' ? 'solid' : 'open';
    room.flights.push({ from: lo.f, to: hi.f, style, cells, bottom: [lo.x, lo.y], top: [hi.x, hi.y] });
    tidy(room);
    return null;
  }

  function removeFlightAt(room, x, y) {
    const before = room.flights.length;
    room.flights = room.flights.filter((fl) => !fl.cells.some(([cx, cy]) => cx === x && cy === y));
    if (room.flights.length !== before) tidy(room);
    return room.flights.length !== before;
  }

  // After an edit: drop stairs whose ends are gone or too steep, furniture that no longer fits,
  // and keep the street door on a real tile.
  function tidy(room) {
    resetCells(room);
    const has = (x, y, f) => tileIndex(room, x, y, f) >= 0;
    if (Array.isArray(room.walls)) room.walls = liveWalls(room, has);
    if (Array.isArray(room.rails)) room.rails = room.rails.filter(([plane, at, u, f]) => room.zones?.[f] && room.zones[f].kind !== 'water'
      && edgeSides(plane, at, u).some(([x, y]) => has(x, y, f)));
    if (room.paint) {
      const keep = Object.fromEntries(Object.entries(room.paint).filter(([k, id]) => {
        const [x, y, f] = k.split(',').map(Number);
        return FLOORS[id] && room.zones[f] && room.zones[f].kind !== 'water' && has(x, y, f);
      }));
      if (Object.keys(keep).length) room.paint = keep; else delete room.paint;
    }
    room.flights = room.flights.filter((fl) => has(fl.bottom[0], fl.bottom[1], fl.from) && has(fl.top[0], fl.top[1], fl.to)
      && Math.abs(room.zones[fl.to].z - room.zones[fl.from].z) / (fl.style === 'spiral' ? 5 : fl.cells.length + 1) <= STEP_Z + 1);
    resetCells(room);
    room.objects = room.objects.filter((o, i) => canPlace(room, o.type, o.x, o.y, o.flip, o.f || 0, i));
    if (!has(room.door[0], room.door[1], 0)) {
      const t = room.tiles.filter((tt) => tt[2] === 0).sort((p, q) => (q[0] + q[1]) - (p[0] + p[1]))[0];
      if (t) room.door = [t[0], t[1]];
    }
    resetCells(room);
  }

  // ---- Blocks ---------------------------------------------------------------------------
  // Building by hand, one block at a time: a block is a tile of some kind, half a storey tall.
  // Click a block's top to stack another on it, a side to put one beside it; each kind of block
  // lands in its own layer (a zone) at that height, made on the spot if there isn't one yet.
  const BLOCKS = {
    brick: { name: '磚地基', kind: 'outdoor', wall: 'brick', floor: 'stone' },
    grass: { name: '草地', kind: 'outdoor', base: 'earth', wall: 'brick', floor: 'grass' },
    deck: { name: '木平台', kind: 'outdoor', thin: true, base: 'stilts', rails: true, wall: 'wood', floor: 'plank' },
    room: { name: '室內', kind: 'room', wall: 'cream', floor: 'wood' },
    loft: { name: '閣樓', kind: 'room', thin: true, rails: true, wall: 'cream', floor: 'wood' },
    water: { name: '水池', kind: 'water', wall: 'brick', floor: 'stone', depth: 40 },
  };

  // The open layer for this kind of block at height z, made if need be.
  function zoneFor(room, id, z) {
    const b = BLOCKS[id] || BLOCKS.brick;
    const found = room.zones.findIndex((zn) => zn.z === z && (zn.block === id
      || (!zn.block && zn.kind === b.kind && !!zn.thin === !!b.thin && (zn.base || '') === (b.base || '') && (zn.kind !== 'room' || zn.wall === b.wall))));
    if (found >= 0) return found;
    const { name, ...props } = b;
    room.zones.push({ ...props, name: `${name} ${z / STEP_Z / 2 + 1}F`, z, block: id });
    return room.zones.length - 1;
  }

  // The block face under a screen point: { x, y, f, z, face: 'top' | 'left' | 'right' } for the
  // frontmost block, or a stair step { stair: cell }.
  function pickBlock(room, fx, fy) {
    return holding(room, () => pickBlockHeld(room, fx, fy));
  }
  function pickBlockHeld(room, fx, fy) {
    const lay = layoutOf(room);
    const inside = (pts) => {
      let hit = false;
      for (let i = 0, j = pts.length - 1; i < pts.length; j = i++) {
        const [xi, yi] = pts[i];
        const [xj, yj] = pts[j];
        if ((yi > fy) !== (yj > fy) && fx < ((xj - xi) * (fy - yi)) / (yj - yi) + xi) hit = !hit;
      }
      return hit;
    };
    const P = (x, y, z) => { const p = project(room, x * TU, y * TU, z); return [p.x, p.y]; };
    let best = null;
    const consider = (hit, score) => { if (!best || score > best.score) best = { ...hit, score }; };
    for (const [x, y, f] of room.tiles) {
      const zn = room.zones[f];
      if (!zn) continue;
      const z = zn.z;
      const low = zn.kind === 'water' ? z - (zn.depth || 40) : zn.thin ? z - SLAB : Math.min(-SLAB, z - STEP_Z);
      const score = (x + y) * 1000 + z;
      if (inside([P(x, y, z), P(x + 1, y, z), P(x + 1, y + 1, z), P(x, y + 1, z)])) consider({ x, y, f, z, face: 'top' }, score + 2);
      if (inside([P(x, y + 1, z), P(x + 1, y + 1, z), P(x + 1, y + 1, low), P(x, y + 1, low)])) consider({ x, y, f, z, face: 'left' }, score + 1);
      if (inside([P(x + 1, y, z), P(x + 1, y + 1, z), P(x + 1, y + 1, low), P(x + 1, y, low)])) consider({ x, y, f, z, face: 'right' }, score + 1);
    }
    for (const c of cells(room).list) {
      if (c.kind !== 'stair') continue;
      if (inside([P(c.x, c.y, c.z), P(c.x + 1, c.y, c.z), P(c.x + 1, c.y + 1, c.z), P(c.x, c.y + 1, c.z)])) consider({ stair: c, x: c.x, y: c.y, z: c.z }, (c.x + c.y) * 1000 + c.z + 3);
    }
    return best;
  }

  // Where a new block would go for a face: on top, or beside it at the same height.
  function blockTarget(hit) {
    if (!hit || hit.stair) return null;
    if (hit.face === 'top') return { x: hit.x, y: hit.y, z: hit.z + STEP_Z };
    if (hit.face === 'left') return { x: hit.x, y: hit.y + 1, z: hit.z };
    return { x: hit.x + 1, y: hit.y, z: hit.z };
  }

  function placeBlock(room, id, t) {
    if (!t) return '這裡放不了';
    if (t.z > 8 * STEP_Z) return '太高了';
    const b = BLOCKS[id];
    if (b?.kind === 'water' && t.z > 0) t = { ...t, z: 0 };
    // Railings are put up by hand: a new deck or loft comes without, whatever the layer says.
    if (!Array.isArray(room.rails)) room.rails = autoRails(room);
    return addTile(room, t.x, t.y, zoneFor(room, id, t.z));
  }

  // Take away one block: a solid stack gets one block shorter; a deck, loft or pool goes.
  function removeBlock(room, hit) {
    if (!hit) return null;
    if (hit.stair) { removeFlightAt(room, hit.x, hit.y); return null; }
    const zn = room.zones[hit.f];
    const i = tileIndex(room, hit.x, hit.y, hit.f);
    if (i < 0) return null;
    if (isLawn(zn) && landCount(room) <= 1) return '至少要留一格地';
    room.tiles.splice(i, 1);
    if (!zn.thin && zn.kind !== 'water' && zn.z > STEP_Z) room.tiles.push([hit.x, hit.y, zoneFor(room, blockOf(zn), zn.z - STEP_Z)]);
    // Nothing left standing here: paving or a block goes back to lawn; the lawn itself leaves a hole.
    if (!isLawn(zn) && !room.tiles.some((t) => t[0] === hit.x && t[1] === hit.y)) room.tiles.push([hit.x, hit.y, zoneFor(room, 'grass', 0)]);
    settle(room);
    tidy(room);
    return null;
  }

  // Stairs are a piece of their own, put down on a floor tile next to higher ground: they climb
  // to it, and a bigger drop takes more steps, running away from the high side. Pointing at the
  // side of a higher block puts them on the floor in front of that side.
  function stairPlan(room, hit) {
    if (!hit || hit.stair) return '這裡已經有樓梯了';
    if (hit.ground) return '樓梯要放在地板上，旁邊要有比較高的地方';
    const floorAt = (x, y, below) => room.tiles
      .filter((t) => t[0] === x && t[1] === y && room.zones[t[2]].kind !== 'water' && room.zones[t[2]].z < below)
      .sort((p, q) => room.zones[q[2]].z - room.zones[p[2]].z)[0];
    let tile;
    let dirs;
    if (hit.face === 'top') {
      tile = { x: hit.x, y: hit.y, f: hit.f, z: hit.z };
      dirs = [[-1, 0], [0, -1], [1, 0], [0, 1]];
    } else {
      const [dx, dy] = hit.face === 'left' ? [0, 1] : [1, 0];
      const t = floorAt(hit.x + dx, hit.y + dy, hit.z);
      if (!t) return '高台前面要有比較低的地板';
      tile = { x: t[0], y: t[1], f: t[2], z: room.zones[t[2]].z };
      dirs = [[-dx, -dy]];
    }
    let why = '旁邊要有比較高的地方，樓梯才有地方爬';
    for (const [dx, dy] of dirs) {
      // The lowest floor above this one on that side.
      const hiT = room.tiles
        .filter((t) => t[0] === tile.x + dx && t[1] === tile.y + dy && room.zones[t[2]].kind !== 'water' && room.zones[t[2]].z > tile.z)
        .sort((p, q) => room.zones[p[2]].z - room.zones[q[2]].z)[0];
      if (!hiT) continue;
      const hz = room.zones[hiT[2]].z;
      for (let n = 1; n <= 8; n++) {
        const lo = floorAt(tile.x - dx * n, tile.y - dy * n, hz);
        if (!lo) { why = '樓梯底下要有地板可以落腳'; break; }
        if ((hz - room.zones[lo[2]].z) / (n + 1) > STEP_Z) { why = '太高了，樓梯前面要留更多地板'; continue; }
        return { lo: { x: lo[0], y: lo[1], f: lo[2] }, hi: { x: hiT[0], y: hiT[1], f: hiT[2] } };
      }
    }
    return why;
  }
  // A spiral stair fits in one tile beside higher ground and climbs up to five storeys; it is entered
  // from a floor tile next to it at its own height.
  function spiralPlan(room, hit) {
    if (!hit || hit.stair) return '這裡已經有樓梯了';
    if (hit.ground || hit.face !== 'top') return '旋轉樓梯要放在地板頂面上，旁邊要有比較高的地方';
    const T = { x: hit.x, y: hit.y, f: hit.f, z: hit.z };
    const zAt = (x, y, pred) => room.tiles.filter((t) => t[0] === x && t[1] === y && room.zones[t[2]].kind !== 'water' && pred(room.zones[t[2]].z));
    const dirs = [[-1, 0], [0, -1], [1, 0], [0, 1]];
    let hi = null;
    let hd = null;
    for (const [dx, dy] of dirs) {
      const t = zAt(T.x + dx, T.y + dy, (z) => z > T.z && z - T.z <= 5 * STEP_Z).sort((p, q) => room.zones[p[2]].z - room.zones[q[2]].z)[0];
      if (t && (!hi || room.zones[t[2]].z < room.zones[hi[2]].z)) { hi = t; hd = [dx, dy]; }
    }
    if (!hi) return '旁邊要有比較高的地方（最多五層）';
    // The way in: the opposite side first, then either side.
    const order = [[-hd[0], -hd[1]], [hd[1], hd[0]], [-hd[1], -hd[0]]];
    for (const [dx, dy] of order) {
      const lo = zAt(T.x + dx, T.y + dy, (z) => z === T.z)[0];
      if (lo) return { lo: { x: lo[0], y: lo[1], f: lo[2] }, hi: { x: hi[0], y: hi[1], f: hi[2] }, cell: [T.x, T.y], from: T.f };
    }
    return '旋轉樓梯旁邊要有同高的地板可以走進去';
  }
  function placeSpiral(room, hit) {
    const plan = spiralPlan(room, hit);
    if (typeof plan === 'string') return plan;
    const clash = stairsClash(room, [plan.cell], [[plan.lo.x, plan.lo.y], [plan.hi.x, plan.hi.y]]);
    if (clash) return clash;
    // From the floor it is entered from: that can be another layer at the same height as the
    // tile it stands on, and a flight whose foot isn't on its own layer is thrown out by tidy.
    const fl = { from: plan.lo.f, to: plan.hi.f, style: 'spiral', cells: [plan.cell], bottom: [plan.lo.x, plan.lo.y], top: [plan.hi.x, plan.hi.y] };
    room.flights.push(fl);
    tidy(room);
    return room.flights.includes(fl) ? null : '這裡蓋不了旋轉樓梯';
  }
  function placeStairs(room, hit) {
    const plan = stairPlan(room, hit);
    return typeof plan === 'string' ? plan : addFlight(room, plan.lo, plan.hi);
  }

  // A little block of each kind, for the palette.
  function blockSprite(id) {
    const b = BLOCKS[id] || BLOCKS.brick;
    return cached(`block|${id}`, () => renderSprite(1, 1, 8, (P) => {
      const fl = FLOORS[b.floor] || FLOORS.stone;
      if (b.kind === 'water') { waterBox(P, 1, 1, 14, [0, 0]); return; }
      if (b.thin) {
        if (b.base === 'stilts') stiltPosts(P, 1, 1, 18);
        P.box(0, 0, -SLAB, TU, TU, SLAB, { t: fl.base, l: '#5a3a2a', r: '#432a1e' }, false);
      } else if (b.base === 'earth') earthFaces(P, 1, 1, 16, true);
      else brickFaces(P, 1, 1, 16, (WALLS[b.wall] || WALLS.brick).base);
      // Just the block: walls are put up by hand now, so an indoor block comes without them.
      floorTile(P, FLOORS[b.floor] ? b.floor : 'stone', 0, 0);
    }, false, 24));
  }

  // ---- Rendering --------------------------------------------------------------------

  // Room canvas in fine pixels: world (0, 0, 0) lands at origin().
  function bounds(room) {
    const L = layoutOf(room);
    let top = 0; let bottom = 0; let left = 0; let right = 0;
    for (const [f, a] of L.areas.entries()) {
      const walls = a.walls.filter((w) => !w[5]);
      const tall = walls.length ? Math.max(...walls.map((w) => w[4])) + 3 : a.rails ? 16 : 4;
      // How far below the ground this area is drawn (as slabSprite draws it): a tank of water goes
      // down its whole depth and a bed of sand under it, bare earth a little deeper than a plate.
      const under = a.kind === 'water' ? Math.max(SLAB, (a.depth || 40) + SLAB - a.z)
        : a.base === 'earth' && !a.thin && !(a.z > 0) ? SLAB + 6 : SLAB;
      for (const [x, y, w, d] of a.rects) {
        top = Math.max(top, a.z + tall - ((x + y) * TU) / 2);
        bottom = Math.max(bottom, ((x + w + y + d) * TU) / 2 + under);
        left = Math.max(left, (y + d - x) * TU);
        right = Math.max(right, (x + w - y) * TU);
      }
    }
    // Furniture and plants stand taller than the walls around them, a tree on the back row most of all.
    for (const o of room.objects || []) {
      const def = OBJECTS[o.type];
      if (def) top = Math.max(top, floorZ(room, o.f || 0) + Math.max(def.h, def.top || 0) - ((o.x + o.y) * TU) / 2);
    }
    // A house going up piece by piece keeps the finished house's frame (`hold`, not saved), so the
    // picture does not grow and jump while it builds.
    const h = room.hold;
    if (h) return { top: Math.max(Math.ceil(top) + 6, h.top), bottom: Math.max(bottom, h.bottom), left: Math.max(left, h.left), right: Math.max(right, h.right) };
    return { top: Math.ceil(top) + 6, bottom, left, right };
  }
  const size = (room) => { const b = bounds(room); return { w: b.left + b.right + 40, h: b.top + b.bottom + 24 }; };
  // While one picture is drawn or one point picked, nothing changes the room, so its origin is
  // worked out once (`holding`) instead of for every sprite: that was hundreds of layout checks,
  // each stringifying the whole room, in every frame.
  let held = null;
  function holding(room, fn) {
    if (held) return fn();
    held = { room, o: origin(room) };
    try { return fn(); } finally { held = null; }
  }
  const origin = (room) => {
    if (held?.room === room) return held.o;
    const b = bounds(room);
    return { x: b.left + 20, y: b.top + 12 };
  };
  const project = (room, x, y, z) => { const o = origin(room); return { x: o.x + x - y, y: o.y + (x + y) / 2 - z }; };

  // A cached sprite with its anchor = the world point it was painted relative to.
  const spriteCache = new Map();
  function cached(key, make) {
    let sp = spriteCache.get(key);
    if (!sp) {
      sp = make();
      if (spriteCache.size > 800) spriteCache.clear();
      spriteCache.set(key, sp);
    }
    return sp;
  }
  // Paint into a Pix big enough for a w x d x h box (tiles, tiles, units) anchored at its origin.
  function renderSprite(w, d, h, paint, flip, below = 0) {
    h = Math.ceil(h);
    below = Math.ceil(below);
    const ox = d * TU + 8;
    const oy = h + 8;
    const P = new Pix(Math.ceil((w + d) * TU) + 16, Math.ceil(((w + d) * TU) / 2) + h + below + 16, ox, oy);
    paint(P);
    P.edge();
    const W = P.w;
    return { canvas: P.canvas(flip), ax: flip ? W - ox : ox, ay: oy, glows: P.glows.map((g) => ({ ...g, x: flip ? W - g.x : g.x })) };
  }

  // Furniture pictures come from src/art. Which parts of the moment (s) an object's picture depends
  // on is in its entry (reads): a poster has one picture, a lamp one an hour, a screen one per frame
  // of its loop - so the cache holds one sprite per picture shown, not per frame, hour and mood.
  function objectSprite(type, flip, s) {
    const art = Art.object(type);
    const moment = art.reads.map((k) => (k === 'frame' ? s.frame % 8 : k === 'active' || k === 'meeting' ? (s[k] ? 1 : 0) : s[k] ?? ''));
    const key = `${type}|${flip ? 1 : 0}|${moment.join('|')}`;
    return cached(key, () => {
      const i = Art.objectIndex(art, s);
      const { w, h } = art;
      const c = makeCanvas(w, h);
      const g = c.getContext('2d');
      const img = g.createImageData(w, h);
      const src = Art.objectPixels(art, i);
      if (!flip) img.data.set(src);
      else {
        for (let y = 0; y < h; y++) {
          for (let x = 0; x < w; x++) {
            const a = (y * w + x) * 4;
            const b = (y * w + w - 1 - x) * 4;
            img.data[a] = src[b]; img.data[a + 1] = src[b + 1]; img.data[a + 2] = src[b + 2]; img.data[a + 3] = src[b + 3];
          }
        }
      }
      g.putImageData(img, 0, 0);
      return { canvas: c, ax: flip ? w - art.ax : art.ax, ay: art.ay,
        glows: art.glows[i].map(([x, y, r, col, pool]) => ({ x: flip ? w - x : x, y, r, c: col, pool: !!pool })) };
    });
  }

  // Brick courses on the two visible faces of a raised base, h units tall below its top.
  // ---- Terrain pictures (src/art) ------------------------------------------------------------
  // Floor tiles, the moss and weather on open ground, wall patterns and the clutter on walls and
  // decks are pictures. A decal is what goes round a screen point, layer by layer, each pixel set as
  // any other drawing sets one (see-through colours mix into what is under them).
  const tcol = () => Art.terrain().colours;
  function decal(P, d, x, y) {
    if (d == null) return;
    if (Array.isArray(d)) { for (const k of d) decal(P, k, x, y); return; }
    const t = Art.decal(d);
    const cols = tcol();
    for (let j = 0; j < t.h; j++) {
      for (let i = 0; i < t.w; i++) {
        const c = t.px[j * t.w + i];
        if (c >= 0) P.set(x + t.dx + i, y + t.dy + j, cols[c]);
      }
    }
  }
  // The table of tile pictures covers a whole plot; past it, it repeats.
  const tileAtIn = (list, x, y) => {
    const n = Art.terrain().size;
    return list[(((y % n) + n) % n) * n + (((x % n) + n) % n)];
  };
  // Tile (x, y) of a rect, x and y from the rect's corner.
  function floorTile(P, id, x, y) {
    const [ax, ay] = P.p(x * TU, y * TU, 0);
    decal(P, tileAtIn(Art.terrain().floors[id], x, y), ax, ay);
  }
  // Clutter on a wall or under a deck, put down at a point (whole wall units): a picture for each way
  // the point can fall on the pixel grid.
  function decor(P, key, x, y, z) {
    const [ax, ay] = P.p(x, y, z);
    const fy = Math.floor(ay);
    decal(P, Art.terrain().decor[key][ay - fy ? 1 : 0], ax, fy);
  }
  // A pattern in wall units (u along the wall, z up it), painted in runs of one colour along each
  // row; run(u0, z, n, colour) paints one.
  function facePattern(e, L, run, period = Infinity) {
    if (!e) return;
    const [img, u0, top] = e;
    const im = Art.terrainImage(img);
    const cols = tcol();
    const at = (j, u) => {
      const k = (u % period) - u0;
      return k >= 0 && k < im.w ? im.px[j * im.w + k] : -1;
    };
    for (let j = 0; j < im.h; j++) {
      for (let u = 0; u < L;) {
        const c = at(j, u);
        let n = 1;
        while (u + n < L && at(j, u + n) === c) n++;
        if (c >= 0) run(u, top - j, n, cols[c]);
        u += n;
      }
    }
  }
  // A wall's pattern along its length L; on some walls a few pixels reach past the end (e[4], by the
  // wall's length in tiles, u from the end).
  function wallPattern(P, id, L, plane) {
    const e = Art.terrain().walls[id];
    if (!e) return;
    const run = plane === 'y' ? (u, z, n, c) => P.left(u, z, n, 1, c, 0) : (u, z, n, c) => P.right(L - u, z, n, 1, c, 0);
    facePattern(e, L, run, e[3]);
    const over = e[4]?.[L / TU];
    if (over) facePattern(over, over[1] + Art.terrainImage(over[0]).w, (u, z, n, c) => run(L + u, z, n, c));
  }

  function brickFaces(P, w, d, h, c) {
    const L = w * TU;
    const D = d * TU;
    const mortar = dk(c, 0.3);
    P.left(0, -h, L, h, c, D);
    P.right(D, -h, D, h, dk(c, 0.32), L);
    for (let v = 3, row = 0; v < h; v += 5, row++) {
      for (let u = (row % 2 ? 3 : 7) - 9, i = 0; u < L; u += 9, i++) {
        const n = (row * 7 + i * 13 + L) % 9;
        if (n === 0 || n === 4) P.left(Math.max(0, u + 1), -v + 1, 8, 4, n ? dk(c, 0.07) : lt(c, 0.06), D);
      }
      P.left(0, -v, L, 1, mortar, D);
      P.right(D, -v, D, 1, dk(mortar, 0.2), L);
      for (let u = row % 2 ? 3 : 7; u < L; u += 9) P.left(u, -v + 1, 1, 4, mortar, D);
      for (let u = row % 2 ? 2 : 6; u < D; u += 9) P.right(D - u, -v + 1, 1, 4, dk(mortar, 0.2), L);
    }
  }

  // Shadow on a floor. The light comes from the upper left, so walls and taller ground throw a
  // shadow to the right (+x) as long as half their height; corners against a wall or higher ground
  // behind darken; and a deck or loft overhead shades all of it.
  const CAST = 0.5;
  function shadeFloor(P, room, f, r) {
    const lay = layoutOf(room);
    const a = lay.areas[f];
    const wallOn = (plane, atv, u) => a.walls.find((w) => !w[5] && w[0] === plane && w[1] === atv && u >= w[2] && u < w[3]);
    const above = (x, y) => lay.tilesAt(x, y).some((t) => t.z > a.z && room.zones[t.f].thin);
    const topAt = (x, y) => Math.max(-Infinity, ...lay.tilesAt(x, y).filter((t) => !room.zones[t.f].thin && room.zones[t.f].kind !== 'water').map((t) => t.z));
    const dim = (k) => (c) => dk(c, k);
    for (let y = r[1]; y < r[1] + r[3]; y++) {
      for (let x = r[0]; x < r[0] + r[2]; x++) {
        const lx = (x - r[0]) * TU;
        const ly = (y - r[1]) * TU;
        if (above(x, y)) { P.top(lx, ly, TU, TU, dim(0.32), 0); continue; }
        // How far into this tile the longest shadow from the left reaches.
        let reach = 0;
        for (let k = 1; k <= 3; k++) {
          const gap = (k - 1) * TU;
          const wall = wallOn('x', x - k + 1, y);
          if (wall) reach = Math.max(reach, wall[4] * CAST - gap);
          const dz = topAt(x - k, y) - a.z;
          if (dz > 0) reach = Math.max(reach, dz * CAST - gap);
        }
        const cover = Math.min(TU, Math.round(reach));
        if (cover > 0) {
          P.top(lx, ly, Math.max(0, cover - 2), TU, dim(0.3), 0);
          P.top(lx + Math.max(0, cover - 2), ly, Math.min(2, cover), TU, dim(0.15), 0);
        }
        if (wallOn('x', x, y) || lay.higher(x - 1, y, a.z)) P.top(lx, ly, 3, TU, dim(0.2), 0);
        if (wallOn('y', y, x) || lay.higher(x, y - 1, a.z)) { P.top(lx, ly, TU, 3, dim(0.34), 0); P.top(lx, ly + 3, TU, 3, dim(0.16), 0); }
      }
    }
  }

  // A cliff of earth: dark soil in layers with stones, under a lip of turf when the top is grass.
  function earthFaces(P, w, d, h, grass, sand = false) {
    const L = w * TU;
    const D = d * TU;
    P.left(0, -h, L, h, sand ? '#d9b77a' : '#6e4429', D);
    P.right(D, -h, D, h, sand ? '#b08d56' : '#4a2b1a', L);
    for (let v = 10; v < h; v += 11) {
      P.left(0, -v, L, 2, sand ? '#c9a46a' : '#5e3922', D);
      P.right(D, -v, D, 2, sand ? '#9a7a48' : '#3b2214', L);
    }
    for (let i = 0; i < (L + D) / 9; i++) {
      const u = (i * 37) % L;
      const v = 6 + ((i * 23) % Math.max(4, h - 8));
      if (v < h - 2) P.left(u, -v, 3, 2, '#8a7a6a', D);
      if (v < h - 2 && u < D) P.right(D - u, -v, 3, 2, '#6a5c50', L);
    }
    if (grass) {
      P.left(0, -4, L, 4, '#5f9a4e', D);
      P.right(D, -4, D, 4, '#4f8642', L);
      for (let u = 1; u < L; u += 4) P.left(u, -6 - (u % 3), 2, 3, '#5f9a4e', D);
      for (let u = 2; u < D; u += 4) P.right(D - u, -6 - (u % 3), 2, 3, '#4f8642', L);
    }
  }

  // Wooden posts under a deck, down to the ground (or the water), with a cross brace.
  function stiltPosts(P, w, d, z) {
    const posts = [];
    for (let x = 0; x <= w; x += 2) posts.push([Math.min(x, w) * TU - (x >= w ? 3 : 0), d * TU - 3]);
    if (w % 2) posts.push([w * TU - 3, d * TU - 3]);
    for (let y = 0; y < d; y += 2) posts.push([w * TU - 3, y * TU]);
    for (const [x, y] of posts) P.box(x, y, -z, 3, 3, z - SLAB, { t: '#8a5a36', l: '#6e4428', r: '#55331d' }, false);
    if (z > 30) {
      P.left(0, -z + 8, w * TU, 2, '#6e4428', d * TU - 1);
      P.right(d * TU, -z + 8, d * TU, 2, '#55331d', w * TU - 1);
    }
  }

  // A tank of water seen through its glass sides: sand and stones below, a lit surface above.
  // A tropical sea is shallow turquoise over white sand.
  function waterBox(P, w, d, depth, r, tropic = false) {
    const L = w * TU;
    const D = d * TU;
    P.box(0, 0, -depth - SLAB, L, D, SLAB, { t: tropic ? '#f0dca8' : '#d8c48e', l: '#7a5a3a', r: '#5e4430' }, false);
    for (let i = 0; i < w * d * 2; i++) {
      const x = (i * 29 + r[0] * 7) % L;
      const y = (i * 17 + r[1] * 5) % D;
      if (i % 3 === 0) P.box(x, y, -depth, 3, 2, 2, '#8a8478', false);
      else if (i % 3 === 1) P.box(x, y, -depth, 1, 1, 6 + (i % 5), '#4f9e57', false);
      else P.top(x, y, 2, 1, '#c9b27a', -depth);
    }
    for (let i = 0; i < Math.max(1, (w * d) / 6); i++) {
      const x = ((i * 41 + 9) % (L - 8)) + 4;
      const y = ((i * 23 + 5) % (D - 8)) + 4;
      P.dot(x, y, -depth / 2 - (i % 3) * 4, '#f0a35e', 3, 1);
      P.dot(x + 3, y, -depth / 2 - (i % 3) * 4, '#e07a3a', 1, 1);
    }
    // Caustics: wavy threads of light across the sand.
    for (let k = 0; k < w * d; k++) {
      const y = ((k * 37 + r[1] * 11) % (D - 4)) + 2;
      for (let x = 0; x < L; x++) if (Math.sin(x / 2.3 + k * 1.7) + Math.sin(x / 5.1 + k) > 1.3) P.top(x, y + Math.round(Math.sin(x / 3 + k) * 1.5), 1, 1, 'rgba(255,250,210,0.45)', -depth);
    }
    P.left(0, -depth, L, depth, tropic ? 'rgba(30,185,195,0.5)' : 'rgba(30,110,190,0.62)', D);
    // Shafts of light slanting down through the water.
    for (let u = 6; u < L; u += 19) for (let v = 0; v < depth; v++) P.left(u + Math.floor(v / 3), -v - 1, 3, 1, 'rgba(210,245,255,0.10)', D + 0.1);
    P.right(D, -depth, D, depth, tropic ? 'rgba(20,150,170,0.56)' : 'rgba(20,85,160,0.68)', L);
    P.top(0, 0, L, D, tropic ? 'rgba(70,215,210,0.5)' : 'rgba(50,150,215,0.62)', 0);
    P.left(0, -1, L, 1, 'rgba(235,250,255,0.85)', D);
    P.right(D, -1, D, 1, 'rgba(235,250,255,0.85)', L);
    P.right(1, -depth, 1, depth, 'rgba(235,250,255,0.45)', L);
  }

  // The surface of a pool, one of eight frames: glints drifting across and sparkles winking.
  function waterSurface(room, f, r, frame) {
    const [, , w, d] = r;
    return cached(`surf|${layoutOf(room).id}|${f}|${r}|${frame}`, () => renderSprite(w, d, 4, (P) => {
      const L = w * TU;
      const D = d * TU;
      for (let i = 0; i < w * d * 2; i++) {
        const x = ((i * 31 + frame * (1 + (i % 3))) % (L + 6)) - 3;
        const y = (i * 13 + r[1] * 7) % (D - 2);
        if (x >= 0 && x < L - 5) P.top(x, y, 4 + (i % 3), 1, 'rgba(235,250,255,0.5)', 0);
      }
      for (let i = 0; i < w * d; i++) {
        if ((i * 7 + frame) % 8 > 1) continue;
        const [sx, sy] = P.p((i * 23 + 5) % L, (i * 17 + 3) % D, 0);
        P.set(sx, sy, 'rgba(255,255,255,0.95)');
        P.set(sx - 1, sy, 'rgba(255,255,255,0.5)');
        P.set(sx + 1, sy, 'rgba(255,255,255,0.5)');
      }
    }, false));
  }

  // City clutter on a tall brick base, so a plain wall reads as lived-in: a drainpipe, an aircon
  // box, a vent, a lit window, sagging cables and a patch of ivy - picked by the rect's position
  // so the same wall always looks the same.
  function facadeDetail(P, w, d, h, seed) {
    if (h < 40) return;
    const L = w * TU;
    const D = d * TU;
    const pick = (k) => (seed * 31 + k * 17) % 97;
    const metal = { t: '#7a8091', l: '#5a6075', r: '#474c5e' };
    // Drainpipe down the front corner, with brackets.
    P.box(L - 5, D, -h, 2, 2, h - 3, metal, false);
    for (let v = 10; v < h - 6; v += 16) P.box(L - 6, D, -h + v, 4, 1, 1, '#3a3f50', false);
    // Aircon on a long wall, its pipe down to the ground.
    if (L >= 48) {
      const u = 6 + (pick(1) % Math.max(1, L - 30));
      const v = -h + 10 + (pick(2) % Math.max(1, h - 30));
      decor(P, 'aircon', u, D, v);
      P.box(u + 11, D + 1, -h + 1, 1, 1, v + h - 1, '#6a7080', false);
    }
    // A lit window on a tall wall.
    if (h >= 56 && L >= 32) {
      const u = 4 + (pick(3) % Math.max(1, L - 22));
      decor(P, 'window', u, D, 0);
      P.glow(u + 4, D + 2, -17, 10, 'rgba(255,200,120,0.3)');
    }
    // A vent grille on the side.
    if (D >= 32) {
      const u = 6 + (pick(4) % Math.max(1, D - 16));
      decor(P, 'vent', L, D - u, -h + 22);
    }
    // Cables sagging across the top of the front.
    if (L >= 32) for (let u = 0; u < L; u++) P.left(u, -7 - Math.round(3 * Math.sin((u / L) * Math.PI)), 1, 1, '#2a2b33', D + 0.5);
    // Ivy climbing from the ground.
    if (pick(5) % 2) decor(P, 'ivy', pick(6) % Math.max(1, L - 12), D, -h + 2);
  }

  // One rect of an area: its floor and, for raised areas, the brick base down to the ground.
  // Tiles open to the sky: outside, with nothing built above them.
  const exposed = (room, f, x, y) => {
    const a = layoutOf(room).areas[f];
    return a.kind !== 'room' && !layoutOf(room).tilesAt(x, y).some((t) => t.z > a.z);
  };
  const hash = (a, b) => { const v = Math.sin(a * 12.9898 + b * 78.233) * 43758.5453; return v - Math.floor(v); };

  // Ground left to the weather grows a little: moss in the joints of stone, a weed by the edge.
  function groundDetail(P, room, f, r) {
    const [x0, y0, w, d] = r;
    const T = Art.terrain();
    for (let y = y0; y < y0 + d; y++) {
      for (let x = x0; x < x0 + w; x++) {
        const floor = tileFloor(room, f, x, y);
        if (floor !== 'stone' && floor !== 'tile' && floor !== 'plank') continue;
        if (!exposed(room, f, x, y)) continue;
        const [ax, ay] = P.p((x - x0) * TU, (y - y0) * TU, 0);
        decal(P, tileAtIn(T.ground[floor], x, y), ax, ay);
      }
    }
  }

  // Snow lying, rain darkening the floor with puddles on it, fallen petals or leaves.
  function weatherFloor(P, room, f, r, weather) {
    const [x0, y0, w, d] = r;
    const lay = layoutOf(room);
    const list = Art.terrain().weather[weather];
    for (let y = y0; y < y0 + d; y++) {
      for (let x = x0; x < x0 + w; x++) {
        if (!exposed(room, f, x, y)) continue;
        const lx = (x - x0) * TU;
        const ly = (y - y0) * TU;
        if (weather === 'rain') P.top(lx, ly, TU, TU, (c) => dk(c, 0.12), 0);
        if (list) { const [ax, ay] = P.p(lx, ly, 0); decal(P, tileAtIn(list, x, y), ax, ay); }
      }
    }
    // Snow on the front lip as well, so the cover reads from the side.
    if (weather === 'snow' && lay.areas[f].kind !== 'room') {
      for (let x = x0; x < x0 + w; x++) if (exposed(room, f, x, y0 + d - 1)) P.left((x - x0) * TU, -2, TU, 3, '#e6edf8', d * TU);
      for (let y = y0; y < y0 + d; y++) if (exposed(room, f, x0 + w - 1, y)) P.right(d * TU - (y - y0) * TU, -2, TU, 3, '#cfd9ea', w * TU);
    }
  }

  function slabSprite(room, f, r, weather) {
    const a = layoutOf(room).areas[f];
    const { floor } = floorOf(room, f);
    const base = (WALLS[floorOf(room, 0).wall] || WALLS.brick).base;
    const fl = FLOORS[floor] || FLOORS.wood;
    const [, , w, d] = r;
    const stilts = a.thin && a.base === 'stilts';
    const depth = a.depth || 40;
    const h = a.kind === 'water' ? depth + SLAB : stilts ? a.z + SLAB : a.thin ? SLAB : a.z + SLAB;
    const lay = layoutOf(room);
    const wet = a.kind !== 'room' && a.kind !== 'water' ? weather || '' : '';
    return cached(`slab|${lay.id}|${f}|${r}|${floor}|${base}|${wet}`, () => renderSprite(w, d, 8, (P) => {
      if (a.kind === 'water') { waterBox(P, w, d, depth, r, floor === 'sand'); return; }
      if (a.thin) { // a floor on joists: a timber edge with a beam showing underneath
        if (stilts) stiltPosts(P, w, d, a.z);
        P.box(0, 0, -SLAB, w * TU, d * TU, SLAB, { t: fl.base, l: '#5a3a2a', r: '#432a1e' }, false);
        P.left(0, -SLAB, w * TU, 2, '#3a2418', d * TU);
        P.right(d * TU, -SLAB, d * TU, 2, '#2e1c13', w * TU);
        // Little lanterns hung under the front edge of a high outdoor deck.
        if (a.kind !== 'room' && a.z >= 40) {
          for (let u = 8; u < w * TU - 4; u += 22) {
            if (hash(r[0] * 13 + u, r[1] * 7) > 0.6) continue;
            decor(P, 'lantern', u, d * TU, 0);
            P.glow(u, d * TU + 1, -SLAB - 9, 12, 'rgba(255,200,120,0.4)');
          }
        }
        // Vines trailing off the front edges of a low outdoor deck (a high one would hang them over
        // the rooms below).
        if (a.kind !== 'room' && a.z <= 64) {
          // A vine's picture: rows from the edge down (len of them), columns from u - 1 on the
          // front, from u + 2 back along the side.
          const vine = (u, len, onLeft) => {
            const e = Art.terrain().vines[onLeft ? 'left' : 'right'][u];
            if (!e) return;
            const [img, k0, top] = e;
            const im = Art.terrainImage(img);
            const cols = tcol();
            for (let j = 0; j < im.h && top - j > -SLAB - len; j++) {
              for (let i = 0; i < im.w; i++) {
                const c = im.px[j * im.w + i];
                if (c < 0) continue;
                const k = k0 + i;
                if (onLeft) P.left(u - 1 + k, top - j, 1, 1, cols[c], d * TU + 0.5);
                else P.right(d * TU - u - 1 + k, top - j, 1, 1, cols[c], w * TU + 0.5);
              }
            }
          };
          for (let u = 3; u < w * TU - 3; u += 7) if (hash(r[0] * 31 + u, r[1]) < 0.4) vine(u, 6 + Math.floor(hash(u, r[1] + 3) * 14), true);
          for (let u = 3; u < d * TU - 3; u += 7) if (hash(r[1] * 31 + u, r[0]) < 0.4) vine(u, 6 + Math.floor(hash(u, r[0] + 5) * 14), false);
        }
      } else if (a.z > 0 && a.base === 'earth') earthFaces(P, w, d, h, floor === 'grass', floor === 'sand');
      else if (a.z > 0) {
        brickFaces(P, w, d, h, base);
        facadeDetail(P, w, d, h - SLAB, r[0] * 7 + r[1] * 13 + f);
      }
      else if (a.base === 'earth') earthFaces(P, w, d, SLAB + 6, floor === 'grass', floor === 'sand');
      else P.box(0, 0, -SLAB, w * TU, d * TU, SLAB, { t: fl.base, l: dk(fl.base, 0.3), r: dk(fl.base, 0.45) }, false);
      for (let y = 0; y < d; y++) {
        for (let x = 0; x < w; x++) {
          const id = tileFloor(room, f, r[0] + x, r[1] + y);
          floorTile(P, FLOORS[id] ? id : FLOORS[floor] ? floor : 'wood', x, y);
        }
      }
      shadeFloor(P, room, f, r);
      if (a.kind !== 'room' && a.kind !== 'water') groundDetail(P, room, f, r);
      if (wet) weatherFloor(P, room, f, r, wet);
      // A lit lip along the front edges, so each layer reads as separate.
      P.left(0, -2, w * TU, 2, lt(fl.base, 0.2), d * TU);
      P.right(d * TU, -2, d * TU, 2, lt(fl.base, 0.1), w * TU);
      // A solid layer is cut into rects, one sprite each: where the same layer carries on behind or
      // beside this rect there is no dark edge, so blocks laid next to each other read as one piece.
      if (!a.thin && a.kind !== 'water') {
        const [x0, y0] = r;
        const joins = (x, y) => tileIndex(room, x, y, f) >= 0;
        const face = a.z > 0 ? h : a.base === 'earth' ? SLAB + 6 : SLAB;
        P.keepEdge(() => {
          for (let y = 0; y < d; y++) if (joins(x0 - 1, y0 + y)) P.top(0, y * TU, 2, TU, '#fff', 0);
          for (let x = 0; x < w; x++) if (joins(x0 + x, y0 - 1)) P.top(x * TU, 0, TU, 2, '#fff', 0);
          if (joins(x0 - 1, y0 + d - 1)) P.left(0, -face + 1, 2, face - 1, '#fff', d * TU);
          if (joins(x0 + w - 1, y0 - 1)) P.right(2, -face + 1, 2, face - 1, '#fff', w * TU);
        });
      }
      // An arch under a base that has no street in front of it.
      if (a.z > 0 && !a.thin && !layoutOf(room).areas[0].rects.some((s) => s[1] === r[1] + d || s[0] === r[0] + w)) {
        const D = d * TU;
        const R = Math.min(10, D / 2 - 4);
        const leg = h - 16 - R;
        for (let u = Math.ceil(D / 2 - R); u < D / 2 + R; u++) {
          const top = leg + Math.sqrt(Math.max(0, R * R - (u + 0.5 - D / 2) ** 2));
          P.right(D - u, -h, 1, top, dk(base, 0.6), w * TU);
        }
      }
    }, false, h));
  }

  function wallSprite(room, f, wall) {
    const [plane, , from, to, h] = wall;
    const wallId = wall[6] || floorOf(room, f).wall;
    const w = WALLS[wallId] || WALLS.plum;
    const L = (to - from) * TU;
    // Timber framing: a cap along the top and a post at the open end.
    const cap = w.cap || '#6e4a32';
    return cached(`wall|${f}|${wall}|${wallId}`, () => renderSprite(plane === 'y' ? to - from : 1, plane === 'y' ? 1 : to - from + 1, h + 6, (P) => {
      if (w.glass) {
        const bar = { t: lt(w.trim, 0.2), l: w.trim, r: dk(w.trim, 0.2) };
        if (plane === 'y') {
          P.left(0, 0, L, h, w.base, 0);
          for (let u = 0; u <= L; u += TU) P.box(Math.min(u, L - 2), -2, 0, 2, 2, h, bar, false);
          for (const v of [0, h / 2, h - 2]) P.box(0, -2, v, L, 2, 2, bar, false);
          for (let u = 4; u < L; u += TU) P.left(u, h / 2 + 6, 1, 10, 'rgba(255,255,255,0.4)', 0.5);
        } else {
          P.right(L, 0, L, h, w.base, 0);
          for (let u = 0; u <= L; u += TU) P.box(-2, Math.min(u, L - 2), 0, 2, 2, h, bar, false);
          for (const v of [0, h / 2, h - 2]) P.box(-2, 0, v, 2, L, 2, bar, false);
          for (let u = 4; u < L; u += TU) P.right(L - u, h / 2 + 6, 1, 10, 'rgba(255,255,255,0.4)', 0.5);
        }
        return;
      }
      if (plane === 'y') { // plane y = 0 in local space, running along x
        P.box(0, -5, 0, L, 5, h, { t: lt(w.trim, 0.25), l: w.base, r: w.trim }, false);
        wallPattern(P, wallId, L, 'y');
        P.left(0, 0, L, 5, w.trim, 0);
        P.left(0, 5, L, 1, lt(w.trim, 0.2), 0);
        P.left(0, 22, L, 2, dk(w.base, 0.14), 0);
        P.left(0, 24, L, 1, lt(w.base, 0.12), 0);
        P.left(0, 0, 3, h, dk(w.base, 0.12), 0);
        P.box(L - 4, -1, 0, 4, 2, h, cap, false);
        P.box(-1, -6, h, L + 1, 7, 3, { t: lt(cap, 0.15), l: cap, r: dk(cap, 0.25) }, false);
      } else { // plane x = 0, running along y
        P.box(-5, -5, 0, 5, L + 5, h, { t: lt(w.trim, 0.25), l: w.trim, r: dk(w.base, 0.08) }, false);
        wallPattern(P, wallId, L, 'x');
        P.right(L, 0, L, 5, w.trim, 0);
        P.right(L, 5, L, 1, lt(w.trim, 0.15), 0);
        P.right(L, 22, L, 2, dk(w.base, 0.2), 0);
        P.right(L, 24, L, 1, lt(w.base, 0.06), 0);
        P.box(-1, L - 4, 0, 2, 4, h, dk(cap, 0.1), false);
        P.box(-6, -6, h, 7, L + 6, 3, { t: lt(cap, 0.15), l: dk(cap, 0.1), r: dk(cap, 0.3) }, false);
      }
    }, false));
  }

  // One stair tile: four treads climbing the way the flight goes, from half a rise below the
  // tile's height to half a rise above, so neighbouring tiles and the floors at each end meet in an
  // even run of steps. Solid steps are stone built up from the ground; open ones are metal treads
  // on a stringer.
  function stairSprite(c, room) {
    if (c.style === 'spiral') return spiralSprite(c);
    const h = c.z - c.base;
    const fl = FLOORS[floorOf(room, c.f).floor] || FLOORS.stone;
    const base = (WALLS[floorOf(room, 0).wall] || WALLS.brick).base;
    const up = c.up || -1;
    const [lo, hi] = (c.span || [c.z - c.rise / 2, c.z + c.rise / 2]).map((v) => v - c.z);
    const TREADS = Math.max(3, Math.min(6, Math.round((hi - lo) / 7)));
    return cached(`stair|${c.style}|${c.dir}|${up}|${h}|${lo}|${hi}|${fl.base}|${base}`, () => renderSprite(1, 1, 16 + hi, (P) => {
      const D = TU / TREADS;
      // Tread i (0 = lowest) as [u, height]: u is its start along the climb axis.
      const treads = Array.from({ length: TREADS }, (_, i) => [up > 0 ? i * D : TU - (i + 1) * D, lo + ((hi - lo) * (i + 1)) / TREADS]);
      // Back to front, so nearer treads paint over the ones behind.
      treads.sort((a, b) => a[0] - b[0]);
      const at = (u, z0, hh, col, rim) => (c.dir === 'x' ? P.box(u, 0, z0, D, TU, hh, col, rim) : P.box(0, u, z0, TU, D, hh, col, rim));
      if (c.style === 'solid') {
        const stone = { t: lt(fl.base, 0.08), l: base, r: dk(base, 0.32) };
        for (const [u, z1] of treads) at(u, -h, z1 + h, stone, false);
        for (const [u, z1] of treads) {
          // A worn lit nosing on each tread.
          if (c.dir === 'x') P.top(up > 0 ? u : u + D - 1, 0, 1, TU, lt(fl.base, 0.3), z1);
          else P.top(0, up > 0 ? u : u + D - 1, TU, 1, lt(fl.base, 0.3), z1);
        }
        return;
      }
      const metal = { t: '#8a92aa', l: '#555c72', r: '#41475a' };
      // Stringer along the open side, sloping with the treads.
      for (const [u, z1] of treads) {
        if (c.dir === 'x') P.box(u, TU - 2, z1 - 6, D, 2, 5, '#3a3f50', false);
        else P.box(TU - 2, u, z1 - 6, 2, D, 5, '#3a3f50', false);
      }
      for (const [u, z1] of treads) at(u, z1 - 2, 2, metal, true);
    }, false, Math.max(h, -lo) + 8));
  }

  // A spiral stair in one tile: wooden treads winding round an iron pole from the bottom landing's
  // side up to the top landing's side, with a rail following them round.
  function spiralSprite(c) {
    const total = c.rise * 2;
    const [fx, fy] = c.from;
    const [tx, ty] = c.to;
    return cached(`spiral|${c.rise}|${fx - c.x},${fy - c.y}|${tx - c.x},${ty - c.y}`, () => renderSprite(1, 1, 24 + c.rise, (P) => {
      const a0 = Math.atan2(fy - c.y, fx - c.x);
      const a1 = Math.atan2(ty - c.y, tx - c.x);
      let sweep = (((a1 - a0) % (Math.PI * 2)) + Math.PI * 2) % (Math.PI * 2);
      if (sweep < Math.PI / 2) sweep += Math.PI * 2;
      if (total > 80) sweep += Math.PI * 2;
      const n = Math.max(6, Math.round(total / 6));
      const treads = Array.from({ length: n }, (_, i) => {
        const a = a0 + (sweep * (i + 0.5)) / n;
        return { a, z: -c.rise + (total * (i + 1)) / n, x: 8 + Math.cos(a) * 4.5, y: 8 + Math.sin(a) * 4.5 };
      });
      const wood = { t: '#b07a4a', l: '#8a5a36', r: '#6e4428' };
      const tread = (t) => {
        P.box(t.x - 3, t.y - 3, t.z - 2, 6, 6, 2, wood, false);
        const rx = 8 + Math.cos(t.a) * 7;
        const ry = 8 + Math.sin(t.a) * 7;
        P.box(rx - 0.5, ry - 0.5, t.z, 1, 1, 11, '#5a6075', false);
        P.box(rx - 1, ry - 1, t.z + 11, 2, 2, 1, '#8a92aa', false);
      };
      const behind = treads.filter((t) => t.x + t.y < 16).sort((p, q) => (p.x + p.y) - (q.x + q.y) || p.z - q.z);
      const before = treads.filter((t) => t.x + t.y >= 16).sort((p, q) => (p.x + p.y) - (q.x + q.y) || p.z - q.z);
      behind.forEach(tread);
      P.box(7, 7, -c.rise, 2, 2, total + 14, { t: '#9aa3b2', l: '#5a6075', r: '#41475a' }, false);
      P.box(6.5, 6.5, c.rise + 13, 3, 3, 2, '#e8b13a', false);
      before.forEach(tread);
    }, false, c.rise + 8));
  }

  // A run of railing along one edge of a tile: posts and a top bar, maybe hung with fairy lights.
  function railSprite(room, f, plane, lights, k) {
    const w = WALLS[floorOf(room, f).wall] || WALLS.navy;
    const bulbs = ['#ffd65a', '#ff8fb1', '#7ad1ff', '#9dff8a'];
    return cached(`rail|${plane}|${w.base}|${lights ? k % 4 : '-'}`, () => renderSprite(1, 1, 18, (P) => {
      const c = lt(w.base, 0.15);
      const at = (u, z) => (plane === 'y' ? [u, -1, z] : [-1, u, z]);
      if (plane === 'y') {
        for (const u of [1, 8]) P.box(u, -2, 0, 2, 2, 14, c, false);
        P.box(0, -2, 13, TU, 2, 2, lt(c, 0.2), false);
        P.box(0, -2, 6, TU, 2, 1, c, false);
      } else {
        for (const u of [1, 8]) P.box(-2, u, 0, 2, 2, 14, c, false);
        P.box(-2, 0, 13, 2, TU, 2, lt(c, 0.2), false);
        P.box(-2, 0, 6, 2, TU, 1, c, false);
      }
      if (lights) {
        for (const [u, z, i] of [[3, 12, 0], [8, 11, 1], [13, 12, 2]]) {
          P.dot(...at(u, z), `*${bulbs[(k + i) % 4]}`, 1, 2);
          P.glow(...at(u, z - 1), 5, 'rgba(255,214,120,0.28)');
        }
      }
    }, false));
  }

  // Everything that needs depth sorting, as boxes in tile space with z in world units.
  function sceneItems(room, s) {
    const L = layoutOf(room);
    const items = [];
    const e = 0.02;
    const C = cells(room);
    L.areas.forEach((a, f) => {
      for (const r of a.rects) {
        const [x, y, w, d] = r;
        const z0 = a.kind === 'water' ? a.z - (a.depth || 40) - SLAB : a.thin ? a.z - SLAB : -SLAB;
        items.push({ x0: x, y0: y, x1: x + w - e, y1: y + d - e, z0, z1: a.z, sprite: () => slabSprite(room, f, r, s(-1).weather), wx: x * TU, wy: y * TU, wz: a.z });
        if (a.kind === 'water') items.push({ x0: x, y0: y, x1: x + w - e, y1: y + d - e, z0: a.z - 0.02, z1: a.z - 0.001, sprite: () => waterSurface(room, f, r, (s(-1).frame || 0) % 8), wx: x * TU, wy: y * TU, wz: a.z });
      }
      for (const wall of a.walls) {
        if (wall[5]) continue;
        const [plane, at, from, to, h] = wall;
        const box = plane === 'y' ? { x0: from, x1: to, y0: at - 0.3, y1: at - e } : { x0: at - 0.3, x1: at - e, y0: from, y1: to };
        items.push({ ...box, z0: a.z, z1: a.z + h, sprite: () => wallSprite(room, f, wall), wx: (plane === 'y' ? from : at) * TU, wy: (plane === 'y' ? at : from) * TU, wz: a.z });
      }
      if (a.rails.length) {
        // A railing on each edge it was put on that is still open: not inside the area, not along
        // a wall, and not where a neighbouring floor or the top of a flight meets it.
        const inside = (x, y) => a.rects.some((r) => x >= r[0] && x < r[0] + r[2] && y >= r[1] && y < r[1] + r[3]);
        const onWall = (plane, at, u) => a.walls.some((w) => !w[5] && w[0] === plane && w[1] === at && u >= w[2] && u < w[3]);
        const meets = (x, y) => (C.at.get(`${x},${y}`) || []).some((c) => Math.abs(c.z - a.z) <= 20) || L.higher(x, y, a.z);
        let k = 0;
        for (const [plane, edge, u] of a.rails) {
          const [p, q] = edgeSides(plane, edge, u);
          const [ix, iy] = inside(p[0], p[1]) ? p : q;
          const [ox, oy] = ix === p[0] && iy === p[1] ? q : p;
          if (inside(ox, oy) || onWall(plane, edge, u) || meets(ox, oy)) continue;
          const n = k++;
          if (plane === 'y') items.push({ x0: u, x1: u + 1, y0: edge - 0.1, y1: edge - e / 2, z0: a.z, z1: a.z + 16, sprite: () => railSprite(room, f, 'y', a.lights, n), wx: u * TU, wy: edge * TU, wz: a.z });
          else items.push({ x0: edge - 0.1, x1: edge - e / 2, y0: u, y1: u + 1, z0: a.z, z1: a.z + 16, sprite: () => railSprite(room, f, 'x', a.lights, n), wx: edge * TU, wy: u * TU, wz: a.z });
        }
      }
    });
    for (const c of cells(room).list) {
      if (c.kind !== 'stair') continue;
      const z0 = c.style === 'solid' ? c.base : c.z - c.rise;
      items.push({ x0: c.x, y0: c.y, x1: c.x + 1 - e, y1: c.y + 1 - e, z0, z1: c.span ? c.span[1] : c.z + c.rise / 2, sprite: () => stairSprite(c, room), wx: c.x * TU, wy: c.y * TU, wz: c.z, stair: c });
    }
    room.objects.forEach((o, i) => {
      const def = OBJECTS[o.type];
      if (!def) return;
      const z = floorZ(room, o.f || 0);
      const sprite = () => objectSprite(o.type, o.flip, s(i));
      if (def.wall) {
        const box = o.flip ? { x0: o.x - 0.01, x1: o.x, y0: o.y, y1: o.y + def.w } : { y0: o.y - 0.01, y1: o.y, x0: o.x, x1: o.x + def.w };
        items.push({ ...box, z0: z + 1, z1: z + (def.top || 60), sprite, wx: o.x * TU, wy: o.y * TU, wz: z, obj: i });
        return;
      }
      const fp = footprint(o);
      items.push({ x0: fp.x, y0: fp.y, x1: fp.x + fp.w, y1: fp.y + fp.d, z0: z + (def.flat ? 0 : 0.02), z1: z + (def.flat ? 0.01 : def.h), sprite, wx: o.x * TU, wy: o.y * TU, wz: z, obj: i });
    });
    return items;
  }

  // Back to front: A is drawn first when it lies wholly behind or below B and B is not behind A.
  const SEP_E = 1e-6;
  const sep = (a, b) => a.x1 <= b.x0 + SEP_E || a.y1 <= b.y0 + SEP_E || a.z1 <= b.z0 + SEP_E;
  const drawnBefore = (b, a) => sep(b, a) && !sep(a, b);
  const outerOrder = (a, b) => (a.z0 - b.z0) || ((a.x0 + a.y0) - (b.x0 + b.y0));
  function sortItems(items) {
    const out = [];
    const mark = new Set();
    const visit = (a) => {
      if (mark.has(a)) return;
      mark.add(a);
      for (const b of items) if (b !== a && drawnBefore(b, a)) visit(b);
      out.push(a);
    };
    [...items].sort(outerOrder).forEach(visit);
    return out;
  }

  // sortItems(scenery + extra), without comparing all the scenery with itself every frame: its own
  // order only changes with the room, so what must come before each piece is worked out once per
  // room state, and each frame only the few moving things (characters, chests, ghosts) are
  // compared with the rest. Same walk in the same order, so exactly the same result.
  let ORDER = { key: '', n: 0, before: null, outer: null };
  function sortScene(room, items, extra) {
    const n = items.length;
    const key = `${layoutOf(room).id}|${JSON.stringify(room.objects)}`;
    if (ORDER.key !== key || ORDER.n !== n) {
      const before = items.map((a) => {
        const list = [];
        items.forEach((b, j) => { if (b !== a && drawnBefore(b, a)) list.push(j); });
        return list;
      });
      const outer = items.map((_, i) => i).sort((i, j) => outerOrder(items[i], items[j]));
      ORDER = { key, n, before, outer };
    }
    const all = items.concat(extra);
    const out = [];
    const mark = new Uint8Array(all.length);
    const visit = (i) => {
      if (mark[i]) return;
      mark[i] = 1;
      const a = all[i];
      if (i < n) {
        for (const j of ORDER.before[i]) visit(j);
        for (let k = n; k < all.length; k++) if (drawnBefore(all[k], a)) visit(k);
      } else {
        for (let j = 0; j < all.length; j++) if (j !== i && drawnBefore(all[j], a)) visit(j);
      }
      out.push(a);
    };
    // The same stable sort as sortItems: the moving things slot in after scenery that sorts level.
    const moving = extra.map((_, k) => n + k).sort((i, j) => outerOrder(all[i], all[j]));
    let m = 0;
    for (const i of ORDER.outer) {
      while (m < moving.length && outerOrder(all[moving[m]], all[i]) < 0) visit(moving[m++]);
      visit(i);
    }
    while (m < moving.length) visit(moving[m++]);
    return out;
  }

  function blit(ctx, room, sp, wx, wy, wz, z) {
    const p = project(room, wx, wy, wz);
    ctx.drawImage(sp.canvas, Math.round((p.x - sp.ax) * z), Math.round((p.y - sp.ay) * z), sp.canvas.width * z, sp.canvas.height * z);
  }
  function glows(ctx, room, sp, wx, wy, wz, z, alpha = 1) {
    if (!sp.glows.length) return;
    const p = project(room, wx, wy, wz);
    ctx.save();
    ctx.globalCompositeOperation = 'lighter';
    ctx.globalAlpha = alpha;
    for (const g of sp.glows) {
      const x = (p.x - sp.ax + g.x) * z;
      const y = (p.y - sp.ay + g.y) * z;
      bloom(ctx, x, y, g.r * z, g.c, g.pool);
    }
    ctx.restore();
  }
  function bloom(ctx, x, y, r, c, pool) {
    ctx.save();
    ctx.translate(x, y);
    if (pool) ctx.scale(1, 0.5);
    const grad = ctx.createRadialGradient(0, 0, 0, 0, 0, r);
    grad.addColorStop(0, c);
    grad.addColorStop(1, 'rgba(0,0,0,0)');
    ctx.fillStyle = grad;
    ctx.fillRect(-r, -r, r * 2, r * 2);
    ctx.restore();
  }

  // Light by the hour and the weather. After dark (and at dusk, and under rain) the room is lit with
  // a light map: everything sinks to a cool ambient colour, and every lamp, screen and lit room
  // gives back a warm circle of its own light, falling off with distance; the edges sink into a
  // vignette. The day keeps its own colours, with a warm wash late in the afternoon.
  function lightFor(hour, weather) {
    let L;
    if (hour >= 20 || hour < 5) L = { ambient: [62, 70, 128], glow: 0.9, indoor: 1, vignette: 0.45, reach: 1 };
    else if (hour >= 18 || hour < 6) L = { ambient: [205, 150, 170], glow: 0.8, indoor: 0.5, vignette: 0.25, reach: 0.7, warm: 'rgba(255,130,70,0.08)' };
    else if (hour >= 16) L = { warm: 'rgba(255,170,90,0.08)', sun: 'rgba(255,236,200,0.12)', glow: 0.9 };
    else L = { sun: 'rgba(255,250,232,0.16)', glow: 0.6 };
    if (weather === 'rain') {
      const a = L.ambient ? L.ambient.map((v, i) => v * [0.82, 0.86, 0.92][i]) : [222, 228, 240];
      L = { ...L, sun: null, ambient: a, indoor: Math.max(L.indoor || 0, 0.35), vignette: Math.max(L.vignette || 0, L.ambient ? 0.3 : 0.12), reach: L.reach || 0.5, glow: (L.glow || 0.75) + 0.2 };
    }
    if (weather === 'snow') {
      if (L.ambient) L = { ...L, ambient: L.ambient.map((v) => Math.min(255, v + 18)) };
      else L = { ...L, sky: ['rgba(225,235,255,0.12)', 'rgba(200,215,245,0.06)'] };
    }
    // The skies from the recruit machine are night things: under them the day goes dark as an evening
    // would, so what was pulled shows whatever the hour. The aurora's dark is greener, with its own
    // green light falling from above.
    const deep = hour >= 20 || hour < 5;
    if (weather === 'aurora') {
      L = { ambient: deep ? [50, 92, 112] : [76, 112, 140], glow: 0.9, indoor: deep ? 1 : 0.7, vignette: deep ? 0.45 : 0.35, reach: 1, sky: ['rgba(120,255,190,0.12)', 'rgba(120,255,190,0)'] };
    }
    if (weather === 'fireflies' && !deep) L = { ambient: [98, 100, 152], glow: 0.9, indoor: 0.8, vignette: 0.38, reach: 0.9 };
    // Fireworks: a deep night. The full moon: a bright, silver one. Bats: a purple one.
    if (weather === 'fireworks') L = { ambient: deep ? [54, 58, 112] : [70, 74, 128], glow: 0.9, indoor: deep ? 1 : 0.8, vignette: 0.42, reach: 1 };
    if (weather === 'fullmoon') L = { ambient: deep ? [96, 108, 158] : [106, 116, 164], glow: 0.9, indoor: deep ? 0.9 : 0.7, vignette: 0.32, reach: 0.9, sky: ['rgba(255,246,214,0.1)', 'rgba(255,246,214,0)'] };
    if (weather === 'bats') L = { ambient: deep ? [74, 54, 112] : [90, 68, 128], glow: 0.9, indoor: deep ? 1 : 0.8, vignette: 0.45, reach: 1, sky: ['rgba(170,100,220,0.12)', 'rgba(170,100,220,0)'] };
    // Meteors and the Milky Way: a clear, deep blue night. Sky lanterns: a warm one. The UFO: a green one.
    if (weather === 'meteors' || weather === 'milkyway') L = { ambient: deep ? [52, 60, 118] : [68, 76, 134], glow: 0.9, indoor: deep ? 1 : 0.8, vignette: 0.42, reach: 1, sky: ['rgba(190,180,255,0.1)', 'rgba(190,180,255,0)'] };
    if (weather === 'lanterns') L = { ambient: deep ? [96, 72, 92] : [108, 84, 104], glow: 0.95, indoor: deep ? 1 : 0.8, vignette: 0.38, reach: 1, sky: ['rgba(255,170,80,0.12)', 'rgba(255,170,80,0)'] };
    if (weather === 'ufo') L = { ambient: deep ? [56, 88, 96] : [70, 102, 112], glow: 0.9, indoor: deep ? 1 : 0.8, vignette: 0.42, reach: 1, sky: ['rgba(140,255,190,0.1)', 'rgba(140,255,190,0)'] };
    return L;
  }

  const rgbaParts = (c) => (c.match(/[\d.]+/g) || []).map(Number);
  const mix = (a, k) => `rgb(${a.map((v) => Math.round(Math.min(255, v * k))).join(',')})`;
  // Brighten what is drawn (and only that) by screening a colour over it.
  let SUNMAP = null;
  function screenOver(ctx, color) {
    const W = ctx.canvas.width;
    const H = ctx.canvas.height;
    if (!SUNMAP || SUNMAP.width !== W || SUNMAP.height !== H) SUNMAP = makeCanvas(W, H);
    const g = SUNMAP.getContext('2d');
    g.setTransform(1, 0, 0, 1, 0, 0);
    g.globalCompositeOperation = 'copy';
    g.fillStyle = color;
    g.fillRect(0, 0, W, H);
    g.globalCompositeOperation = 'destination-in';
    g.drawImage(ctx.canvas, 0, 0);
    ctx.save();
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.globalCompositeOperation = 'screen';
    ctx.drawImage(SUNMAP, 0, 0);
    ctx.restore();
  }
  let LIGHTMAP = null;
  function applyLightmap(ctx, room, z, lights, light) {
    const W = ctx.canvas.width;
    const H = ctx.canvas.height;
    if (!LIGHTMAP || LIGHTMAP.width !== W || LIGHTMAP.height !== H) LIGHTMAP = makeCanvas(W, H);
    const g = LIGHTMAP.getContext('2d');
    g.setTransform(1, 0, 0, 1, 0, 0);
    g.globalCompositeOperation = 'source-over';
    g.globalAlpha = 1;
    // Ambient, a touch brighter up top where the sky reaches.
    const amb = g.createLinearGradient(0, 0, 0, H);
    amb.addColorStop(0, mix(light.ambient, 1.12));
    amb.addColorStop(1, mix(light.ambient, 0.86));
    g.fillStyle = amb;
    g.fillRect(0, 0, W, H);
    g.setTransform(ctx.getTransform());
    g.globalCompositeOperation = 'lighter';
    // Lit rooms: a broad warm light over every indoor floor.
    if (light.indoor) {
      layoutOf(room).areas.forEach((a) => {
        if (a.kind !== 'room') return;
        for (const [x, y, w, d] of a.rects) {
          const p = project(room, (x + w / 2) * TU, (y + d / 2) * TU, a.z + 24);
          bloom(g, p.x * z, p.y * z, Math.max(w, d) * TU * 1.05 * z, `rgba(255,196,128,${0.85 * light.indoor})`, false);
        }
      });
    }
    // Every glow in the scene is a light: wider and stronger than its bloom.
    for (const [sp, it] of lights) {
      const p = project(room, it.wx, it.wy, it.wz);
      for (const gl of sp.glows) {
        const [r, gg, b, a = 1] = rgbaParts(gl.c);
        const x = (p.x - sp.ax + gl.x) * z;
        const y = (p.y - sp.ay + gl.y) * z;
        bloom(g, x, y, gl.r * z * (gl.pool ? 1.6 : 2.4), `rgba(${r},${gg},${b},${Math.min(1, a * 2 * light.reach)})`, gl.pool);
      }
    }
    g.setTransform(1, 0, 0, 1, 0, 0);
    if (light.vignette) {
      const v = g.createRadialGradient(W / 2, H * 0.55, Math.min(W, H) * 0.22, W / 2, H * 0.55, Math.max(W, H) * 0.72);
      v.addColorStop(0, 'rgba(0,0,0,0)');
      v.addColorStop(1, `rgba(0,0,0,${light.vignette})`);
      g.globalCompositeOperation = 'source-over';
      g.fillStyle = v;
      g.fillRect(0, 0, W, H);
    }
    // Only over what is drawn, then multiplied in.
    g.globalCompositeOperation = 'destination-in';
    g.drawImage(ctx.canvas, 0, 0);
    ctx.save();
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.globalCompositeOperation = 'multiply';
    ctx.drawImage(LIGHTMAP, 0, 0);
    ctx.restore();
  }

  // Falling weather, worked out from the clock alone: each particle loops from up high down to a
  // random tile open to the sky, and rain splashes where it lands.
  const SKY = new Map();
  function skyTiles(room) {
    const lay = layoutOf(room);
    if (!SKY.has(lay.id)) {
      const out = [];
      lay.areas.forEach((a, f) => a.rects.forEach(([x0, y0, w, d]) => {
        for (let y = y0; y < y0 + d; y++) for (let x = x0; x < x0 + w; x++) if (exposed(room, f, x, y)) out.push({ x, y, z: a.z });
      }));
      if (SKY.size > 20) SKY.clear();
      SKY.set(lay.id, out);
    }
    return SKY.get(lay.id);
  }
  // Little drawn pieces for blossom and leaves, a few turns of each as they tumble.
  // p/P: petal and its shade; l/L: leaf and its shade; s: stem.
  // Falling petals and leaves: four shapes each, in three colourings (src/art).
  function drawPiece(ctx, kind, turn, flip, colouring, x, y, z) {
    const shapes = Art.terrain().pieces[kind];
    const [img, x0, y0, W, H] = shapes[turn % shapes.length][colouring];
    const im = Art.terrainImage(img);
    const cols = tcol();
    for (let j = 0; j < H; j++) {
      for (let i = 0; i < W; i++) {
        const ii = i - x0;
        const jj = j - y0;
        const c = ii >= 0 && jj >= 0 && ii < im.w && jj < im.h ? im.px[jj * im.w + ii] : -1;
        if (c < 0) continue;
        ctx.fillStyle = cols[c];
        ctx.fillRect((x + (flip ? W - 1 - i : i)) * z, (y + j) * z, z, z);
      }
    }
  }

  const FALL = {
    rain: { n: 2.6, T: 0.5, H: 120, cols: ['rgba(190,210,255,0.55)'] },
    snow: { n: 1.1, T: 7, H: 130, cols: ['rgba(255,255,255,0.95)', 'rgba(230,238,255,0.85)'] },
    petals: { n: 0.7, T: 8, H: 140, cols: [] },
    leaves: { n: 0.5, T: 9, H: 140, cols: [] },
  };
  // The aurora: two curtains of light up behind the house, swaying, brighter in streaks. Drawn under
  // what is already there (destination-over), so it shows only round the house, as a sky would. In
  // columns 2 fine pixels wide, each a bright hem at its foot, then green, blue and violet going up.
  const CURTAINS = [
    { foot: 0.3, tall: 0.2, ph: 0, k: 1 },
    { foot: 0.2, tall: 0.14, ph: 2.1, k: 0.6 },
  ];
  // The colour of each part of a curtain, and where it runs (shares of the curtain, from the foot up).
  const AURORA = [
    [170, 255, 205, 0.75, 0, 0.1],
    [80, 232, 160, 0.42, 0.1, 0.45],
    [70, 170, 205, 0.24, 0.45, 0.78],
    [150, 110, 232, 0.14, 0.78, 1],
  ];
  function drawAurora(ctx, z, time) {
    const w = Math.ceil(ctx.canvas.width / z);
    const h = Math.ceil(ctx.canvas.height / z);
    ctx.save();
    ctx.globalCompositeOperation = 'destination-over';
    for (const c of CURTAINS) {
      for (let x = 0; x < w; x += 2) {
        const e = Math.min(1, x / (w * 0.3), (w - x) / (w * 0.3));
        const edge = e * e;
        const ray = 0.55 + 0.45 * Math.sin(x * 0.21 + time * 0.8 + Math.sin(x * 0.06 + time * 0.25 + c.ph) * 2);
        const a = Math.round(ray * edge * c.k * 8) / 8;
        if (a <= 0) continue;
        const sway = Math.sin(x * 0.018 + time * 0.12 + c.ph) * 0.6 + Math.sin(x * 0.047 - time * 0.07 + c.ph * 2) * 0.4;
        const foot = Math.round(h * (c.foot + sway * 0.05));
        const tall = Math.round(h * c.tall * (0.75 + 0.25 * Math.sin(x * 0.031 + time * 0.2 + c.ph)));
        for (const [r, g, b, k, lo, hi] of AURORA) {
          const y0 = foot - Math.round(tall * hi);
          const y1 = foot - Math.round(tall * lo);
          if (y1 <= y0) continue;
          ctx.fillStyle = `rgba(${r},${g},${b},${k * a})`;
          ctx.fillRect(x * z, y0 * z, 2 * z, (y1 - y0) * z);
        }
      }
    }
    ctx.restore();
  }

  // Fireflies: little lights drifting low over the open ground, each over one spot for a while and then
  // another, blinking slowly; the bloom after makes them glow.
  function drawFireflies(ctx, room, z, time) {
    const sky = skyTiles(room);
    if (!sky.length) return;
    const count = Math.min(64, Math.max(8, Math.round(sky.length * 0.5)));
    ctx.save();
    for (let i = 0; i < count; i++) {
      const run = time / 14 + hash(i, 7);
      const n = Math.floor(run);
      const t = run - n;
      const blink = Math.min(1, Math.max(0, Math.sin(time * (1.3 + hash(i, 9)) + i * 2.1) * 0.8 + 0.4));
      const a = Math.round(blink * Math.min(1, t / 0.1, (1 - t) / 0.1) * 4) / 4;
      if (a <= 0) continue;
      const cell = sky[Math.floor(hash(i * 31 + n, 1) * sky.length)];
      const sp = 0.6 + hash(i, 8) * 0.6;
      const x = (cell.x + 0.5 + Math.sin(time * 0.5 * sp + i * 1.7) * 0.45) * TU;
      const y = (cell.y + 0.5 + Math.cos(time * 0.37 * sp + i * 2.3) * 0.45) * TU;
      const up = 5 + 9 * (0.5 + 0.5 * Math.sin(time * 0.8 * sp + i));
      const p = project(room, x, y, cell.z + up);
      const px = Math.round(p.x) * z;
      const py = Math.round(p.y) * z;
      // A cross of light round a core of 2 x 2, fainter further out.
      ctx.globalAlpha = a;
      for (const [r, col] of FIREFLY) {
        ctx.fillStyle = col;
        ctx.fillRect(px - r * z, py, (2 + 2 * r) * z, 2 * z);
        if (r) ctx.fillRect(px, py - r * z, 2 * z, (2 + 2 * r) * z);
      }
    }
    ctx.restore();
  }
  const FIREFLY = [[2, 'rgba(255,196,70,0.18)'], [1, 'rgba(255,222,110,0.45)'], [0, '#fdffc4']];

  // Fireworks: shells going up behind the house and bursting into rings of sparks that spread, sag and
  // fade, a few at a time, each its own colour. Drawn under what is there, like the aurora, in 2 x 2
  // fine pixels.
  const FIREWORK = [[255, 112, 104], [255, 210, 102], [122, 214, 255], [188, 136, 255], [132, 255, 168], [255, 146, 214]];
  function drawFireworks(ctx, z, time) {
    const w = Math.ceil(ctx.canvas.width / z);
    const h = Math.ceil(ctx.canvas.height / z);
    ctx.save();
    ctx.globalCompositeOperation = 'destination-over';
    for (let i = 0; i < 5; i++) {
      const T = 3.2 + hash(i, 3) * 1.6;
      const run = time / T + hash(i, 4);
      const n = Math.floor(run);
      const t = run - n;
      const cx = Math.round(w * (0.1 + 0.8 * hash(i * 13 + n, 1)));
      const cy = Math.round(h * (0.1 + 0.2 * hash(i * 17 + n, 2)));
      const [r, g, b] = FIREWORK[Math.floor(hash(i * 7 + n, 5) * FIREWORK.length)];
      if (t < 0.22) {
        // Going up: a bright head and a short warm trail.
        const y = Math.round(cy + h * 0.4 * (1 - t / 0.22));
        ctx.fillStyle = 'rgba(255,236,200,0.9)';
        ctx.fillRect(cx * z, y * z, 2 * z, 2 * z);
        ctx.fillStyle = 'rgba(255,190,130,0.35)';
        ctx.fillRect(cx * z, (y + 2) * z, 2 * z, 4 * z);
        continue;
      }
      const k = (t - 0.22) / 0.78;
      const a = Math.round((1 - k) * 8) / 8;
      if (a <= 0) continue;
      const R = (4 + 15 * Math.sqrt(k)) * (0.75 + 0.5 * hash(i + n, 6));
      const drop = Math.round(k * k * 8);
      const spin = hash(i, n) * 6.283;
      for (let j = 0; j < 14; j++) {
        const ang = (j / 14) * 6.283 + spin;
        const dx = Math.cos(ang);
        const dy = Math.sin(ang);
        ctx.fillStyle = `rgba(${r},${g},${b},${a})`;
        ctx.fillRect(Math.round(cx + dx * R) * z, Math.round(cy + dy * R * 0.9 + drop) * z, 2 * z, 2 * z);
        ctx.fillStyle = `rgba(${r},${g},${b},${a * 0.4})`;
        ctx.fillRect(Math.round(cx + dx * R * 0.65) * z, Math.round(cy + dy * R * 0.585 + drop * 0.6) * z, 2 * z, 2 * z);
      }
      if (k < 0.12) {
        ctx.fillStyle = 'rgba(255,250,230,0.85)';
        ctx.fillRect((cx - 1) * z, (cy - 1) * z, 4 * z, 4 * z);
      }
    }
    ctx.restore();
  }

  // The full moon: a big round moon up behind the house to the right, its seas a shade darker, a soft
  // halo round it and a few stars twinkling. Drawn under what is there, front to back.
  const MOON = { lit: '#fff6d8', sea: 'rgba(222,206,160,0.9)', halo: ['rgba(255,244,210,0.16)', 'rgba(255,244,210,0.08)'] };
  const MOON_SEAS = [[-0.35, -0.25, 0.28], [0.2, -0.35, 0.2], [0.1, 0.15, 0.32], [-0.3, 0.35, 0.18]];
  const roundAt = (ctx, z, cx, cy, R, col) => {
    ctx.fillStyle = col;
    for (let dy = -R; dy <= R; dy++) {
      const half = Math.floor(Math.sqrt(R * R - dy * dy));
      ctx.fillRect((cx - half) * z, (cy + dy) * z, (half * 2 + 1) * z, z);
    }
  };
  function drawMoon(ctx, z, time) {
    const w = Math.ceil(ctx.canvas.width / z);
    const h = Math.ceil(ctx.canvas.height / z);
    const R = Math.max(7, Math.round(Math.min(w, h) * 0.05));
    const cx = Math.round(w * 0.78);
    const cy = Math.round(h * 0.14) + R;
    ctx.save();
    ctx.globalCompositeOperation = 'destination-over';
    for (const [sx, sy, sr] of MOON_SEAS) roundAt(ctx, z, cx + Math.round(sx * R), cy + Math.round(sy * R), Math.max(1, Math.round(sr * R)), MOON.sea);
    roundAt(ctx, z, cx, cy, R, MOON.lit);
    roundAt(ctx, z, cx, cy, Math.round(R * 1.35), MOON.halo[0]);
    roundAt(ctx, z, cx, cy, Math.round(R * 1.8), MOON.halo[1]);
    for (let i = 0; i < 10; i++) {
      const a = Math.round((0.5 + 0.5 * Math.sin(time * (0.8 + hash(i, 2)) + i * 1.9)) * 4) / 4;
      if (a <= 0) continue;
      ctx.fillStyle = `rgba(232,240,255,${a * 0.9})`;
      ctx.fillRect(Math.round(w * hash(i, 11)) * z, Math.round(h * 0.35 * hash(i, 12)) * z, z, z);
    }
    ctx.restore();
  }

  // Bats: little bats flitting across the sky behind the house, wings up and down, each on its own
  // wavering line; drawn under what is there. Wing shapes (fine pixels round the body), up and down.
  const BAT_WINGS = [
    [[-4, -2], [-3, -1], [-2, -1], [-1, 0], [1, 0], [2, -1], [3, -1], [4, -2]],
    [[-4, 1], [-3, 1], [-2, 0], [-1, 0], [1, 0], [2, 0], [3, 1], [4, 1]],
  ];
  function drawBats(ctx, z, time) {
    const w = Math.ceil(ctx.canvas.width / z);
    const h = Math.ceil(ctx.canvas.height / z);
    ctx.save();
    ctx.globalCompositeOperation = 'destination-over';
    ctx.fillStyle = '#2a1c3a';
    for (let i = 0; i < 8; i++) {
      const T = 9 + hash(i, 3) * 7;
      const run = time / T + hash(i, 4);
      const n = Math.floor(run);
      const t = run - n;
      const dir = hash(i * 5 + n, 7) < 0.5 ? 1 : -1;
      const x = Math.round(dir > 0 ? -10 + (w + 20) * t : w + 10 - (w + 20) * t);
      const y = Math.round(h * (0.06 + 0.3 * hash(i * 3 + n, 8)) + Math.sin(time * 2.2 + i * 1.3) * 3);
      const flap = Math.floor(time * (6 + hash(i, 9) * 3) + i) % 2;
      ctx.fillRect(x * z, (y - 1) * z, z, 3 * z);
      ctx.fillRect((x - 1) * z, y * z, 3 * z, z);
      for (const [dx, dy] of BAT_WINGS[flap]) ctx.fillRect((x + dx) * z, (y + dy) * z, z, z);
    }
    ctx.restore();
  }

  // Meteors: a shower of shooting stars behind the house, each a white head falling down to the left with
  // its tail up to the right, growing as it goes, a few at a time; over a sky of still, faint stars.
  const METEOR_TAIL = ['#fffdf2', '#fff4cc', '#f2e2b0', '#d8cca8', '#b8b4a8', '#9a9cac', '#7e84a0', '#686e92'];
  function drawMeteors(ctx, z, time) {
    const w = Math.ceil(ctx.canvas.width / z);
    const h = Math.ceil(ctx.canvas.height / z);
    ctx.save();
    ctx.globalCompositeOperation = 'destination-over';
    for (let i = 0; i < 6; i++) {
      const T = 2.4 + hash(i, 11) * 2.6;
      const run = time / T + hash(i, 12);
      const n = Math.floor(run);
      const t = (run - n) * 2.5; // across the sky in the first two fifths of its turn, then gone a while
      if (t >= 1) continue;
      const far = 30 + hash(i * 3 + n, 15) * 24;
      const x = Math.round(w * (0.3 + 0.7 * hash(i * 7 + n, 13)) - far * t);
      const y = Math.round(h * (0.02 + 0.2 * hash(i * 5 + n, 14)) + far * t * 0.5);
      ctx.fillStyle = '#ffffff';
      ctx.fillRect(x * z, (y - 1) * z, 2 * z, 2 * z);
      const tail = Math.min(METEOR_TAIL.length, 2 + Math.floor(t * 14));
      for (let k = 0; k < tail; k++) {
        ctx.fillStyle = METEOR_TAIL[k];
        ctx.fillRect((x + 1 + k * 2) * z, (y - 1 - k) * z, 2 * z, z);
      }
    }
    ctx.fillStyle = '#c8d0f0';
    for (let i = 0; i < 18; i++) ctx.fillRect(Math.floor(w * hash(i, 16)) * z, Math.floor(h * 0.4 * hash(i, 17)) * z, z, z);
    ctx.restore();
  }

  // Sky lanterns: warm paper lanterns rising slowly behind the house and swaying, the flame in each
  // flickering; far ones small, near ones bigger, a soft glow round them. Drawn under what is there, so
  // front first (lanternAt, also for the icon).
  function lanternAt(ctx, x, y, near, lit, z) {
    if (near) {
      ctx.fillStyle = lit;
      ctx.fillRect((x - 1) * z, (y + 1) * z, 3 * z, z);
      ctx.fillStyle = '#e8862e';
      ctx.fillRect((x + 1) * z, (y - 2) * z, z, 3 * z);
      ctx.fillStyle = '#ffb44e';
      ctx.fillRect((x - 1) * z, (y - 2) * z, 3 * z, 3 * z);
      ctx.fillStyle = '#d8762a';
      ctx.fillRect(x * z, (y - 3) * z, z, z);
      ctx.fillStyle = 'rgba(255,180,90,0.22)';
      ctx.fillRect((x - 2) * z, (y - 3) * z, 5 * z, 6 * z);
    } else {
      ctx.fillStyle = lit;
      ctx.fillRect(x * z, (y + 1) * z, 2 * z, z);
      ctx.fillStyle = '#f0a04a';
      ctx.fillRect(x * z, (y - 1) * z, 2 * z, 2 * z);
      ctx.fillStyle = 'rgba(255,180,90,0.18)';
      ctx.fillRect((x - 1) * z, (y - 2) * z, 4 * z, 5 * z);
    }
  }
  function drawLanterns(ctx, z, time) {
    const w = Math.ceil(ctx.canvas.width / z);
    const h = Math.ceil(ctx.canvas.height / z);
    ctx.save();
    ctx.globalCompositeOperation = 'destination-over';
    for (let i = 0; i < 10; i++) {
      const T = 24 + hash(i, 21) * 16;
      const run = time / T + hash(i, 22);
      const n = Math.floor(run);
      const t = run - n;
      // Up either side of the house (the corners are what show round it), from a third of the way down.
      const side = hash(i * 3 + n, 23);
      const x = Math.round(w * (side < 0.5 ? 0.01 + 0.5 * side : 0.49 + 0.5 * side) + Math.sin(time * 0.8 + i * 2.1) * 2);
      const y = Math.round(h * (0.36 - 0.42 * t));
      const lit = Math.floor(time * 6 + i * 5) % 4 ? '#ffe9a0' : '#fff6d8';
      lanternAt(ctx, x, y, hash(i, 24) < 0.4, lit, z);
    }
    ctx.restore();
  }

  // The Milky Way: a band of stars across the top of the sky behind the house, from low on the left up to
  // the right, thick with them in its middle, in a haze of fainter ones; they twinkle, and a few big ones
  // shine in a cross.
  const MILKY = ['#ffffff', '#e4e0ff', '#b8b4e8'];
  function milkyAt(ctx, w, h, z, count, time) {
    for (let i = 0; i < count; i++) {
      const u = hash(i, 31);
      const v = hash(i, 32) + hash(i, 33) - 1; // across the band: most near its middle
      const x = Math.floor(w * u);
      const y = Math.floor(h * (0.12 - 0.09 * u + 0.05 * v));
      const tw = Math.floor(time * 1.5 + hash(i, 34) * 7) % 7;
      ctx.fillStyle = MILKY[tw === 0 ? 0 : i % 3 === 0 ? 1 : 2];
      ctx.fillRect(x * z, y * z, z, z);
      if (i < count / 18) {
        ctx.fillRect((x - 1) * z, y * z, 3 * z, z);
        ctx.fillRect(x * z, (y - 1) * z, z, 3 * z);
      }
    }
    ctx.fillStyle = 'rgba(206,196,255,0.4)';
    for (let i = 0; i < count * 3; i++) {
      const u = hash(i, 35);
      const v = hash(i, 36) + hash(i, 37) - 1;
      ctx.fillRect(Math.floor(w * u) * z, Math.floor(h * (0.12 - 0.09 * u + 0.035 * v)) * z, z, z);
    }
  }
  function drawMilkyWay(ctx, z, time) {
    const w = Math.ceil(ctx.canvas.width / z);
    const h = Math.ceil(ctx.canvas.height / z);
    ctx.save();
    ctx.globalCompositeOperation = 'destination-over';
    milkyAt(ctx, w, h, z, 90, time);
    ctx.restore();
  }

  // A UFO: a flying saucer hovering behind the house, drifting slowly back and forth and bobbing, its rim
  // lights blinking round in turn; now and then it shines a green beam down. Front first (ufoAt).
  const UFO = [[-2, -4, 4, '#bff8ee'], [-3, -3, 6, '#8ee8dc'], [-6, -2, 12, '#d8dce6'], [-8, -1, 16, '#aab2c0'], [-6, 0, 12, '#6a7282']];
  const UFO_LIGHTS = ['#ff6a6a', '#ffd84a', '#6affa8'];
  function ufoAt(ctx, x, y, z, blink, beam) {
    ctx.fillStyle = '#ffffff';
    ctx.fillRect((x - 1) * z, (y - 4) * z, z, z);
    for (let k = 0; k < 5; k++) {
      ctx.fillStyle = UFO_LIGHTS[(k + blink) % 3];
      ctx.fillRect((x - 6 + k * 3) * z, (y - 1) * z, z, z);
    }
    for (const [dx, dy, len, c] of UFO) {
      ctx.fillStyle = c;
      ctx.fillRect((x + dx) * z, (y + dy) * z, len * z, z);
    }
    ctx.fillStyle = 'rgba(140,255,190,0.2)';
    for (let k = 0; k < beam; k++) {
      const s = Math.floor(k / 2);
      ctx.fillRect((x - 3 - s) * z, (y + 1 + k * 2) * z, (6 + 2 * s) * z, 2 * z);
    }
  }
  function drawUfo(ctx, z, time) {
    const w = Math.ceil(ctx.canvas.width / z);
    const h = Math.ceil(ctx.canvas.height / z);
    ctx.save();
    ctx.globalCompositeOperation = 'destination-over';
    const x = Math.round(w * (0.5 + 0.42 * Math.sin(time * 0.13)));
    const y = Math.round(h * 0.07 + Math.sin(time * 1.3) * 2);
    ufoAt(ctx, x, y, z, Math.floor(time * 4) % 3, Math.floor(time / 5) % 3 === 0 ? 14 : 0);
    ctx.restore();
  }

  // The picture of a sky from the recruit machine (its card, the route): a block of grass with the sky
  // over it, in 1:1 fine pixels. The aurora arches over a pine; fireflies hang round a few blades of grass.
  function pixelsOf(g, d) {
    const t = Art.decal(d);
    const cols = tcol();
    for (let j = 0; j < t.h; j++) {
      for (let i = 0; i < t.w; i++) {
        const c = t.px[j * t.w + i];
        if (c < 0) continue;
        g.fillStyle = cols[c];
        g.fillRect(t.dx + i, t.dy + j, 1, 1);
      }
    }
  }
  function skyIcon(kind) {
    const W = 40;
    const H = 52;
    const c = makeCanvas(W, H);
    const g = c.getContext('2d');
    if (kind === 'aurora') {
      for (let x = 2; x < 38; x += 2) {
        const foot = 24 - Math.round(Math.sin((Math.PI * x) / 40) * 8);
        const tall = 12 + ((x * 7) % 5);
        const a = x % 6 === 2 ? 1 : 0.8;
        for (const [r, gg, b, k, lo, hi] of AURORA) {
          const y0 = foot - Math.round(tall * hi);
          const y1 = foot - Math.round(tall * lo);
          if (y1 <= y0) continue;
          g.fillStyle = `rgba(${r},${gg},${b},${Math.min(1, k * a * 1.6)})`;
          g.fillRect(x, y0, 2, y1 - y0);
        }
      }
      g.fillStyle = '#e8f0ff';
      for (const [x, y] of [[4, 6], [35, 4], [9, 1], [30, 0]]) g.fillRect(x, y, 1, 1);
    }
    if (kind === 'fireworks') {
      for (const [cx, cy, R, [r, gg, b]] of [[12, 10, 7, FIREWORK[1]], [29, 7, 6, FIREWORK[5]], [24, 18, 4, FIREWORK[2]]]) {
        for (let j = 0; j < 12; j++) {
          const ang = (j / 12) * 6.283;
          g.fillStyle = `rgba(${r},${gg},${b},1)`;
          g.fillRect(Math.round(cx + Math.cos(ang) * R), Math.round(cy + Math.sin(ang) * R), 1, 1);
          g.fillStyle = `rgba(${r},${gg},${b},0.5)`;
          g.fillRect(Math.round(cx + Math.cos(ang) * R * 0.6), Math.round(cy + Math.sin(ang) * R * 0.6), 1, 1);
        }
        g.fillStyle = '#fffbe8';
        g.fillRect(cx, cy, 1, 1);
      }
    }
    if (kind === 'fullmoon') {
      roundAt(g, 1, 27, 11, 13, MOON.halo[1]);
      roundAt(g, 1, 27, 11, 10, MOON.halo[0]);
      roundAt(g, 1, 27, 11, 7, MOON.lit);
      for (const [sx, sy, sr] of MOON_SEAS) roundAt(g, 1, 27 + Math.round(sx * 7), 11 + Math.round(sy * 7), Math.max(1, Math.round(sr * 7)), MOON.sea);
      g.fillStyle = '#e8f0ff';
      for (const [x, y] of [[4, 6], [10, 1], [14, 12]]) g.fillRect(x, y, 1, 1);
    }
    if (kind === 'bats') {
      g.fillStyle = '#2a1c3a';
      [[8, 9, 0], [21, 4, 1], [32, 13, 0], [15, 17, 1]].forEach(([x, y, flap]) => {
        g.fillRect(x, y - 1, 1, 3);
        g.fillRect(x - 1, y, 3, 1);
        for (const [dx, dy] of BAT_WINGS[flap]) g.fillRect(x + dx, y + dy, 1, 1);
      });
    }
    if (kind === 'meteors') {
      for (const [x, y] of [[24, 6], [12, 11], [27, 16]]) {
        g.fillStyle = '#ffffff';
        g.fillRect(x, y - 1, 2, 2);
        for (let k = 0; k < 6; k++) {
          g.fillStyle = METEOR_TAIL[k];
          g.fillRect(x + 1 + k * 2, y - 1 - k, 2, 1);
        }
      }
      g.fillStyle = '#e8f0ff';
      for (const [x, y] of [[4, 6], [9, 18], [21, 1]]) g.fillRect(x, y, 1, 1);
    }
    // The lanterns, the Milky Way and the UFO are drawn front first (as under the house): onto nothing.
    g.save();
    g.globalCompositeOperation = 'destination-over';
    if (kind === 'lanterns') for (const [x, y, near] of [[8, 7, 1], [19, 13, 0], [28, 5, 1], [33, 16, 0], [12, 19, 0]]) lanternAt(g, x, y, near === 1, '#ffe9a0', 1);
    if (kind === 'milkyway') milkyAt(g, 40, 52, 1, 40, 0);
    if (kind === 'ufo') ufoAt(g, 20, 8, 1, 0, 7);
    g.restore();
    // The block (blockSprite: 48 x 64, drawn in 8..41 across and 16..47 down).
    g.drawImage(blockSprite('grass').canvas, -5, 4);
    if (kind === 'aurora' || kind === 'fullmoon' || kind === 'meteors' || kind === 'milkyway') pixelsOf(g, Art.terrain().sky.pine);
    if (kind === 'fireworks' || kind === 'bats' || kind === 'lanterns' || kind === 'ufo') pixelsOf(g, Art.terrain().sky.blades);
    if (kind === 'fireflies') {
      pixelsOf(g, Art.terrain().sky.blades);
      for (const [x, y] of [[5, 14], [17, 6], [29, 10], [32, 21], [9, 24], [22, 18]]) {
        for (const [r, col] of FIREFLY) {
          g.fillStyle = col;
          g.fillRect(x - r, y, 2 + 2 * r, 2);
          if (r) g.fillRect(x, y - r, 2, 2 + 2 * r);
        }
      }
    }
    return c;
  }

  function drawWeather(ctx, room, z, now, weather) {
    if (weather === 'aurora') { drawAurora(ctx, z, now / 1000); return; }
    if (weather === 'fireflies') { drawFireflies(ctx, room, z, now / 1000); return; }
    if (weather === 'fireworks') { drawFireworks(ctx, z, now / 1000); return; }
    if (weather === 'fullmoon') { drawMoon(ctx, z, now / 1000); return; }
    if (weather === 'bats') { drawBats(ctx, z, now / 1000); return; }
    if (weather === 'meteors') { drawMeteors(ctx, z, now / 1000); return; }
    if (weather === 'lanterns') { drawLanterns(ctx, z, now / 1000); return; }
    if (weather === 'milkyway') { drawMilkyWay(ctx, z, now / 1000); return; }
    if (weather === 'ufo') { drawUfo(ctx, z, now / 1000); return; }
    const kind = FALL[weather];
    const sky = kind && skyTiles(room);
    if (!sky?.length) return;
    const time = now / 1000;
    const count = Math.min(140, Math.round(sky.length * kind.n));
    ctx.save();
    for (let i = 0; i < count; i++) {
      const run = time / kind.T + hash(i, 7);
      const n = Math.floor(run);
      const t = run - n;
      const cell = sky[Math.floor(hash(i * 31 + n, 1) * sky.length)];
      let x = (cell.x + hash(i + n, 3)) * TU;
      let y = (cell.y + hash(i + n, 4)) * TU;
      const up = kind.H * (1 - t);
      const col = kind.cols[i % kind.cols.length];
      if (weather === 'rain') {
        x += up * 0.12;
        if (t > 0.9) {
          const p = project(room, x, y, cell.z);
          const k = (t - 0.9) / 0.1;
          ctx.strokeStyle = `rgba(210,225,255,${0.6 * (1 - k)})`;
          ctx.lineWidth = Math.max(1, z / 2);
          ctx.beginPath();
          ctx.ellipse(p.x * z, p.y * z, (1 + k * 4) * z, (0.5 + k * 2) * z, 0, 0, Math.PI * 2);
          ctx.stroke();
          continue;
        }
        const p = project(room, x, y, cell.z + up);
        ctx.fillStyle = col;
        ctx.fillRect(Math.round(p.x) * z, Math.round(p.y) * z, Math.max(1, z / 2), 8 * z);
        continue;
      }
      if (weather === 'snow') {
        x += Math.sin(time * 1.3 + i) * 4;
        y += Math.cos(time * 1.1 + i * 2) * 3;
      } else {
        x += (1 - t) * 36 - 18 + Math.sin(time * 2 + i) * 5;
        y += Math.sin(time * 1.5 + i * 3) * 6;
      }
      const p = project(room, x, y, cell.z + up);
      ctx.globalAlpha = t > 0.92 ? (1 - t) / 0.08 : 1;
      if (weather === 'snow') {
        ctx.fillStyle = col;
        const big = hash(i, 9) < 0.35;
        ctx.fillRect(Math.round(p.x) * z, Math.round(p.y) * z, (big ? 2 : 1) * z, (big ? 2 : 1) * z);
        continue;
      }
      // Petals and leaves tumble through their turns at their own pace.
      const turn = Math.floor(time * (3 + hash(i, 11) * 3) + i);
      drawPiece(ctx, weather, turn, hash(i, 12) < 0.5, i % 3, Math.round(p.x) - 2, Math.round(p.y) - 2, z);
    }
    ctx.restore();
  }

  function wash(ctx, cols, op) {
    if (!cols) return;
    const [a, b] = Array.isArray(cols) ? cols : [cols, cols];
    const g = ctx.createLinearGradient(0, 0, 0, ctx.canvas.height);
    g.addColorStop(0, a);
    g.addColorStop(1, b);
    ctx.globalCompositeOperation = op;
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, ctx.canvas.width, ctx.canvas.height);
  }

  // Draw the whole room. `extra` are more sortable boxes {x0..z1, draw(ctx)} (characters, parcels).
  function drawRoom(ctx, room, z, objState, extra, light) {
    return holding(room, () => drawRoomHeld(ctx, room, z, objState, extra, light));
  }
  function drawRoomHeld(ctx, room, z, objState, extra, light) {
    const st = objState(-1);
    light = light || lightFor(st.hour ?? 12, st.weather);
    const lights = [];
    for (const it of sortScene(room, sceneItems(room, objState), extra)) {
      if (it.draw) { it.draw(ctx); continue; }
      const sp = it.sprite();
      blit(ctx, room, sp, it.wx, it.wy, it.wz, z);
      if (sp.glows.length) lights.push([sp, it]);
    }
    // The light map when it is dark enough to need one; washes of colour otherwise. The canvas must
    // hold only this room: the light map is cut to what is drawn there.
    if (light.ambient) applyLightmap(ctx, room, z, lights, light);
    if (light.sun) screenOver(ctx, light.sun);
    ctx.save();
    for (const c of [light.sky, light.warm]) wash(ctx, c, 'source-atop');
    ctx.restore();
    for (let pass = light.glow; pass > 0; pass -= 1) {
      for (const [sp, it] of lights) glows(ctx, room, sp, it.wx, it.wy, it.wz, z, Math.min(1, pass));
    }
    drawWeather(ctx, room, z, st.now ?? Date.now(), st.weather);
    postFx(ctx, light);
  }

  // Grade the picture a touch richer, then bloom: the bright parts, blurred, added back on top -
  // lamps, screens, neon and fire spill soft light round themselves, most of all after dark.
  let POST = null;
  let BLOOM = null;
  function postFx(ctx, light) {
    const W = ctx.canvas.width;
    const H = ctx.canvas.height;
    if (typeof ctx.filter !== 'string') return;
    if (!POST || POST.width !== W || POST.height !== H) { POST = makeCanvas(W, H); BLOOM = makeCanvas(W, H); }
    const p = POST.getContext('2d');
    p.setTransform(1, 0, 0, 1, 0, 0);
    p.globalCompositeOperation = 'copy';
    p.filter = light.ambient ? 'saturate(1.15) contrast(1.06)' : 'saturate(1.12) contrast(1.05)';
    p.drawImage(ctx.canvas, 0, 0);
    p.filter = 'none';
    ctx.save();
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.globalCompositeOperation = 'copy';
    ctx.drawImage(POST, 0, 0);
    ctx.restore();
    const strength = light.ambient ? (light.indoor >= 1 ? 0.55 : 0.4) : 0.18;
    const b = BLOOM.getContext('2d');
    b.setTransform(1, 0, 0, 1, 0, 0);
    b.globalCompositeOperation = 'copy';
    // Keep only what is bright (contrast pushes the rest to black), then spread it.
    b.filter = `brightness(0.7) contrast(2.6) blur(${Math.max(2, Math.round(W / 160))}px)`;
    b.drawImage(POST, 0, 0);
    b.filter = 'none';
    b.globalCompositeOperation = 'destination-in';
    b.drawImage(POST, 0, 0);
    ctx.save();
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.globalCompositeOperation = 'lighter';
    ctx.globalAlpha = strength;
    ctx.drawImage(BLOOM, 0, 0);
    ctx.restore();
  }

  // Pixel-exact picking for deleting: whatever is drawn frontmost under the point (fine px) - a
  // piece of furniture { object: i }, a step of some stairs { stair: cell }, or else the block face
  // there { block: hit }; null over nothing.
  const ALPHA = new WeakMap();
  function spriteHit(room, sp, wx, wy, wz, fx, fy) {
    const p = project(room, wx, wy, wz);
    const x = Math.floor(fx - (p.x - sp.ax));
    const y = Math.floor(fy - (p.y - sp.ay));
    const c = sp.canvas;
    if (x < 0 || y < 0 || x >= c.width || y >= c.height) return false;
    let a = ALPHA.get(c);
    if (!a) {
      a = c.getContext('2d').getImageData(0, 0, c.width, c.height).data;
      ALPHA.set(c, a);
    }
    return a[(y * c.width + x) * 4 + 3] > 16;
  }
  let PICK = { key: '', items: null };
  function pickAt(room, fx, fy, s) {
    const key = `${layoutOf(room).id}|${JSON.stringify(room.objects)}`;
    if (PICK.key !== key) PICK = { key, items: sortItems(sceneItems(room, s)).reverse() };
    for (const it of PICK.items) {
      if (!spriteHit(room, it.sprite(), it.wx, it.wy, it.wz, fx, fy)) continue;
      if (it.obj !== undefined) return { object: it.obj };
      if (it.stair) return { stair: it.stair };
      break;
    }
    const hit = pickBlock(room, fx, fy);
    if (!hit) return null;
    return hit.stair ? { stair: hit.stair } : { block: hit };
  }
  // A sprite washed over in one colour, for showing what a click would delete.
  const TINTS = new WeakMap();
  function tinted(sp, color = 'rgba(235,50,70,0.78)') {
    let t = TINTS.get(sp.canvas);
    if (!t) {
      const c = makeCanvas(sp.canvas.width, sp.canvas.height);
      const g = c.getContext('2d');
      g.drawImage(sp.canvas, 0, 0);
      g.globalCompositeOperation = 'source-atop';
      g.fillStyle = color;
      g.fillRect(0, 0, c.width, c.height);
      t = { canvas: c, ax: sp.ax, ay: sp.ay, glows: [] };
      TINTS.set(sp.canvas, t);
    }
    return t;
  }

  // Screen point (fine px) to the topmost area tile under it.
  // `water`: pool and lake tiles count too (nobody stands there, but a boat or a lily pad goes there).
  // The tile edge under a screen point, for building walls: a wall already standing there, or the
  // edge of the floor tile pointed at nearest the pointer. { plane, at, u, f, x, y }.
  function edgeAt(room, fx, fy) {
    const w = wallAt(room, fx, fy);
    if (w) return w.flip ? { plane: 'x', at: w.x, u: w.y, f: w.f, x: w.x, y: w.y } : { plane: 'y', at: w.y, u: w.x, f: w.f, x: w.x, y: w.y };
    const t = tileAt(room, fx, fy);
    if (!t || room.zones[t.f]?.kind === 'water') return null;
    const o = origin(room);
    const sx = fx - o.x;
    const s2 = (fy - o.y + floorZ(room, t.f)) * 2;
    const lx = (s2 + sx) / 2 / TU - t.x;
    const ly = (s2 - sx) / 2 / TU - t.y;
    const opts = [[lx, 'x', t.x, t.y], [1 - lx, 'x', t.x + 1, t.y], [ly, 'y', t.y, t.x], [1 - ly, 'y', t.y + 1, t.x]];
    const [, plane, at, u] = opts.sort((a, b) => a[0] - b[0])[0];
    return { plane, at, u, f: t.f, x: t.x, y: t.y };
  }
  const wallIndex = (room, e) => (room.walls || []).findIndex((w) => w[0] === e.plane && w[1] === e.at && w[2] === e.u && w[3] === e.f);
  // A wall of `style` on edge e: put up, or taken down if that same wall is there, or repainted.
  function toggleWall(room, e, style) {
    if (!e) return '指到地板的邊才能蓋牆';
    if (!WALLS[style]) return '先選一種牆';
    if (!Array.isArray(room.walls)) room.walls = autoWalls(room);
    const i = wallIndex(room, e);
    if (i >= 0 && room.walls[i][4] === style) room.walls.splice(i, 1);
    else if (i >= 0) room.walls[i] = [e.plane, e.at, e.u, e.f, style];
    else room.walls.push([e.plane, e.at, e.u, e.f, style]);
    tidy(room);
    return null;
  }

  const railIndex = (room, e) => (room.rails || []).findIndex((r) => r[0] === e.plane && r[1] === e.at && r[2] === e.u && r[3] === e.f);
  // A railing on edge e: put up, or taken down if one is there.
  function toggleRail(room, e) {
    if (!e) return '指到地板的邊才能放欄杆';
    if (room.zones[e.f]?.kind === 'water') return '水池邊放不了欄杆';
    if (!Array.isArray(room.rails)) room.rails = autoRails(room);
    const i = railIndex(room, e);
    if (i >= 0) room.rails.splice(i, 1);
    else room.rails.push([e.plane, e.at, e.u, e.f]);
    tidy(room);
    return null;
  }

  function tileAt(room, fx, fy, { water = false } = {}) {
    const o = origin(room);
    const sx = fx - o.x;
    const lay = layoutOf(room);
    const order = lay.areas.map((a, f) => f).sort((a, b) => floorZ(room, b) - floorZ(room, a));
    let best = null;
    for (const f of order) {
      const s2 = (fy - o.y + floorZ(room, f)) * 2;
      const x = Math.floor((s2 + sx) / 2 / TU);
      const y = Math.floor((s2 - sx) / 2 / TU);
      const here = water && lay.areas[f].kind === 'water' ? lay.tilesAt(x, y).some((t) => t.f === f) : cellAt(room, x, y, f);
      if (here && (!best || x + y > best.x + best.y + 2)) best = { x, y, f };
    }
    return best;
  }

  // Screen point to a spot on some wall: { f, flip, x, y } for a wall item's position.
  function wallAt(room, fx, fy) {
    const o = origin(room);
    const sx = fx - o.x;
    const sy = fy - o.y;
    let best = null;
    layoutOf(room).areas.forEach((a, f) => {
      for (const [plane, at, from, to, h] of a.walls) {
        const A = at * TU;
        // On plane y = A: x = sx + A; on plane x = A: y = A - sx.
        const u = plane === 'y' ? sx + A : A - sx;
        const z = (u + A) / 2 - sy;
        if (u < from * TU || u >= to * TU || z < a.z || z > a.z + h) continue;
        const depth = u + A;
        if (best && best.depth >= depth) continue;
        const along = Math.floor(u / TU);
        best = plane === 'y' ? { f, flip: false, x: along, y: at, depth } : { f, flip: true, x: at, y: along, depth };
      }
    });
    return best;
  }

  // Click-through mask: the diorama's silhouette at 1 fine pixel per pixel.
  let mask = { key: '', data: null, w: 0 };
  function solidAt(room, fx, fy) {
    // The picture moves when the canvas grows (a tall tree on the back row, scenery taken away),
    // not only when the ground changes.
    const S = size(room);
    const o = origin(room);
    const key = `${layoutOf(room).id}|${S.w}x${S.h}|${o.x},${o.y}`;
    if (mask.key !== key) {
      const c = makeCanvas(S.w, S.h);
      const g = c.getContext('2d');
      for (const it of sceneItems({ ...room, objects: [] }, () => ({ frame: 0, active: false, hour: 12 }))) blit(g, room, it.sprite(), it.wx, it.wy, it.wz, 1);
      mask = { key, data: g.getImageData(0, 0, S.w, S.h).data, w: S.w, h: S.h };
    }
    if (fx < 0 || fy < 0 || fx >= mask.w || fy >= mask.h) return false;
    return mask.data[(Math.floor(fy) * mask.w + Math.floor(fx)) * 4 + 3] > 0;
  }

  // What the 'auto' weather picks: mostly clear, sometimes rain, and in season snow,
  // blossom or falling leaves; it changes every three hours. A sky pulled from the recruit machine
  // (`own`: 'aurora', 'fireflies') comes now and then on a night that would be clear.
  function weatherFor(choice, now = Date.now(), own = []) {
    if (choice && choice !== 'auto') return choice === 'clear' ? null : choice;
    const r = hash(Math.floor(now / 10800000), 5);
    const d = new Date(now);
    const m = d.getMonth();
    const season = m === 11 || m <= 1 ? 'snow' : m <= 3 ? 'petals' : m >= 8 && m <= 10 ? 'leaves' : null;
    const night = d.getHours() >= 20 || d.getHours() < 5;
    if (own.length && night && r < 0.3) return own[Math.floor(hash(Math.floor(now / 10800000), 6) * own.length)];
    if (r < 0.6) return null;
    if (r < 0.8) return 'rain';
    return season;
  }

  // Dev preview: the street corner unbuilt and built, the other blueprints fully built, plus every
  // object on its own.
  function preview(canvas, z = 2, opts = {}) {
    const rooms = Object.keys(BLUEPRINTS).map((id) => generateRoom(id));
    const S = rooms.map(size).reduce((m, q) => ({ w: Math.max(m.w, q.w), h: Math.max(m.h, q.h) }));
    const themes = rooms;
    canvas.width = S.w * z * themes.length;
    canvas.height = S.h * z + 300;
    const ctx = canvas.getContext('2d');
    ctx.imageSmoothingEnabled = false;
    const st = { frame: 1, active: true, now: Date.now(), hour: opts.hour ?? 20, weather: opts.weather, meeting: true };
    rooms.forEach((room, k) => {
      const one = makeCanvas(size(room).w * z, size(room).h * z);
      const oc = one.getContext('2d');
      oc.imageSmoothingEnabled = false;
      drawRoom(oc, room, z, () => st, []);
      ctx.drawImage(one, k * S.w * z, (S.h - size(room).h) * z);
    });
    // The dark background goes in last, so the light falls on the rooms only, as it does in the app.
    ctx.globalCompositeOperation = 'destination-over';
    ctx.fillStyle = '#1b1826';
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    ctx.globalCompositeOperation = 'source-over';
    let x = 10;
    let y = S.h * z + 10;
    for (const type of Object.keys(OBJECTS)) {
      const sp = objectSprite(type, false, st);
      if (x + sp.canvas.width * 2 > canvas.width) { x = 10; y += 140; }
      ctx.drawImage(sp.canvas, x, y, sp.canvas.width * 2, sp.canvas.height * 2);
      x += sp.canvas.width * 2 + 8;
    }
  }

  return {
    TU, SLAB, STEP_Z, weatherFor, skyIcon, drawPiece, pickAt, tinted, FLOORS, WALLS, OBJECTS, shelfOf, BLUEPRINTS, migrate, derive,
    edgeAt, wallIndex, toggleWall, autoWalls, LAND_SIZES, LAND_START, LAND_MAX, LAND_FREE, landOf, landCount, landFree, setLand, roomCost, needsOf, blueprintRoom, starterRoom, extentOf, tidy,
    pick, growsPast, addTile, addFlight, removeFlightAt,
    BLOCKS, pickBlock, blockTarget, placeBlock, removeBlock, stairPlan, spiralPlan, placeStairs, placeSpiral, stairSprite, blockSprite,
    size, bounds, origin, project, floorZ, cells, resetCells, cellAt, neighbours, door, walkable, hiddenTile, parcelSpot, footprint, canPlace, stationSpots,
    generateRoom, objectSprite, drawRoom, blit, tileAt, wallAt, solidAt, preview, tileFloor, paintTile, clearPaint, autoRails, toggleRail, railIndex,
  };
});
