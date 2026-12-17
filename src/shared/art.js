// The game's pictures: PNG files under src/art, and src/art/manifest.js, which says what each one
// holds (furniture, characters' parts, effects, floors and walls). A picture is read the first time
// it is needed and kept. In the app's pages that is a synchronous read of a local file; the website
// calls Art.preload() first to fetch them all.
// mac/Sources/DeskArt/Art.swift reads the same files the same way.
(function (root, factory) {
  if (typeof module === 'object' && module.exports) {
    const fs = require('fs');
    const path = require('path');
    const dir = path.resolve(__dirname, '../art');
    module.exports = factory(require('./png'), (name) => new Uint8Array(fs.readFileSync(path.join(dir, name))), null);
  } else {
    const base = new URL('../art/', (typeof document !== 'undefined' && document.currentScript?.src) || location.href);
    const url = (name) => new URL(name, base).href;
    const read = (name) => {
      const x = new XMLHttpRequest();
      x.open('GET', url(name), false);
      x.overrideMimeType('text/plain; charset=x-user-defined');
      x.send();
      if (x.status && x.status !== 200) throw new Error(`art: ${name} (${x.status})`);
      const t = x.responseText;
      const b = new Uint8Array(t.length);
      for (let i = 0; i < t.length; i++) b[i] = t.charCodeAt(i) & 255;
      return b;
    };
    const fetchBytes = async (name) => {
      const r = await fetch(url(name));
      if (!r.ok) throw new Error(`art: ${name} (${r.status})`);
      return new Uint8Array(await r.arrayBuffer());
    };
    root.Art = factory(root.Png, read, fetchBytes);
  }
})(typeof self !== 'undefined' ? self : this, (Png, read, fetchBytes) => {
  const bytes = new Map(); // fetched ahead by preload()
  const take = (name) => {
    const b = bytes.get(name);
    if (b) { bytes.delete(name); return b; }
    return read(name);
  };
  const parse = (b) => {
    const text = typeof TextDecoder !== 'undefined' ? new TextDecoder().decode(b) : Buffer.from(b).toString('utf8');
    const a = text.indexOf('/*json*/');
    const z = text.lastIndexOf('/*end*/');
    if (a < 0 || z < a) throw new Error('art: manifest.js is not in the expected form');
    return JSON.parse(text.slice(a + 8, z));
  };
  let manifest = null;
  const table = () => (manifest ??= parse(take('manifest.js')));

  const images = new Map();
  function image(file) {
    let im = images.get(file);
    if (!im) {
      im = Png.decode(take(file));
      images.set(file, im);
    }
    return im;
  }

  // Everything, fetched at once (the website: no synchronous requests over the network).
  async function preload() {
    if (!fetchBytes) return;
    if (!manifest) manifest = parse(await fetchBytes('manifest.js'));
    const cast = manifest.cast || {};
    const files = new Set([
      ...Object.values(manifest.objects || {}).map((o) => o.file),
      ...(cast.sheet ? [cast.sheet] : []),
      ...Object.values(cast.game || {}).map((g) => g.file),
      ...Object.values(cast.pictures || {}),
      ...(manifest.terrain?.sheet ? [manifest.terrain.sheet] : []),
      ...Object.values(manifest.ui || {}).map((u) => u[0]),
    ]);
    await Promise.all([...files].filter((f) => !images.has(f) && !bytes.has(f)).map(async (f) => { bytes.set(f, await fetchBytes(f)); }));
  }

  // ---- Furniture ----------------------------------------------------------------------------
  // An object's entry: picture size and anchor, which parts of the moment it depends on (reads,
  // from active, frame, hour, meeting, weather), and pick: the picture for each combination of
  // those, counted like digits (active and meeting 2 values, frame 8, hour 25 with the last for
  // no hour, weather one per name in the table's weathers).
  const object = (type) => {
    const e = table().objects[type];
    if (!e) throw new Error(`art: no picture for ${type}`);
    return e;
  };
  function objectIndex(e, s) {
    if (e.pick.length === 1) return e.pick[0];
    const weathers = table().weathers;
    let i = 0;
    for (const k of e.reads) {
      if (k === 'active' || k === 'meeting') i = i * 2 + (s[k] ? 1 : 0);
      else if (k === 'frame') i = i * 8 + ((((Math.floor(s.frame) || 0) % 8) + 8) % 8);
      else if (k === 'hour') i = i * 25 + (s.hour == null || Number.isNaN(s.hour) ? 24 : ((Math.floor(s.hour) % 24) + 24) % 24);
      else i = i * weathers.length + Math.max(0, weathers.indexOf(s.weather ?? ''));
    }
    return e.pick[i];
  }
  // Picture i of an object, RGBA (a view into its PNG, pictures stacked top to bottom).
  function objectPixels(e, i) {
    const im = image(e.file);
    const n = e.w * e.h * 4;
    return im.data.subarray(i * n, (i + 1) * n);
  }

  // ---- Characters ---------------------------------------------------------------------------
  // cast.sheet holds the pictures of characters' parts and effects. Each picture (cast.images:
  // x, y, w, h, refs) is painted in colours that only tell its palette entries apart (refs, as
  // 0xRRGGBBAA, entry by entry); a part (cast.parts: key -> picture, x, y, palette, box, rects) gives
  // the colour each entry stands for and where the picture sits. An entry can also say which of the
  // part's rects its pixels belong to: rects are painted with an edge round them. The box is where the
  // part's own pixels reach, without the edge.
  const hex2 = (v) => v.toString(16).padStart(2, '0');
  const indexed = new Map();
  function pictureIndex(i) {
    let px = indexed.get(i);
    if (px) return px;
    const cast = table().cast;
    const [ix, iy, w, h, refs] = cast.images[i];
    const sheet = image(cast.sheet);
    const lookup = new Map(refs.map((r, k) => [r >>> 0, k + 1]));
    px = new Uint8Array(w * h);
    const d = sheet.data;
    for (let y = 0; y < h; y++) {
      for (let x = 0; x < w; x++) {
        const o = ((iy + y) * sheet.w + ix + x) * 4;
        if (!d[o + 3]) continue;
        px[y * w + x] = lookup.get(((d[o] << 24) | (d[o + 1] << 16) | (d[o + 2] << 8) | d[o + 3]) >>> 0) || 0;
      }
    }
    indexed.set(i, px);
    return px;
  }
  const parts = new Map();
  function part(key) {
    if (parts.has(key)) return parts.get(key);
    const e = table().cast?.parts?.[key];
    let p = null;
    if (e) {
      const [img, x, y, pal, box, rects = []] = e;
      if (img >= 0) {
        const [, , w, h] = table().cast.images[img];
        p = { x, y, w, h, px: pictureIndex(img), pal, box, rects };
      } else p = { x: 0, y: 0, w: 0, h: 0, px: new Uint8Array(0), pal, box, rects };
    }
    parts.set(key, p);
    return p;
  }
  // Colours of a PNG region as '#rrggbb' ('#rrggbbaa' when see-through), null where empty.
  function colours(file, x0, y0, w, h) {
    const im = image(file);
    const out = new Array(w * h).fill(null);
    for (let y = 0; y < h; y++) {
      for (let x = 0; x < w; x++) {
        const o = ((y0 + y) * im.w + x0 + x) * 4;
        const a = im.data[o + 3];
        if (a) out[y * w + x] = `#${hex2(im.data[o])}${hex2(im.data[o + 1])}${hex2(im.data[o + 2])}${a === 255 ? '' : hex2(a)}`;
      }
    }
    return out;
  }
  // A game character: its animations (w, h, x, y, ms per frame; a row of frames each) and the
  // colours of frame i of one.
  const games = new Map();
  function game(id) {
    if (games.has(id)) return games.get(id);
    const e = table().cast?.game;
    const g = e && Object.hasOwn(e, id) ? e[id] : null;
    let out = null;
    if (g) {
      const anims = {};
      for (const [name, [w, h, x, y, top, ms]] of Object.entries(g.anims)) anims[name] = { w, h, x, y, top, ms };
      const frames = new Map();
      out = {
        anims,
        pixels(a, i) {
          const k = `${a.top}:${i}`;
          if (!frames.has(k)) frames.set(k, colours(g.file, i * a.w, a.top, a.w, a.h));
          return frames.get(k);
        },
      };
    }
    games.set(id, out);
    return out;
  }
  // A whole picture's colours (the knight).
  function picture(name) {
    const file = table().cast?.pictures?.[name];
    if (!file) return null;
    const im = image(file);
    return colours(file, 0, 0, im.w, im.h);
  }

  // ---- Terrain ------------------------------------------------------------------------------
  // terrain.sheet holds floor tiles, wall patterns and the other bits of the ground and walls. Every
  // colour they use is in terrain.colours, painted on the sheet in its reference colour
  // (terrain.refs, 0xRRGGBBAA). A picture (terrain.images: x, y, w, h) comes out as colour numbers,
  // -1 where empty; a decal (terrain.decals: picture, dx, dy) is a picture put down at (dx, dy)
  // from a point.
  const terrain = () => table().terrain;
  let terrainRefs = null;
  const terrainImages = new Map();
  function terrainImage(i) {
    let im = terrainImages.get(i);
    if (im) return im;
    const t = terrain();
    terrainRefs ??= new Map(t.refs.map((r, k) => [r >>> 0, k]));
    const [ix, iy, w, h] = t.images[i];
    const sheet = image(t.sheet);
    const d = sheet.data;
    const px = new Int16Array(w * h).fill(-1);
    for (let y = 0; y < h; y++) {
      for (let x = 0; x < w; x++) {
        const o = ((iy + y) * sheet.w + ix + x) * 4;
        if (!d[o + 3]) continue;
        px[y * w + x] = terrainRefs.get(((d[o] << 24) | (d[o + 1] << 16) | (d[o + 2] << 8) | d[o + 3]) >>> 0) ?? -1;
      }
    }
    im = { w, h, px };
    terrainImages.set(i, im);
    return im;
  }
  const decals = new Map();
  function decal(i) {
    let dc = decals.get(i);
    if (dc) return dc;
    const [img, dx, dy] = terrain().decals[i];
    dc = { dx, dy, ...terrainImage(img) };
    decals.set(i, dc);
    return dc;
  }

  // ---- Pictures outside the game (ui: name -> file, dx, dy) ------------------------------------
  // The recruit page's capsule machine, the build shelf's stairs, spiral and railing, the campfire
  // wallpaper's camp: RGBA, and where the picture sits from the point it is put at.
  function ui(name) {
    const e = table().ui?.[name];
    if (!e) return null;
    const im = image(e[0]);
    return { w: im.w, h: im.h, data: im.data, dx: e[1], dy: e[2] };
  }

  return { object, objectIndex, objectPixels, part, game, picture, terrain, terrainImage, decal, ui, preload, table };
});
