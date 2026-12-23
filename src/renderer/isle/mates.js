/* global Sprites, Common, Catalog, Words */
// The card's 夥伴 page: dress-up, make a character, recruit, trophies, all drawn in the card (no
// window, no sideways scrolling). A copy of the macOS MatesView (mac/Sources/Deskmates/Mates/Mates.swift)
// and its drawing board (Drawing.swift); the list of what is shown is DeskCore Cast.collection(),
// which is the same as the engine's collection() in src/main/index.js. Keep the numbers in step.
(function () {
  // iso.js sits next to sprites.js; found from this file, whichever page loads it.
  const ISO_URL = new URL('../../shared/iso.js', document.currentScript?.src || location.href).href;
  // Item, part and achievement names come from the data tables in Chinese; English is looked up
  // when it is shown, in the shared table (shared/words.js, the Mac's DeskArt Words.table).
  const { english } = Words;

  // SF Symbols this page uses, on the island's 24 grid (kit.addIcons).
  const S = 'fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round"';
  const ICONS = {
    // trash.fill
    'mt-trash': '<path d="M9 2.8h6l.7 1.7H20a1 1 0 0 1 0 2H4a1 1 0 0 1 0-2h4.3zM5.4 7.8h13.2l-1 12.1a2 2 0 0 1-2 1.8H8.4a2 2 0 0 1-2-1.8z"/>',
    'mt-nosign': `<circle cx="12" cy="12" r="8.8" ${S} stroke-width="2"/><path d="M5.8 5.8l12.4 12.4" ${S} stroke-width="2"/>`,
    'mt-grid': `<rect x="3.2" y="3.2" width="7.4" height="7.4" rx="1.8" ${S} stroke-width="1.8"/><rect x="13.4" y="3.2" width="7.4" height="7.4" rx="1.8" ${S} stroke-width="1.8"/>`
      + `<rect x="3.2" y="13.4" width="7.4" height="7.4" rx="1.8" ${S} stroke-width="1.8"/><rect x="13.4" y="13.4" width="7.4" height="7.4" rx="1.8" ${S} stroke-width="1.8"/>`,
    'mt-brush': '<path d="M21.2 2.8c.5.5.4 1.2-.1 1.8l-7.6 9.1-2.9-2.9 9.1-7.6c.6-.5 1.3-.6 1.5-.4z"/><path d="M9.6 12.1l2.3 2.3c-.2 3-2.6 5.6-6.4 6.6L2.6 21.7l1.4-2.9c1-2.1.8-3.5 1.9-4.9 1-1.3 2.4-1.8 3.7-1.8z"/>',
    'mt-dice': '<path fill-rule="evenodd" d="M6 2.5h12A3.5 3.5 0 0 1 21.5 6v12a3.5 3.5 0 0 1-3.5 3.5H6A3.5 3.5 0 0 1 2.5 18V6A3.5 3.5 0 0 1 6 2.5zM7.8 6.2a1.6 1.6 0 1 0 0 3.2a1.6 1.6 0 1 0 0-3.2zM16.2 6.2a1.6 1.6 0 1 0 0 3.2a1.6 1.6 0 1 0 0-3.2zM12 10.4a1.6 1.6 0 1 0 0 3.2a1.6 1.6 0 1 0 0-3.2zM7.8 14.6a1.6 1.6 0 1 0 0 3.2a1.6 1.6 0 1 0 0-3.2zM16.2 14.6a1.6 1.6 0 1 0 0 3.2a1.6 1.6 0 1 0 0-3.2z"/>',
    'mt-pencil': `<path d="M15.6 4.4l4 4L8.4 19.6 3.4 20.6l1-5z" ${S} stroke-width="1.9"/><path d="M13.4 6.6l4 4" ${S} stroke-width="1.9"/>`,
    'mt-eraser': `<path d="M14.2 3.6l6.2 6.2-9.6 9.6H6.6L3.6 16.4c-.8-.8-.8-2 0-2.8z" ${S} stroke-width="1.9"/><path d="M8.8 9l6.2 6.2M10.8 19.4H20.4" ${S} stroke-width="1.9"/>`,
    'mt-pixel': '<path d="M3 15h6v6H3zm6-6h6v6H9zm6-6h6v6h-6z"/>',
    'mt-lr': `<path d="M3 12h18M7 7.6 3 12l4 4.4M17 7.6l4 4.4-4 4.4" ${S} stroke-width="2"/>`,
    'mt-undo': `<path d="M8.6 5.2 4 9.8l4.6 4.6" ${S} stroke-width="2"/><path d="M4.4 9.8H14a5.6 5.6 0 0 1 0 11.2h-3.4" ${S} stroke-width="2"/>`,
    'mt-dashsq': `<rect x="3.4" y="3.4" width="17.2" height="17.2" rx="3.6" ${S} stroke-width="1.9" stroke-dasharray="3.4 3"/>`,
    // chevron.up / .down / .left / .right, arrow.counterclockwise
    'mt-up': `<path d="M5.5 15.5 12 9l6.5 6.5" ${S} stroke-width="2.4"/>`,
    'mt-down': `<path d="M5.5 8.5 12 15l6.5-6.5" ${S} stroke-width="2.4"/>`,
    'mt-left': `<path d="M15.5 5.5 9 12l6.5 6.5" ${S} stroke-width="2.4"/>`,
    'mt-right': `<path d="M8.5 5.5 15 12l-6.5 6.5" ${S} stroke-width="2.4"/>`,
    'mt-reset': `<path d="M5.2 12a6.8 6.8 0 1 0 2-4.8" ${S} stroke-width="2.2"/><path d="M4.6 3.8v4.6h4.6" ${S} stroke-width="2.2"/>`,
    'mt-dashc': `<circle cx="12" cy="12" r="9.2" ${S} stroke-width="1.9" stroke-dasharray="2.6 2.8"/>`,
  };

  // ---- State that outlives the element (MatesUI): the card is built again on resize and when music
  // starts, and the page, the person being dressed and the drawing must stay as they were.
  const ui = {
    page: 'wardrobe', target: 'user', pulled: [], note: null, drawMode: false, fitSlot: null, // fitSlot: the slot the 位置 pad moves
    name: '', revealAt: 0, plan: null, // the name typed for the next character; when the last pull came out; how its row turns over
    recipe: { head: 'face', hat: 'hair', body: 'shirt', extra: 'none' }, colors: {},
    deleting: null, // the home-made character asking 刪掉？ (for 3 s)
    lastMade: null, // the last one 完成 made from parts: { key: for whom, of what, id, name } (finishParts)
    stage: null, // the stop of the unlock route opened (its level), null: the whole route
    road: null, // how far along the route is scrolled, null: just opened, to where you are (placeRoad)
  };
  let making = Promise.resolve(); // 完成, one press after the other: the next one knows what the last made (finishParts)
  let deleteTimer = null;
  // MatesUI.askDelete: the red 刪掉？ on one home-made tile, gone again after 3 s.
  const askDelete = (id) => {
    clearTimeout(deleteTimer);
    ui.deleting = id;
    if (id) deleteTimer = setTimeout(() => { ui.deleting = null; }, 3000);
  };
  const PAGES = [['wardrobe', '換裝', 'Wardrobe'], ['studio', '創角', 'Create'], ['gacha', '招募', 'Recruit'], ['trophies', '成就', 'Trophies']];

  // ---- Drawing board (Drawing.swift): 48 x 44 (Sprites.ART) ----
  const DW = Sprites.ART.W;
  const DH = Sprites.ART.H;
  const DCOLORS = [
    '#f6cfa6', '#e8b48a', '#c98e64', '#8d5a3c', '#ffffff', '#f4f4f6', '#c9ced8',
    '#8a91a3', '#4a4f5e', '#2a2b33', '#e2564a', '#b8323a', '#ff8fb1', '#f5a3a3',
    '#f0a35e', '#f0b54d', '#ffe066', '#a8d86a', '#7cc47f', '#4a8a4a', '#9ed8f0',
    '#5aa7ff', '#2c3a5a', '#8a6ad8', '#c27bff', '#b07a4a', '#6b4423', '#d97757',
  ];
  const blank = () => new Array(DW * DH).fill(null);
  const d = {
    px: blank(), tool: 'pen', color: '#3a2a20', mirror: true, pixelPerfect: true, note: null, saving: false,
    id: null, // which drawing is being changed (null: saved as a new one)
    loadedFor: null, // whose look, in what, it was opened for (another person or outfit opens it again)
    undo: [], ticket: 0, last: null, tip: null, down: false, rev: 0,
    get empty() { return !this.px.some(Boolean); },
    remember() {
      this.undo.push([this.px, this.id]);
      if (this.undo.length > 60) this.undo.shift();
    },
    load(p, id) {
      this.end();
      this.remember();
      this.px = p.slice();
      this.id = id;
      this.note = null;
      this.rev += 1;
    },
    // Going to read a picture: take a ticket; a late one doesn't paint over strokes made meanwhile.
    ask() { this.ticket += 1; return this.ticket; },
    loadTicket(p, id, t, L) {
      if (t !== this.ticket) return;
      if (p) this.load(p, id);
      else this.note = L('讀不到圖，等一下再試', "Couldn't load the picture. Try again in a moment");
    },
    clear() {
      this.ticket += 1;
      this.load(blank(), null);
    },
    back() {
      this.end();
      const top = this.undo.pop();
      if (!top) return;
      this.ticket += 1;
      [this.px, this.id] = top;
      this.rev += 1;
    },
    inside: (x, y) => x >= 0 && y >= 0 && x < DW && y < DH,
    // Only the last stamp is provisional. An L-shaped turn replaces its two
    // orthogonal steps with a diagonal. Restore what was under the stamp, even
    // when erasing, crossing the same line, or drawing over the mirror axis.
    stamp(p, x, y, c) {
      if (!this.inside(x, y)) { this.tip = null; return; }
      const index = y * DW + x;
      const reflected = this.mirror ? y * DW + DW - 1 - x : index;
      if (this.pixelPerfect) {
        const b = this.tip;
        if (b && b.index === index) return;
        let a = b && [b.x, b.y];
        if (b?.prev && Math.abs(b.prev[0] - x) === 1 && Math.abs(b.prev[1] - y) === 1
          && Math.abs(b.x - x) + Math.abs(b.y - y) === 1) {
          p[b.index] = b.under;
          p[b.reflected] = b.other;
          a = b.prev;
        }
        this.tip = { prev: a, x, y, index, reflected, under: p[index], other: p[reflected] };
      }
      p[index] = p[reflected] = c;
    },
    fill(p, x, y, c) {
      const from = p[y * DW + x];
      if (from === c) return;
      const stack = [[x, y]];
      while (stack.length) {
        const [a, b] = stack.pop();
        if (!this.inside(a, b) || p[b * DW + a] !== from) continue;
        p[b * DW + a] = c;
        stack.push([a + 1, b], [a - 1, b], [a, b + 1], [a, b - 1]);
      }
    },
    // The pointer is on cell (x, y); first = just pressed.
    stroke(x, y, first) {
      if (first) { this.remember(); this.last = this.tip = null; this.note = null; this.ticket += 1; }
      if (this.last && this.last[0] === x && this.last[1] === y) return;
      const p = this.px.slice();
      if (this.tool === 'fill') {
        if (!first || !this.inside(x, y)) return;
        this.fill(p, x, y, this.color);
        if (this.mirror) this.fill(p, DW - 1 - x, y, this.color);
      } else {
        const c = this.tool === 'erase' ? null : this.color;
        const [x0, y0] = this.last || [x, y];
        const n = Math.max(Math.abs(x - x0), Math.abs(y - y0), 1);
        for (let i = 1; i <= n; i++) { // joined up: a fast drag leaves no gaps
          const t = i / n;
          this.stamp(p, Math.round(x0 + (x - x0) * t), Math.round(y0 + (y - y0) * t), c);
        }
      }
      this.last = [x, y];
      if (p.some((v, i) => v !== this.px[i])) { this.px = p; this.rev += 1; }
    },
    press(x, y) {
      const first = !this.down;
      this.down = true;
      this.stroke(x, y, first);
    },
    end() { this.last = this.tip = null; this.down = false; },
  };

  // ---- Pictures: 1:1 pixel art (one fine pixel = 1 px), in whole device pixels ----------------

  let looksRev = 0; // home-made looks or custom sheets changed: pictures are drawn again
  let isoAsked = false;
  const icons = new Map();
  const OUTLINED = ['skin:', 'mix:', 'draw:', 'acc:'];
  // Device pixels per fine pixel for `s` px per fine pixel: whole, rounded down, so a picture is
  // never bigger than its box (at 125 % a 64 x 56 icon is drawn 1:1 in device pixels).
  const fine = (s) => Math.max(1, Math.floor(s * (window.devicePixelRatio || 1) + 1e-6));
  const whole = () => Math.max(1, Math.round(window.devicePixelRatio || 1));

  // The furniture and floors the gacha can give: the room engine draws them (loaded the first time
  // one is pulled; the island doesn't need it otherwise).
  function needIso() {
    if (window.Iso || isoAsked) return;
    isoAsked = true;
    const s = document.createElement('script');
    s.src = ISO_URL;
    s.onload = () => { icons.clear(); looksRev += 1; };
    document.head.append(s);
  }

  // The picture for an item or look id, as an offscreen canvas in device pixels (cached).
  function picture(id, s = 1) {
    const dpr = window.devicePixelRatio || 1;
    const key = `${id}|${s}|${dpr}|${looksRev}`;
    if (icons.has(key)) return icons.get(key);
    const [type, rest] = String(id).split(/:(.*)/s);
    let art = null; // the drawing, k device px per fine px
    const canvas = (w, h) => { const c = document.createElement('canvas'); c.width = w; c.height = h; const x = c.getContext('2d'); x.imageSmoothingEnabled = false; return [c, x]; };
    const character = (skin, opts) => {
      const k = fine(s);
      const [c, x] = canvas(Sprites.W * 2 * k, Sprites.H * 2 * k);
      Common.drawActorAt(x, 2 * k, 0, 0, { hue: 210, skin, accessory: opts.accessory }, 'rest', 0, 1, opts, Date.now());
      return c;
    };
    if (type === 'skin') art = character(rest, {});
    else if (type === 'acc' || type === 'accessory') {
      const k = fine(s);
      const [c, x] = canvas(64 * k, 56 * k);
      Sprites.drawAccessoryIcon(x, rest);
      art = c;
    }
    else if (type === 'mix' || type === 'draw' || type === 'custom') art = character(id, { prop: false });
    // A person as they look now: their look with their extra on ('look:<skin>|<extra>').
    else if (type === 'look') {
      const [skin, acc] = rest.split('|');
      art = character(skin || 'office', skin.includes(':') ? { prop: false, accessory: acc || undefined } : { accessory: acc || undefined });
    }
    else if (window.Iso) {
      // Big furniture is drawn at half (PixelIcon's fit): it has to sit in the 64 x 56 box.
      let src = null;
      if (type === 'obj') src = Iso.objectSprite(rest, false, { frame: 0, active: true, now: Date.now(), hour: 12, meeting: true })?.canvas;
      else if (type === 'sky') src = Iso.skyIcon(rest);
      else if (type === 'block' && Iso.BLOCKS[rest]) src = Iso.blockSprite(rest)?.canvas;
      else if (type === 'floor' || type === 'wall') {
        const [c, x] = canvas(32, 32);
        const f = (type === 'floor' ? Iso.FLOORS : Iso.WALLS)[rest];
        x.fillStyle = f?.base || '#888';
        if (type === 'floor') { x.beginPath(); x.moveTo(16, 6); x.lineTo(31, 14); x.lineTo(16, 22); x.lineTo(1, 14); x.fill(); } else {
          x.fillRect(4, 3, 24, 24);
          x.fillStyle = f?.trim || '#444';
          x.fillRect(4, 23, 24, 4);
        }
        src = c;
      }
      if (src) {
        const big = src.width > 64 || src.height > 56;
        const k = fine(big ? s / 2 : s);
        const [c, x] = canvas(src.width * k, src.height * k);
        x.drawImage(src, 0, 0, c.width, c.height);
        art = c;
        // Shown at its size in px (half for a big one), even where a device pixel can't be halved (100 %).
        art.css = [src.width * s * (big ? 0.5 : 1), src.height * s * (big ? 0.5 : 1)];
      }
    } else if (type === 'obj' || type === 'floor' || type === 'wall' || type === 'block' || type === 'sky') needIso();
    if (!art) return null;
    // Characters get a 1 px dark rim (black 55 %, four offsets): the white knight shows on the white tile.
    if (!OUTLINED.some((p) => id.startsWith(p))) { icons.set(key, art); return art; }
    const o = whole();
    const sil = canvas(art.width, art.height);
    sil[1].drawImage(art, 0, 0);
    sil[1].globalCompositeOperation = 'source-in';
    sil[1].fillStyle = '#000';
    sil[1].fillRect(0, 0, art.width, art.height);
    const [c, x] = canvas(art.width + 2 * o, art.height + 2 * o);
    x.globalAlpha = 0.55;
    for (const [dx, dy] of [[-o, 0], [o, 0], [0, -o], [0, o]]) x.drawImage(sil[0], o + dx, o + dy);
    x.globalAlpha = 1;
    x.drawImage(art, o, o);
    icons.set(key, c);
    return c;
  }

  // A placeholder <i class="mt-ic" data-ic=id> gets its picture, centred in its box on whole device pixels.
  // Where a picture has anything in it (device pixels), so a fitted one fills its box with the thing
  // itself, not the room left round it.
  const inks = new WeakMap();
  function inkBox(src) {
    if (inks.has(src)) return inks.get(src);
    let box = { x: 0, y: 0, w: src.width, h: src.height };
    try {
      const d = src.getContext('2d').getImageData(0, 0, src.width, src.height).data;
      let x0 = src.width, y0 = src.height, x1 = -1, y1 = -1;
      for (let y = 0; y < src.height; y++) for (let x = 0; x < src.width; x++) {
        if (d[(y * src.width + x) * 4 + 3] < 8) continue;
        if (x < x0) x0 = x;
        if (x > x1) x1 = x;
        if (y < y0) y0 = y;
        if (y > y1) y1 = y;
      }
      if (x1 >= x0) box = { x: x0, y: y0, w: x1 - x0 + 1, h: y1 - y0 + 1 };
    } catch { /* a picture we can't read: whole */ }
    inks.set(src, box);
    return box;
  }
  function fillIcons(root) {
    const dpr = window.devicePixelRatio || 1;
    for (const box of root.querySelectorAll('[data-ic]')) {
      let src = picture(box.dataset.ic, Number(box.dataset.s) || 1);
      if (!src) continue;
      // Fitted: cut down to what's drawn, shown as big as the box holds.
      if (box.dataset.fit) {
        const ink = inkBox(src);
        const cut = document.createElement('canvas');
        cut.width = ink.w;
        cut.height = ink.h;
        cut.getContext('2d').drawImage(src, ink.x, ink.y, ink.w, ink.h, 0, 0, ink.w, ink.h);
        if (src.css) cut.css = [src.css[0] * (ink.w / src.width), src.css[1] * (ink.h / src.height)];
        src = cut;
      }
      const c = document.createElement('canvas');
      c.width = src.width;
      c.height = src.height;
      c.getContext('2d').drawImage(src, 0, 0);
      const bw = box.offsetWidth * dpr || 64 * dpr;
      const bh = box.offsetHeight * dpr || 56 * dpr;
      let [cw, ch] = src.css ? src.css.map((v) => v * dpr) : [c.width, c.height];
      // data-fit: as big as the box holds in whole steps (crisp), or smaller to fit (the route's own marker).
      if (box.dataset.fit) {
        const pad = (box.offsetWidth >= 48 ? 8 : 0) * dpr; // a little room round it in a tile, none in a small one
        const room = Math.min((bw - pad) / cw, (bh - pad) / ch);
        const k = room >= 1 ? Math.min(3, Math.floor(room)) : room;
        cw *= k;
        ch *= k;
        c.style.imageRendering = 'pixelated';
      }
      c.style.width = `${cw / dpr}px`;
      c.style.height = `${ch / dpr}px`;
      c.style.left = `${Math.round((bw - cw) / 2) / dpr}px`;
      c.style.top = `${Math.round((bh - ch) / 2) / dpr}px`;
      box.append(c);
    }
  }

  // A character as the 48 x 44 drawing to start from: a drawn one comes back as it was, with its id;
  // anyone else is drawn standing still and the drawing box cut out over the body (Sprites.ART.X, Y).
  function artOf(skin, settings) {
    const dr = skin.startsWith('draw:') && (settings.characters?.drawings || []).find((x) => `draw:${x.id}` === skin);
    if (dr?.art?.base) return { px: Array.isArray(dr.art.base) ? Sprites.fitArt(dr.art.base.slice()) : Sprites.decodeArt(dr.art.base), id: dr.art.motion ? null : dr.id };
    const c = document.createElement('canvas');
    c.width = Sprites.W * Sprites.RES;
    c.height = Sprites.H * Sprites.RES;
    const x = c.getContext('2d');
    Common.drawActorAt(x, Sprites.RES, 0, 0, { hue: 210, skin }, 'rest', 0, 1, { prop: false }, Date.now());
    const px = x.getImageData(Sprites.ART.X, Sprites.ART.Y, DW, DH).data;
    const hex = (i) => `#${[px[i], px[i + 1], px[i + 2]].map((v) => v.toString(16).padStart(2, '0')).join('')}`;
    return { px: Array.from({ length: DW * DH }, (_, i) => (px[i * 4 + 3] > 128 ? hex(i * 4) : null)), id: null };
  }

  // ---- What the page shows (Cast.collection / collection() in src/main/index.js) --------------

  let cache = { s: null, p: null, lang: null, m: null, looks: '' };
  function collection(kit) {
    const s = kit.settings();
    const p = kit.progress();
    if (!s || !p) return null;
    const lang = kit.L('zh', 'en');
    // AI mates of each project folder can wear their own look: those given one, and those on screen now.
    const names = new Set(Object.keys(s.characters?.projects || {}));
    for (const a of kit.actors?.() || []) if (a.kind === 'ai' && a.name) names.add(a.name);
    names.delete('__proto__');
    const projects = [...names].sort((a, b) => a.localeCompare(b, undefined, { sensitivity: 'base' }));
    if (cache.s === s && cache.p === p && cache.lang === lang && cache.projects === projects.join('\n')) return cache.m;
    const nm = (zh) => kit.L(zh, english(zh));
    const chars = s.characters || {};
    const looks = JSON.stringify([chars.customs, chars.drawings, chars.fits]);
    if (looks !== cache.looks) { cache.looks = looks; icons.clear(); looksRev += 1; }
    const owned = new Set(p.owned || []);
    const listed = Catalog.ITEMS.filter((i) => i.rarity !== 'secret' || owned.has(i.id)); // a secret one shows once owned
    const stats = { ...(p.stats || {}), owned: owned.size, totalItems: listed.length };
    const slot = (target, name, x) => ({ target, name, skin: x?.skin || '', accessory: x?.accessory || null });
    const m = {
      coins: p.coins || 0, bonus: p.bonus || 0, level: p.level || 1, pullCost: Catalog.PULL_COST, refund: Catalog.DUPLICATE_REFUND,
      items: listed.map((i) => ({ id: i.id, type: i.type, rarity: i.rarity, name: nm(i.name), owned: owned.has(i.id) })),
      achievements: Catalog.ACHIEVEMENTS.map((a) => ({
        id: a.id, name: nm(a.name), desc: nm(a.desc), done: !!p.achievements?.[a.id],
        count: stats[a.count] || 0, goal: typeof a.goal === 'string' ? stats[a.goal] || 0 : a.goal,
      })),
      fits: chars.fits && typeof chars.fits === 'object' ? chars.fits : {},
      homemade: [
        ...(chars.customs || []).map((x) => ({ id: `mix:${x.id}`, name: x.name })),
        ...(chars.drawings || []).filter((x) => !x.friend).map((x) => ({ id: `draw:${x.id}`, name: x.name })),
      ],
      people: [
        // Your name: only the stock one is translated (Words.userName).
        slot('user', !s.userName || s.userName === '你' ? nm('你') : s.userName, chars.user),
        slot('ai', nm('AI 夥伴'), chars.ai),
        ...projects.map((name) => {
          const own = Object.hasOwn(chars.projects || {}, name) ? chars.projects[name] : null;
          return { ...slot(`project:${name}`, name, own || chars.ai), own: !!own };
        }),
        ...(chars.residents || []).map((r) => slot(`resident:${r.id}`, r.name, r)),
      ],
      parts: Object.fromEntries(Object.entries(Sprites.PARTS).map(([kind, opts]) => [kind, Object.entries(opts).map(([key, name]) => {
        const from = Sprites.PART_FROM[`${kind}:${key}`];
        return { key, name: nm(name), open: !from || owned.has(`skin:${from}`) };
      })])),
      swatches: Sprites.SWATCHES,
    };
    m.item = (id) => m.items.find((i) => i.id === id);
    // The unlock route (Catalog.STAGES): stops reached are 'done', the one after them 'next', the rest 'later'.
    // Lv1's stop holds what the machine has from the start; each other stop what its level puts in.
    Object.assign(m, { xp: p.xp || 0, levelFloor: p.levelFloor || 0, levelCeil: p.levelCeil || 50, open: p.open || m.level, gifts: p.gifts || [] });
    const nextLevel = Catalog.STAGES.find((st) => st.level > m.open)?.level;
    m.route = Catalog.STAGES.map((st) => {
      const ids = st.level === 1 ? Catalog.poolFor(1).map((i) => i.id) : st.items;
      const items = ids.map((id) => m.item(id)).filter(Boolean);
      return {
        level: st.level, name: nm(st.name), icon: st.icon, land: st.land || 0, items, have: items.filter((i) => i.owned).length,
        state: st.level <= m.open ? 'done' : st.level === nextLevel ? 'next' : 'later',
      };
    });
    // What the machine holds at this level (the stops reached), and the duplicates-in-a-row bar.
    m.pool = m.route.filter((st) => st.state === 'done').flatMap((st) => st.items);
    // The festivals on now (Catalog.EVENTS) and their sets: during one some pulls bring what of its set isn't owned yet.
    m.events = Catalog.eventsAt().map((f) => ({ id: f.id, name: nm(f.name), to: f.to, share: Catalog.EVENT_SHARE, items: f.items.map((id) => m.item(id)).filter(Boolean) }));
    m.season = new Set(m.events.flatMap((e) => e.items.map((i) => i.id)));
    Object.assign(m, { dupes: p.dupes || 0, dupePity: Catalog.DUPE_PITY });
    // What each page shows, as text: a page is drawn again only when this (or the page's own state) changes,
    // not on every progress tick (a button replaced between press and release swallows the click).
    m.keys = {
      wardrobe: JSON.stringify([m.people, m.homemade, m.items.filter((i) => i.type === 'skin' || i.type === 'accessory')]),
      studio: JSON.stringify([m.people, m.parts]),
      gacha: JSON.stringify([m.items.length, m.items.filter((i) => i.owned).length, m.level, m.open, m.gifts, m.dupes, m.events.map((e) => e.id).join()]),
      route: JSON.stringify([m.items.filter((i) => i.owned).length, m.level, m.open, m.gifts]),
      trophies: JSON.stringify(m.achievements),
    };
    cache = { s, p, lang, m, looks: cache.looks, projects: projects.join('\n') };
    return m;
  }

  // The engine's refusals are in Chinese; the Mac says them in either language (Words.t).
  function says(err, L) {
    const cost = /^金幣不足（需要 (\d+)）$/.exec(err || '');
    if (cost) return L(err, `Not enough coins (it costs ${cost[1]})`);
    const EN = {
      '最多做 12 個角色，先刪掉一個吧': 'You can make up to 12 characters. Delete one first',
      '最多畫 12 個角色，先刪掉一個吧': 'You can draw up to 12 characters. Delete one first',
      '先畫點東西吧': 'Draw something first', '這張圖是空的': 'Draw something first', '圖的大小不對': 'The picture is the wrong size',
      '沒有升級禮物可以領': 'No level-up gift to open',
    };
    return L(err, EN[err] || err);
  }

  let added = false;
  // The recruit page's capsule machine (the Mac's CapsuleMachine): src/art/ui/machine.png, two
  // pixels an art pixel, shown three px an art pixel on whole device pixels.
  function drawMachine(c) {
    const dpr = window.devicePixelRatio || 1;
    const S = Math.max(1, Math.round(3 * dpr));
    c.width = 32 * S;
    c.height = 40 * S;
    c.style.width = `${(32 * S) / dpr}px`;
    c.style.height = `${(40 * S) / dpr}px`;
    const pic = window.Art?.ui('machine');
    if (!pic) return;
    const src = document.createElement('canvas');
    src.width = pic.w;
    src.height = pic.h;
    src.getContext('2d').putImageData(new ImageData(new Uint8ClampedArray(pic.data), pic.w, pic.h), 0, 0);
    const x = c.getContext('2d');
    x.imageSmoothingEnabled = false;
    x.drawImage(src, 0, 0, c.width, c.height);
  }
  // A placeholder for an item's picture (fillIcons draws it). At twice the size its box is twice as big too.
  const picTag = (esc, id, s = 1) => `<i class="mt-ic${s === 2 ? ' big' : ''}" data-ic="${esc(id)}"${s !== 1 ? ` data-s="${s}"` : ''}></i>`;

  function make(w, kit) {
    const { L, esc, ic, desk } = kit;
    if (!added) { kit.addIcons(ICONS); added = true; }
    // Next to other elements the grids take more rows: it scrolls down (Island.swift, w < 1000).
    const el = kit.plate(`mates${w < 1000 ? ' narrow' : ''}`, w);
    el.innerHTML = '<div class="mt"><div class="mt-head"></div><div class="mt-body"></div></div>';
    const head = el.querySelector('.mt-head');
    const body = el.querySelector('.mt-body');
    let board = null;
    let tools = null;
    let prev = null;
    let headKey = '';
    let bodyKey = '';
    let toolsKey = '';
    let boardKey = '';
    let shownAt = 0;
    let appeared = null; // the draw studio was opened for this person (onAppear)

    const person = (m) => m.people.find((p) => p.target === ui.target) || m.people[0];
    const skinID = (skin) => (skin.includes(':') ? skin : `skin:${skin || 'office'}`);
    // At twice the size its box is twice as big too (else the picture hangs out over what is under it).
    const pic = (id, s = 1) => picTag(esc, id, s);
    const look = (on) => (on === 'pri' ? ' pri' : on === null ? ' act' : on ? ' on' : '');
    // on: true chosen, false a choice not taken, null a button that does something, 'pri' the primary one.
    const cap = (title, on, act, icon = null) => `<div class="mt-cap${look(on)}" ${act}>${icon ? ic(icon) : ''}${esc(title)}</div>`;
    const tile = (on, act, inner, locked = false) => `<div class="mt-tile${on ? ' on' : ''}${locked ? ' locked' : ''}" ${act}>${inner}</div>`;
    const row = (label, inner) => `<div class="mt-row"><label>${esc(label)}</label><div class="mt-grid">${inner}</div></div>`;
    // What the new character is called (empty: the usual 我的角色 N). A secret name works here too.
    const nameField = (dflt) => `<input class="mt-name" maxlength="16" spellcheck="false" placeholder="✎ ${esc(dflt)}" title="${esc(L('取個名字', 'Name it'))}" value="${esc(ui.name)}">`;
    const partsName = (m) => L(`我的角色 ${m.homemade.filter((h) => h.id.startsWith('mix:')).length + 1}`, `My Character ${m.homemade.filter((h) => h.id.startsWith('mix:')).length + 1}`);

    // ---- Top: four capsules, then coins and level on the right ----
    function drawHead(m) {
      const gifts = m?.gifts.length || 0;
      head.innerHTML = PAGES.map(([id, zh, en]) => cap(L(zh, en), ui.page === id, `data-page="${id}"${id === 'gacha' && gifts ? ' data-dot="1"' : ''}`)).join('')
        + '<span class="mt-sp"></span>'
        + (ui.note ? `<span class="mt-note">${esc(ui.note)}</span>` : '')
        + (m ? `<span class="mt-coin" title="${esc(Common.coinRingTip(m.bonus, L))}">${Common.coinRing(m.bonus)}<span>${m.coins}</span></span><span class="mt-lv" data-lvgo="1">Lv ${m.level}<i class="mt-xp"><b data-xp></b></i></span>` : '');
      xpKey = '';
    }
    // The level bars and "還差 N" follow the XP where they are, without drawing the page again (a button
    // replaced between press and release would swallow the click).
    let xpKey = '';
    function fillXP(m) {
      const key = m ? [m.xp, m.level, headKey, bodyKey].join('|') : '';
      if (!m || key === xpKey) return;
      xpKey = key;
      const span = m.levelCeil - m.levelFloor;
      const got = m.xp - m.levelFloor;
      const left = Math.max(0, Math.ceil(span - got));
      const pct = span > 0 ? Math.max(0, Math.min(100, (got / span) * 100)) : 100;
      for (const b of el.querySelectorAll('[data-xp]')) b.style.width = `${pct.toFixed(1)}%`;
      for (const t of el.querySelectorAll('[data-xp-left]')) t.textContent = String(left);
      const lv = head.querySelector('.mt-lv');
      if (lv) lv.title = L(`經驗 ${got}/${span}，再 ${left} 升到 Lv.${m.level + 1}`, `${got}/${span} XP, ${left} more to Lv.${m.level + 1}`);
    }

    function whoHelp(x) {
      if (x.target === 'ai') return L('沒自己換過的 AI 夥伴都穿這套', 'Every AI mate without its own look wears this');
      if (!x.target.startsWith('project:')) return x.name;
      return x.own ? L(`在「${x.name}」工作的 AI 夥伴（右鍵可改回跟 AI 夥伴一樣）`, `AI mates working in ${x.name} (right-click to match AI Mate again)`)
        : L(`在「${x.name}」工作的 AI 夥伴：換一套，就只有它穿`, `AI mates working in ${x.name}: pick a look just for them`);
    }

    // ---- Wardrobe: who, then look, then extra ----
    function wardrobe(m) {
      const p = person(m);
      // Only what has been pulled (and whatever this one wears now): what's still to come stays a surprise.
      const skins = m.items.filter((i) => i.type === 'skin' && (i.owned || p.skin === i.id.slice(5)));
      const worn = Sprites.wornList(p.accessory);
      const accs = m.items.filter((i) => i.type === 'accessory' && (i.owned || worn.includes(i.id.slice(4))));
      // The one being dressed, big on the left, as they look now; a little hop when that changes.
      const look = `look:${p.skin || 'office'}|${p.accessory || ''}`;
      const hop = ui.look && ui.look !== look && ui.lookWho === p.target;
      ui.look = look;
      ui.lookWho = p.target;
      return `<div class="mt-ward"><div class="mt-wleft"><div class="mt-prev mt-wprev${hop ? ' hop' : ''}"><i class="mt-ic big" data-ic="${esc(look)}" data-s="2"></i></div>${fitPad(m, p)}</div><div class="mt-wcol">`
        // Who: you, AI Mate (what every AI mate wears by default), each project's AI mates, residents. Scrolls sideways when full.
        + `<div class="mt-people">${m.people.map((x) => tile(x.target === p.target, `data-who="${esc(x.target)}" title="${esc(whoHelp(x))}"`,
          `${pic(skinID(x.skin))}<b>${x.target.startsWith('project:') ? ic('folder') : ''}${esc(x.name)}</b>`)).join('')}</div>`
        + row(L('角色', 'Look'), skins.map((i) => tile(p.skin === i.id.slice(5), `data-skin="${esc(i.id.slice(5))}"`, pic(i.id), !i.owned)).join('')
          // Your own (HomemadeTile): the pointer on one shows a cross; the cross asks 刪掉？, that deletes it.
          + m.homemade.map((h) => `<div class="mt-own${ui.deleting === h.id ? ' asking' : ''}" title="${esc(h.name)}">${tile(p.skin === h.id, `data-skin="${esc(h.id)}"`, pic(h.id))}`
            + (ui.deleting === h.id ? `<div class="mt-del" data-del="${esc(h.id)}">${ic('mt-trash')}<span>${esc(L('刪掉？', 'Delete?'))}</span></div>`
              : `<div class="mt-x" data-ask="${esc(h.id)}">${ic('xmark')}</div>`) + '</div>').join(''))
        // Extras, grouped by slot (head, eyes, nose and mouth, neck, waist, back) under a small heading, one a slot;
        // a press puts one on or takes it off (the one worn in its slot comes off; the tooltip says which). 🚫 takes them all off.
        + row(L('配件', 'Extra'), tile(!worn.length, 'data-acc=""', `<i class="mt-ic none">${ic('mt-nosign')}</i>`)
          + bySlot(accs).map(([slot, items]) => (slot ? `<span class="mt-slot">${esc(SLOT_NAMES()[slot])}</span>` : '')
            + items.map((i) => tile(worn.includes(i.id.slice(4)), `data-acc="${esc(i.id.slice(4))}" title="${esc(accHelp(m, i, worn))}"`, pic(i.id), !i.owned)).join('')).join(''))
        + '</div></div>';
    }

    // 調整位置: under the preview, nudge the extra worn now (and every extra in its slot) on this look,
    // one fine pixel a press; the middle puts it back. Kept per look (character-edits.js fit).
    const SLOT_NAMES = () => ({ top: L('頭頂', 'Head'), eyes: L('眼睛', 'Eyes'), mouth: L('口鼻', 'Face'), neck: L('脖子', 'Neck'), hips: L('腰', 'Waist'), behind: L('背後', 'Back') });
    // The extras by slot, in Sprites.SLOTS order; any whose slot isn't known last, with no heading ('').
    function bySlot(accs) {
      const slot = (i) => Sprites.extraSlot(i.id.slice(4)) || '';
      return [...Sprites.SLOTS, ''].map((s) => [s, accs.filter((i) => (s ? slot(i) === s : !Sprites.SLOTS.includes(slot(i))))])
        .filter(([, g]) => g.length);
    }
    // An extra's tooltip: its name, then where it's worn, and whom it replaces in that slot (or that a press takes it off).
    function accHelp(m, i, worn) {
      const key = i.id.slice(4);
      const slot = Sprites.extraSlot(key);
      if (!slot) return i.name;
      const on = { top: L('戴在頭頂', 'Worn on the head'), eyes: L('戴在眼睛', 'Worn on the eyes'), mouth: L('戴在口鼻', 'Worn on the face'),
        neck: L('戴在脖子', 'Worn around the neck'), hips: L('戴在腰上', 'Worn at the waist'), behind: L('戴在背後', 'Worn on the back') }[slot];
      if (worn.includes(key)) return `${i.name}\n${L(`${on}・按一下拿下`, `${on} · click to take off`)}`;
      const swap = worn.filter((w) => Sprites.extraSlot(w) === slot).map((w) => m.items.find((x) => x.id === `acc:${w}`)?.name || w);
      if (!swap.length) return `${i.name}\n${on}`;
      return `${i.name}\n${L(`${on}，會換掉${swap.join('、')}`, `${on}, replaces ${swap.join(', ')}`)}`;
    }
    // The slot the pad moves: the one last put on (ui.fitSlot), else the last of the worn ones.
    function fitSlotOf(p) {
      const slots = Sprites.wornList(p.accessory).map(Sprites.extraSlot);
      return slots.includes(ui.fitSlot) ? ui.fitSlot : slots[slots.length - 1] || null;
    }
    function fitPad(m, p) {
      const slot = fitSlotOf(p);
      const skin = p.skin || 'office';
      if (!slot || skin === 'auto') return '';
      const names = SLOT_NAMES();
      const name = names[slot];
      const slots = Sprites.wornList(p.accessory).map(Sprites.extraSlot);
      const at = (Object.hasOwn(m.fits, skin) && m.fits[skin]?.[slot]) || [0, 0];
      const moved = !!(at[0] || at[1]);
      const key = (dx, dy, icon, label) => `<button class="mt-nudge" data-nudge="${dx},${dy}" aria-label="${esc(label)}">${ic(icon)}</button>`;
      return `<div class="mt-fit" title="${esc(L(`這個角色戴在${name}的配件都會跟著移動`, `Moves every ${name.toLowerCase()} extra on this look`))}">`
        + (slots.length > 1
          ? `<div class="mt-fitslots">${slots.map((x) => `<button class="mt-fitslot${x === slot ? ' on' : ''}" data-fitslot="${x}">${esc(names[x])}</button>`).join('')}</div>`
          : `<span>${esc(L(`位置・${name}`, `Fit · ${name}`))}</span>`)
        + '<div class="mt-dpad">'
        + `<i></i>${key(0, -1, 'mt-up', L('往上', 'Up'))}<i></i>`
        + `${key(-1, 0, 'mt-left', L('往左', 'Left'))}`
        + `<button class="mt-nudge${moved ? '' : ' off'}" data-nudge="reset" aria-label="${esc(L('放回原位', 'Reset'))}" title="${esc(L('放回原位', 'Reset'))}">${ic('mt-reset')}</button>`
        + `${key(1, 0, 'mt-right', L('往右', 'Right'))}`
        + `<i></i>${key(0, 1, 'mt-down', L('往下', 'Down'))}<i></i></div></div>`;
    }

    // ---- Create: parts (preview left, rows right) or drawing (board left, tools right) ----
    function modeSwitch(m) {
      const who = person(m)?.name || '';
      return `<div class="mt-mode">${cap(L('拼零件', 'Parts'), !ui.drawMode, 'data-mode="parts"', 'mt-grid')}`
        + `${cap(L('自己畫', 'Draw'), ui.drawMode, 'data-mode="draw"', 'mt-brush')}${cap(L('匯入角色', 'Import'), null, 'data-mode="import"')}<span>${esc(L(`做好穿在${who}身上`, `${who} will wear it`))}</span></div>`;
    }
    function parts(m) {
      const kinds = [['head', L('頭', 'Head')], ['hat', L('頭髮', 'Hair')], ['body', L('身體', 'Body')], ['extra', L('配件', 'Extra')]];
      const colours = [['skin', L('膚色', 'Skin')], ['body', L('衣服', 'Top')], ['leg', L('褲子', 'Legs')], ['boot', L('鞋子', 'Shoes')], ['hair', L('髮色', 'Hair')]];
      return `<div class="mt-studio"><div class="mt-left"><div class="mt-prev"></div>${nameField(partsName(m))}`
        + `<div class="mt-pair">${cap(L('隨機', 'Random'), null, 'data-random="1"', 'mt-dice')}${cap(L('完成', 'Done'), 'pri', 'data-done="1"', 'check')}</div></div>`
        + `<div class="mt-right">${modeSwitch(m)}`
        // Parts of characters not pulled yet aren't shown (the one in use stays).
        + kinds.map(([kind, label]) => `<div class="mt-prow"><label>${esc(label)}</label>${(m.parts[kind] || []).filter((x) => x.open || ui.recipe[kind] === x.key).map((x) => `<div class="mt-small${ui.recipe[kind] === x.key ? ' on' : ''}${x.open ? '' : ' locked'}" data-part="${kind}" data-key="${esc(x.key)}">${esc(x.name)}</div>`).join('')}</div>`).join('')
        + colours.map(([kind, label]) => `<div class="mt-prow sw"><label>${esc(label)}</label>${(m.swatches[kind] || []).map((hex) => `<div class="mt-sw${ui.colors[kind] === hex ? ' on' : ''}" data-colour="${kind}" data-hex="${hex}" style="background:${hex}"></div>`).join('')}</div>`).join('')
        + '</div></div>';
    }
    const recipe = () => ({ head: ui.recipe.head || 'face', hat: ui.recipe.hat || 'hair', body: ui.recipe.body || 'shirt', extra: ui.recipe.extra || 'none', colors: { ...ui.colors } });
    // The preview: the recipe as a 64 x 56 character, two px per fine pixel, in its 140 x 120 box.
    function drawPreview() {
      if (!prev) return;
      Sprites.SKINS['mix:__isle'] = Sprites.skinFor(recipe());
      icons.forEach((_, k) => { if (k.startsWith('mix:__isle|')) icons.delete(k); });
      prev.innerHTML = `<i class="mt-ic big" data-ic="mix:__isle" data-s="2"></i>`;
      fillIcons(prev);
    }
    // 完成: saved under the typed name, or "我的角色 N", and worn at once. The same person and the same parts
    // again (pressed twice): the one just made is saved again, under a new name if one was typed, not one
    // more made (the Mac's finishParts).
    async function finishParts(target, rec) {
      const m = collection(kit);
      ui.note = null;
      if (await trySecret(m, target)) return;
      const key = JSON.stringify([target, rec.head, rec.hat, rec.body, rec.extra, Object.entries(rec.colors).sort()]);
      const again = ui.lastMade?.key === key ? ui.lastMade : null;
      const name = ui.name.trim() || again?.name || partsName(m);
      const r = await desk.invoke('custom:save', { id: again?.id, name, recipe: rec }).catch(() => null);
      if (!r?.id) { ui.note = r?.error ? says(r.error, L) : L('存不了，等一下再試', "Couldn't save. Try again in a moment"); return; }
      ui.lastMade = { key, id: r.id, name };
      ui.name = '';
      bodyKey = '';
      desk.invoke('equip', { target, skin: `mix:${r.id}` });
      Sprites.SKINS['mix:__fx'] = Sprites.skinFor(rec);
      icons.forEach((_, k) => { if (k.startsWith('mix:__fx|')) icons.delete(k); });
      const who = m.people.find((x) => x.target === target)?.name || '';
      celebrate({ id: 'mix:__fx', title: L('做好了！', 'Made it!'), sub: L(`${name}・穿在${who}身上`, `${name} · worn by ${who}`) });
    }
    const finish = (target, rec = recipe()) => { making = making.then(() => finishParts(target, rec)).catch(() => {}); };
    function randomize(m) {
      for (const kind of ['head', 'hat', 'body', 'extra']) {
        const open = (m.parts[kind] || []).filter((x) => x.open);
        if (open.length) ui.recipe[kind] = open[Math.floor(Math.random() * open.length)].key;
      }
      for (const [kind, list] of Object.entries(m.swatches)) ui.colors[kind] = list[Math.floor(Math.random() * list.length)];
    }

    function draw(m) {
      return `<div class="mt-studio"><canvas class="mt-board"></canvas><div class="mt-dright">${modeSwitch(m)}<div class="mt-tools"></div></div></div>`;
    }
    const pill = (title, icon, on, act) => `<div class="mt-pill${look(on)}" ${act}>${ic(icon)}${esc(title)}</div>`;
    function drawTools() {
      if (!tools) return;
      const chars = kit.settings().characters || {};
      const old = d.id && (chars.drawings || []).find((x) => x.id === d.id && !x.friend);
      const mine = (chars.drawings || []).filter((x) => !x.friend).length;
      tools.innerHTML = `<div class="mt-pills">${pill(L('筆', 'Pen'), 'mt-pencil', d.tool === 'pen', 'data-tool="pen"')}${pill(L('橡皮擦', 'Eraser'), 'mt-eraser', d.tool === 'erase', 'data-tool="erase"')}`
        + `${pill(L('油漆桶', 'Fill'), 'drop', d.tool === 'fill', 'data-tool="fill"')}</div>`
        + `<div class="mt-pills">${pill(L('左右對稱', 'Mirror'), 'mt-lr', d.mirror, 'data-mirror="1"')}
          <button type="button" class="mt-pill${d.pixelPerfect ? ' on' : ''}" data-perfect="1" aria-pressed="${d.pixelPerfect}"
            title="${L('筆和橡皮擦會自動修掉斜線轉角多出的一格。畫直角時可關閉。', 'Trim extra corners on pen and eraser strokes. Turn off for square corners.')}">${ic('mt-pixel')}Pixel Perfect</button></div>`
        + `<div class="mt-pal">${DCOLORS.map((hex) => `<div class="mt-pc${d.color === hex && d.tool !== 'erase' ? ' on' : ''}" data-pen="${hex}"><i style="background:${hex}"></i></div>`).join('')}</div>`
        + `<div class="mt-pills">${pill(L('復原', 'Undo'), 'mt-undo', null, 'data-undo="1"')}${pill(L('空白重來', 'Clear'), 'mt-dashsq', null, 'data-clear="1"')}`
        + `${pill(L('用現在的樣子', 'Start from current look'), 'person', null, 'data-look="1"')}${pill('PNG ↓', 'mt-grid', null, `data-png="1" title="${esc(L('匯出 PNG', 'Export PNG'))}"`)}</div>`
        + `<div class="mt-save">${nameField(old?.name || L(`我畫的角色 ${mine + 1}`, `My drawing ${mine + 1}`))}${pill(d.saving ? L('存檔中…', 'Saving…') : L('完成，穿上', 'Done, wear it'), 'check', 'pri', 'data-save="1"')}`
        + `${d.note ? `<span>${esc(d.note)}</span>` : ''}</div>`;
    }
    // The board: 6 px a cell on a dark checkerboard, the mirror line down the middle.
    function drawBoard() {
      if (!board) return;
      const dpr = window.devicePixelRatio || 1;
      const W = Math.round(DW * 6 * dpr);
      const H = Math.round(DH * 6 * dpr);
      if (board.width !== W || board.height !== H) { board.width = W; board.height = H; }
      const x = board.getContext('2d');
      x.clearRect(0, 0, W, H);
      const at = (v) => Math.round(v * 6 * dpr);
      for (let y = 0; y < DH; y++) {
        for (let xx = 0; xx < DW; xx++) {
          const c = d.px[y * DW + xx];
          x.fillStyle = c || ((xx + y) % 2 === 0 ? 'rgba(255,255,255,0.05)' : 'rgba(255,255,255,0.09)');
          x.fillRect(at(xx), at(y), at(xx + 1) - at(xx), at(y + 1) - at(y));
        }
      }
      if (d.mirror) {
        x.fillStyle = 'rgba(255,255,255,0.15)';
        x.fillRect(Math.round(W / 2 - dpr / 2), 0, Math.max(1, Math.round(dpr)), H);
      }
    }
    async function saveDrawing(m) {
      const p = person(m);
      if (!p || d.saving) return;
      if (await trySecret(m, p.target)) return;
      if (d.saving) return; // pressed twice: the other press got here first
      if (d.empty) { d.note = L('先畫點東西吧', 'Draw something first'); return; }
      d.saving = true;
      const chars = kit.settings().characters || {};
      // Only the front is drawn here: other poses (drawn in an older version) stay as they were.
      const old = d.id && (chars.drawings || []).find((x) => x.id === d.id && !x.friend);
      const mine = (chars.drawings || []).filter((x) => !x.friend).length;
      const px = d.px.map((c) => (typeof c === 'string' && /^#[0-9a-f]{6}$/i.test(c) ? c.toLowerCase() : null));
      const art = { ...(old?.art || {}), base: Sprites.encodeArt(px) };
      const target = p.target;
      const typed = ui.name.trim();
      desk.invoke('drawing:save', { id: old ? d.id : undefined, name: typed || old?.name || L(`我畫的角色 ${mine + 1}`, `My drawing ${mine + 1}`), art })
        .then((r) => {
          d.saving = false;
          if (!r?.id) { d.note = says(r?.error || '這張圖是空的', L); return; }
          d.id = r.id;
          d.loadedFor = `${target}|draw:${r.id}`; // the one worn is this one: coming back doesn't start over
          d.note = L('存好了，穿上了', 'Saved and worn');
          ui.name = '';
          toolsKey = '';
          desk.invoke('equip', { target, skin: `draw:${r.id}` });
          const who = m.people.find((x) => x.target === target)?.name || '';
          celebrate({ id: `draw:${r.id}`, title: L('畫好了！', 'Drawn!'), sub: L(`${typed || old?.name || '新角色'}・穿在${who}身上`, `${typed || old?.name || 'New look'} · worn by ${who}`) });
        })
        .catch(() => { d.saving = false; });
    }
    // Opened for this person (in this outfit) the first time: a drawn look is carried on, else blank.
    function appearDraw(m) {
      const p = person(m);
      if (!p) return;
      const key = `${p.target}|${p.skin}`;
      if (d.loadedFor === key) return;
      d.loadedFor = key;
      d.clear();
      if (p.skin.startsWith('draw:')) {
        const t = d.ask();
        const a = artOf(p.skin, kit.settings());
        d.loadTicket(a.px, a.id, t, L);
      }
    }

    // ---- Recruit: buttons left; right, the pity bar, then how much is left at this level (or what came out) ----
    function gacha(m) {
      const big = (title, sub, act, cls = '', tip = '') => `<div class="mt-big${cls}" ${act}${tip ? ` title="${esc(tip)}"` : ''}><b>${esc(title)}</b><small>${esc(sub)}</small></div>`;
      const dup = L(`抽到重複的退 ${m.refund} 金幣`, `Duplicates give ${m.refund} coins back`);
      const gift = m.gifts.length ? m.route.find((st) => st.level === m.gifts[0]) : null;
      const more = m.gifts.length > 1 ? m.gifts.length : 0;
      const right = pity(m) + (ui.pulled.length ? pulledRow(m) : lineup(m));
      return `<div class="mt-gacha"><div class="mt-gl">`
        + (gift ? big(L('升級禮物', 'Level-up gift'), `${gift.name}${more ? ` ×${more}` : ''}`, 'data-gift="1"', ' gift', L('免費抽 1 次', 'One free pull')) : '')
        + big(L('招募 1 次', 'Recruit ×1'), L(`${m.pullCost} 金幣`, `${m.pullCost} coins`), 'data-pull="1"', '', dup)
        + big(L('招募 10 次', 'Recruit ×10'), L(`${m.pullCost * 10} 金幣`, `${m.pullCost * 10} coins`), 'data-pull="10"', '', `${L('至少一個稀有', 'At least one Rare')}・${dup}`)
        + '</div>'
        + `<div class="mt-gr">${right}</div>${ui.pulled.length ? '' : '<canvas class="mt-machine"></canvas>'}</div>`;
    }
    // The odds of each rarity at this level (every item weighs its rarity's weight), named in its colour.
    function rates(m) {
      const odds = Catalog.rarityOdds(m.pool, m.season);
      const parts = Object.entries(Catalog.RARITY).filter(([id, r]) => r.weight > 0 && m.pool.some((i) => i.rarity === id)).map(([id, r]) => {
        const p = (odds[id] || 0) * 100;
        return `<span style="color:${r.color}">${esc(L(r.name, english(r.name)))} ${p < 10 ? p.toFixed(1) : p.toFixed(0)}%</span>`;
      });
      return `<div class="mt-rates" title="${esc(L('機率', 'Odds'))}">${parts.join('')}</div>`;
    }
    // Duplicates in a row, a pip each; when they're all lit the next pull is something not owned yet.
    // In a word: the pips and how many; full, that the next is new. The why is in the tooltip.
    function pity(m) {
      const left = m.pool.filter((i) => !i.owned).length;
      const full = m.dupes >= m.dupePity;
      const tip = L(`連續抽到重複 ${m.dupePity} 次，下一抽一定是還沒有的`, `After ${m.dupePity} duplicates in a row, your next pull is something new`);
      const say = left === 0 ? L('都抽到了', 'All found') : full ? L('下一抽必出新的', 'Next pull: new') : `${m.dupes}/${m.dupePity}`;
      return `<div class="mt-pity" title="${esc(tip)}"><div><b>${esc(L('保底', 'Pity'))}</b><span class="mt-pips">${Array.from({ length: m.dupePity }, (_, i) => `<i${i < m.dupes ? ' class="on"' : ''}></i>`).join('')}</span>`
        + `<small${full && left ? ' class="hot"' : ''}>${esc(say)}</small></div></div>`;
    }
    // Before a pull, the machine's lineup (a capsule machine's card of all its prizes): everything this
    // level's machine holds, rarest first, what isn't found yet a silhouette, a dot in its rarity's colour
    // on the rarer ones; how many are found and the odds above it; under it, what the next stop adds.
    function lineup(m) {
      const weight = (i) => Catalog.RARITY[i.rarity]?.weight ?? 0;
      const pool = m.pool.map((i, n) => [i, n]).sort((a, b) => weight(a[0]) - weight(b[0]) || a[1] - b[1]).map(([i]) => i);
      const have = pool.filter((i) => i.owned).length;
      const next = m.route.find((st) => st.state === 'next');
      const tiles = pool.map((i) => {
        const r = i.rarity !== 'common' && Catalog.RARITY[i.rarity];
        return `<span class="mt-si${i.owned ? ' have' : ''}${m.season.has(i.id) ? ' fest' : ''}"${r ? ` style="--rc:${r.color}" data-r="1"` : ''}`
          + ` title="${esc(i.owned ? i.name : L(`${i.name}（還沒抽到）`, `${i.name} (not yet)`))}">${pic(i.id)}</span>`;
      }).join('');
      return `<div class="mt-lineup"><div class="mt-lh"><b title="${esc(L('這一台抽到了幾樣', 'Found in this machine'))}">${have} / ${pool.length}</b>`
        + m.events.map(festival).join('')
        + `<span class="mt-sp"></span>${rates(m)}</div>`
        + `<div class="mt-line">${tiles}</div>`
        + (next ? `<span class="mt-tease" data-lvgo="1" data-stop="${next.level}" title="${esc(L(`下一站「${next.name}」`, `Next stop: ${next.name}`))}">${esc(L(`Lv${next.level} 再加 ${next.items.length} 樣 ›`, `Lv${next.level}: ${next.items.length} more ›`))}</span>` : '')
        + '</div>';
    }
    // A festival on now, beside the count: its name and how much of its set is found; the dates and the
    // odds in the tooltip. Its pieces in the lineup are ringed.
    function festival(ev) {
      const have = ev.items.filter((i) => i.owned).length;
      const [mm, dd] = ev.to.split('-').map(Number);
      const pct = Math.round(ev.share * 100);
      const tip = have === ev.items.length
        ? L(`${ev.name}的東西都拿齊了，招募回到平常的機率`, `You have every ${ev.name} piece; pulls are back to the usual odds`)
        : L(`${ev.name}到 ${mm}/${dd}：每抽有 ${pct}% 機會出還沒有的${ev.name}物品，過了節也還抽得到`,
          `${ev.name} until ${mm}/${dd}: each pull has a ${pct}% chance of a ${ev.name} piece you don't have yet; they stay in the machine after it`);
      return `<span class="mt-ev${have === ev.items.length ? ' done' : ''}" title="${esc(tip)}">${esc(ev.name)} <b>${have}/${ev.items.length}</b></span>`;
    }
    // What came out of the machine, turning over.
    function pulledRow(m) {
      // Still turning over: the times are counted from the pull, so drawn again halfway it goes on
      // where it was.
      const age = Date.now() - ui.revealAt;
      const plan = ui.plan && age < ui.plan.total + 400 ? ui.plan : null;
      return `<div class="mt-res${plan ? ' flip' : ''}" style="--a:${-age}ms">${ui.pulled.map((r, i) => {
        const item = m.item(r.id);
        const color = r.duplicate ? 'rgba(255,255,255,0.45)' : Catalog.RARITY[item?.rarity]?.color || '#ffffff';
        const rank = r.duplicate ? 'dup' : item?.rarity || 'common';
        const c = plan?.cards[i];
        const cell = `--col:${i % 5};--row:${Math.floor(i / 5)}`;
        return `<div class="r-${rank}" style="--d:${(c ? c.at : 0) - age}ms;--i:${i};--rc:${color};${cell}">`
          + (c ? `<i class="mt-back${c.tease ? ' tease' : ''}"></i>` : '')
          + `<span class="mt-face">${pic(r.id)}<b style="color:${color}">${esc(r.duplicate ? L(`重複 +${m.refund}`, `Duplicate +${m.refund}`) : item?.name || r.id)}</b></span></div>`;
      }).join('')}</div>`;
    }
    function pull(n) { recruit(desk.invoke('gacha:pull', n), n); }
    // A level-up's free pull: one, from what that level opened.
    function gift() { recruit(desk.invoke('gacha:gift'), 1); }
    function recruit(asked, n) {
      ui.note = null;
      asked.then((r) => {
        if (r?.error) ui.note = says(r.error, L);
        else {
          ui.pulled = r?.results || [];
          ui.stage = null;
          ui.revealAt = Date.now();
          const m = collection(kit);
          ui.plan = m && ui.pulled.length ? turnOver(m, ui.pulled) : null;
          if (ui.page === 'gacha' && ui.plan && n === 10) {
            const button = el.querySelector('[data-pull="10"]');
            if (button) {
              const r = button.getBoundingClientRect();
              Burst.at(r.right - 24, r.top + r.height / 2, '#ffdb84', 2);
            }
          }
          if (m && ui.pulled.length) showPull(m, ui.pulled);
        }
      });
    }

    // ---- The row turning over ----
    // Face down first, gathering (a shake, a glow rising); then one card after another flips with a burst
    // in its rarity's colour. An Epic or better waits a moment first, its back glowing its colour
    // (gold for a Legend), shakes, and goes over with a bigger burst and a jolt of the whole card.
    const CHARGE = 720; // wait until all ten cards have landed
    const STEP = 115; // between two cards
    const TEASE = 460; // the wait before a good one
    function turnOver(m, results) {
      let t = results.length > 1 ? CHARGE : 260;
      const cards = results.map((r) => {
        const rank = r.duplicate ? 0 : RANK[rarityOf(m, r)] || 0;
        const tease = rank >= 3;
        if (tease) t += TEASE + (rank >= 4 ? 180 : 0);
        const card = { at: t, rank, tease, color: r.duplicate ? '#ffffff' : Catalog.RARITY[rarityOf(m, r)]?.color || '#ffffff' };
        t += tease ? STEP + 120 : STEP;
        return card;
      });
      const plan = { cards, total: t + 260 };
      const start = ui.revealAt;
      cards.forEach((c, i) => setTimeout(() => {
        if (ui.revealAt !== start || ui.page !== 'gacha') return;
        const cell = el.querySelector('.mt-res')?.children[i];
        if (!cell) return;
        const r = cell.getBoundingClientRect();
        Burst.at(r.left + r.width / 2, r.top + 28, c.color, c.rank);
        if (c.rank >= 3) {
          const b = el.querySelector('.mt-body');
          b?.classList.remove('mt-jolt');
          void b?.offsetWidth;
          b?.classList.add('mt-jolt');
        }
      }, c.at + 100));
      return plan;
    }

    // ---- Celebrations: a character made, a secret name, something good recruited ----
    // Over the whole plate: a glow in the colour, turning rays when it's big, the character popping
    // up at twice the size, pixel confetti, and two lines. A click (or 2.4 s) puts it away.
    function celebrate({ id, title, sub = '', color = 'var(--accent)', big = false }) {
      el.querySelector('.mt-fx')?.remove();
      const fx = document.createElement('div');
      fx.className = `mt-fx${big ? ' big' : ''}`;
      fx.style.setProperty('--fx', color);
      fx.innerHTML = `<canvas></canvas>${big ? '<div class="mt-rays"></div>' : ''}<div class="mt-glow"></div>`
        + `<div class="mt-hero">${id ? pic(id, 2) : ''}</div><b>${esc(title)}</b>${sub ? `<small>${esc(sub)}</small>` : ''}`;
      el.append(fx);
      fillIcons(fx);
      confetti(fx.querySelector('canvas'), color, big ? 90 : 46);
      const bye = () => { fx.classList.add('out'); setTimeout(() => fx.remove(), 320); };
      fx.addEventListener('click', bye);
      setTimeout(bye, big ? 2800 : 2000);
    }
    // Square bits flung up from the middle, falling back with a little spin of colour.
    function confetti(cv, color, n) {
      const dpr = window.devicePixelRatio || 1;
      const r = cv.getBoundingClientRect();
      cv.width = Math.round(r.width * dpr);
      cv.height = Math.round(r.height * dpr);
      const g = cv.getContext('2d');
      const tone = getComputedStyle(cv).getPropertyValue('--fx').trim() || color;
      const cols = [tone, tone, '#ffffff', '#ffe066', 'var(--accent)'].map((c) => (c.startsWith('var(') ? getComputedStyle(document.documentElement).getPropertyValue(c.slice(4, -1)).trim() || '#fbb954' : c));
      const cx = r.width / 2;
      const cy = r.height * 0.42;
      const bits = Array.from({ length: n }, () => {
        const a = -Math.PI / 2 + (Math.random() - 0.5) * Math.PI * 1.5;
        const v = 180 + Math.random() * 320;
        return { x: cx, y: cy, vx: Math.cos(a) * v, vy: Math.sin(a) * v, s: 2 + Math.floor(Math.random() * 3), c: cols[Math.floor(Math.random() * cols.length)], t: Math.random() * 6 };
      });
      let last = performance.now();
      const start = last;
      const step = (now) => {
        if (!cv.isConnected) return;
        const dt = Math.min(0.05, (now - last) / 1000);
        last = now;
        const age = (now - start) / 1000;
        g.clearRect(0, 0, cv.width, cv.height);
        g.globalAlpha = Math.max(0, 1 - Math.max(0, age - 1.1) / 0.7);
        for (const b of bits) {
          b.vy += 620 * dt;
          b.vx *= 0.985;
          b.x += b.vx * dt;
          b.y += b.vy * dt;
          b.t += dt * 10;
          // Pixel art: whole pixels, and a flicker as it "turns".
          const w = Math.max(1, Math.round(b.s * Math.abs(Math.cos(b.t)))) * 2;
          g.fillStyle = b.c;
          g.fillRect(Math.round(b.x * dpr), Math.round(b.y * dpr), w * dpr / 2 + dpr, b.s * dpr * 2);
        }
        if (age < 1.8) requestAnimationFrame(step);
      };
      requestAnimationFrame(step);
    }
    const rarityOf = (m, r) => m.item(r.id)?.rarity || 'common';
    const RANK = { starter: 0, common: 1, rare: 2, epic: 3, legend: 4, secret: 5 };
    // What came out of the machine: one pull shows itself big; out of ten, the best new one does once
    // the row has flipped over.
    function showPull(m, results) {
      const fresh = results.filter((r) => !r.duplicate);
      const best = fresh.sort((a, b) => RANK[rarityOf(m, b)] - RANK[rarityOf(m, a)])[0];
      const wait = (ui.plan?.total || 400) + (results.length > 1 ? 250 : 0);
      if (results.length > 1 && (!best || RANK[rarityOf(m, best)] < 3)) return;
      const r = best || results[0];
      const item = m.item(r.id);
      const rar = Catalog.RARITY[item?.rarity] || {};
      const plan = ui.plan;
      setTimeout(() => {
        if (ui.plan !== plan || ui.page !== 'gacha' || !el.isConnected) return;
        celebrate(r.duplicate
          ? { id: r.id, title: L(`重複了，退 ${m.refund} 金幣`, `Duplicate, ${m.refund} coins back`), sub: item?.name || '', color: 'rgba(255,255,255,0.6)' }
          : { id: r.id, title: item?.name || r.id, sub: item?.type === 'sky' ? L(`${rar.name || ''}・到房子的天氣換上`, `${rar.name ? english(rar.name) : ''} · pick it in the room's weather`) : L(`${rar.name || ''}・新夥伴！`, `${rar.name ? english(rar.name) : ''} · new!`), color: rar.color || '#ffffff', big: RANK[item?.rarity] >= 3 });
      }, wait);
    }
    // 完成 in the studio. A secret name first: it brings its character instead of making one.
    async function trySecret(m, target) {
      const name = ui.name.trim();
      if (!name) return false;
      const r = await desk.invoke('secret:try', { name, target }).catch(() => null);
      if (!r?.skin) return false;
      ui.name = '';
      const who = m.people.find((p) => p.target === target)?.name || '';
      celebrate({ id: `skin:${r.skin}`, title: L('密技成功！', 'Secret found!'), sub: L(`${r.name}來了，穿在${who}身上`, `${english(r.name)} is here, worn by ${who}`), color: '#ffc83d', big: true });
      return true;
    }

    // ---- Trophies: four columns, done ones ticked, the rest with how far along ----
    function trophies(m) {
      return `<div class="mt-ach">${m.achievements.map((a) => `<div class="mt-a${a.done ? ' done' : ''}">${ic(a.done ? 'checkFill' : 'mt-dashc')}<div><b>${esc(a.name)}</b>`
        + (!a.done && a.goal > 0
          ? `<span class="mt-bar"><i style="width:${(Math.min(1, a.count / a.goal) * 100).toFixed(2)}%"></i></span>`
          : `<small>${esc(a.desc)}</small>`)
        + '</div></div>').join('')}</div>`;
    }

    function drawBody(m) {
      board = null;
      tools = null;
      prev = null;
      if (!m) {
        body.innerHTML = `<div class="mt-loading">${esc(L('讀取中…', 'Loading…'))}</div>`;
        return;
      }
      const page = ui.page;
      // The drawing board hangs 4 px past the bottom, as on the Mac: only the other pages scroll.
      body.classList.toggle('scroll', page !== 'studio');
      body.innerHTML = page === 'wardrobe' ? wardrobe(m)
        : page === 'studio' ? (ui.drawMode ? draw(m) : parts(m))
          : page === 'gacha' ? gacha(m) : trophies(m);
      fillIcons(body);
      const machine = body.querySelector('.mt-machine');
      if (machine) drawMachine(machine);
      prev = body.querySelector('.mt-studio .mt-prev');
      if (prev) drawPreview();
      board = body.querySelector('.mt-board');
      tools = body.querySelector('.mt-tools');
      if (board) { boardKey = ''; toolsKey = ''; }
    }

    // Single-frame shortcut for the small drawing board. Keep the full-colour editor separate.
    async function importPng(files) {
      const ticket = d.ask();
      try {
        if (files.length !== 1 || !/\.png$/i.test(files[0].name) && files[0].type !== 'image/png') throw Error('png');
        const data = await CreatorModel.read(files, 'rest');
        const frame = data.motion.rest.frames[0];
        if (frame.pal.length > 52 || frame.pal.some(c => c.length > 7)) throw Error('colour');
        d.loadTicket(Sprites.unpackFrame(frame), null, ticket, L);
      } catch {
        if (ticket === d.ticket) d.note = L('限單張 PNG，半透明或超過 52 色請用「匯入角色」', 'For partial alpha or >52 colours use Import');
      }
    }
    el.addEventListener('dragover', e => { if (board) e.preventDefault(); });
    el.addEventListener('drop', e => {
      if (!board) return;
      e.preventDefault();
      importPng(e.dataTransfer.files);
    });
    const pastePng = e => {
      if (!board?.getClientRects().length || !e.clipboardData.files.length) return;
      e.preventDefault();
      importPng(e.clipboardData.files);
    };
    document.addEventListener('paste', pastePng);
    function exportPng() {
      const c = document.createElement('canvas');
      c.width = DW; c.height = DH;
      const ctx = c.getContext('2d');
      d.px.forEach((color, i) => {
        if (color) { ctx.fillStyle = color; ctx.fillRect(i % DW, Math.floor(i / DW), 1, 1); }
      });
      const link = document.createElement('a');
      link.href = c.toDataURL('image/png');
      link.download = 'Deskmate.png';
      link.click();
    }

    // A mouse wheel scrolls the row of people sideways.
    el.addEventListener('wheel', (e) => {
      const row = e.target.closest('.mt-people');
      if (!row || row.scrollWidth <= row.clientWidth || Math.abs(e.deltaX) > Math.abs(e.deltaY)) return;
      row.scrollLeft += e.deltaY;
      e.preventDefault();
    }, { passive: false });

    // Right-click a project's AI mates: back to wearing what AI Mate wears.
    el.addEventListener('contextmenu', (e) => {
      const t = e.target.closest('[data-who^="project:"]');
      if (!t) return;
      e.preventDefault();
      const m = collection(kit);
      const x = m?.people.find((q) => q.target === t.dataset.who);
      if (x?.own) desk.invoke('project:forget', x.target.slice(8));
    });

    // ---- Clicks ----
    el.addEventListener('click', (e) => kit.live(() => {
      const m = collection(kit);
      const t = e.target.closest('[data-ask],[data-del],[data-page],[data-who],[data-skin],[data-acc],[data-nudge],[data-fitslot],[data-mode],[data-random],[data-done],[data-part],[data-colour],[data-pull],[data-tool],[data-mirror],[data-perfect],[data-pen],[data-undo],[data-clear],[data-look],[data-png],[data-save],[data-gift],[data-lvgo]');
      if (!t || !m) return;
      const q = t.dataset;
      const p = person(m);
      if (q.ask) { askDelete(q.ask); return; }
      if (q.del) {
        // Deleted: whoever wore it goes back to 上班族; the drawing being changed is saved as a new one.
        askDelete(null);
        if (d.id && `draw:${d.id}` === q.del) { d.id = null; d.loadedFor = null; }
        if (ui.lastMade && `mix:${ui.lastMade.id}` === q.del) ui.lastMade = null;
        desk.invoke('homemade:remove', q.del);
        return;
      }
      if (q.skin !== undefined) askDelete(null);
      if (q.page) { ui.page = q.page; ui.note = null; } else if (q.who) ui.target = q.who;
      else if (q.skin !== undefined) desk.invoke('equip', { target: p.target, skin: q.skin });
      else if (q.acc !== undefined) {
        const next = q.acc ? Sprites.wearToggle(p.accessory, q.acc) : '';
        if (q.acc && Sprites.wornList(next).includes(q.acc)) ui.fitSlot = Sprites.extraSlot(q.acc);
        desk.invoke('equip', { target: p.target, accessory: next || null });
      }
      else if (q.fitslot) ui.fitSlot = q.fitslot;
      else if (q.nudge && p.accessory) {
        const slot = fitSlotOf(p);
        const [dx, dy] = q.nudge === 'reset' ? [0, 0] : q.nudge.split(',').map(Number);
        if (slot) desk.invoke('fit', { skin: p.skin || 'office', slot, dx, dy, reset: q.nudge === 'reset' });
      }
      else if (q.mode === 'import') desk.invoke('creator:open', { target: p.target, who: p.name, zh: L('中','en') === '中', skin: p.skin });
      else if (q.mode) ui.drawMode = q.mode === 'draw';
      else if (q.random) randomize(m);
      else if (q.done) finish(p.target);
      else if (q.part) ui.recipe[q.part] = q.key;
      else if (q.colour) ui.colors[q.colour] = q.hex;
      else if (q.pull) pull(Number(q.pull));
      else if (q.gift) gift();
      else if (q.lvgo) { ui.stage = q.stop ? Number(q.stop) : null; kit.go('route'); } // the next stop's teaser: that stop
      else if (q.tool) d.tool = q.tool;
      else if (q.mirror) d.mirror = !d.mirror;
      else if (q.perfect) d.pixelPerfect = !d.pixelPerfect;
      else if (q.pen) { d.color = q.pen; if (d.tool === 'erase') d.tool = 'pen'; } else if (q.undo) d.back();
      else if (q.clear) d.clear();
      else if (q.png) exportPng();
      else if (q.look) {
        if (!p) return;
        const t2 = d.ask();
        const a = artOf(p.skin || 'office', kit.settings());
        d.loadTicket(a.px, a.id, t2, L);
      } else if (q.save) saveDrawing(m);
    }));

    el.addEventListener('input', (e) => { if (e.target.classList.contains('mt-name')) ui.name = e.target.value; });
    el.addEventListener('keydown', (e) => {
      if (!e.target.classList.contains('mt-name') || e.key !== 'Enter') return;
      e.preventDefault();
      e.target.blur();
      el.querySelector('[data-done],[data-save]')?.click();
    });
    // Drawing on the board: press, drag (joined up), release.
    const cell = (e) => {
      const r = board.getBoundingClientRect();
      return [Math.floor((e.clientX - r.left) / 6), Math.floor((e.clientY - r.top) / 6)];
    };
    el.addEventListener('pointerdown', (e) => {
      if (!e.target.classList.contains('mt-board') || e.button !== 0) return;
      kit.live(() => {
        try { e.target.setPointerCapture(e.pointerId); } catch { /* the drag still draws while over the board */ }
        d.press(...cell(e));
      });
    });
    el.addEventListener('pointermove', (e) => { if (d.down && e.target === board) d.press(...cell(e)); });
    const up = () => d.end();
    el.addEventListener('pointerup', up);
    el.addEventListener('pointercancel', up);
    el.addEventListener('lostpointercapture', up);

    return {
      el,
      update(now) {
        const m = collection(kit);
        const lang = L('zh', 'en');
        const dpr = window.devicePixelRatio || 1;
        // Shown again after being away (card closed, another page): the draw studio's onAppear runs again.
        if (now - shownAt > 250) { appeared = null; d.end(); }
        shownAt = now;
        const hk = [ui.page, ui.note, m?.coins, m?.bonus, m?.level, m?.gifts.length, lang].join('|');
        if (hk !== headKey) { headKey = hk; drawHead(m); }
        const drawing = m && ui.page === 'studio' && ui.drawMode;
        const who = drawing ? person(m)?.target : null;
        if (who !== appeared) { appeared = who; if (who) appearDraw(m); }
        const bk = m ? [ui.page, ui.drawMode, m.keys[ui.page], ui.target, ui.deleting, ui.page === 'gacha' ? [ui.revealAt, ui.stage, ui.pulled.length].join(',') : '',
          ui.page === 'studio' ? JSON.stringify([ui.recipe, ui.colors]) : '', lang, dpr, looksRev].join('|') : `none|${lang}`;
        const typing = document.activeElement?.classList?.contains('mt-name') && el.contains(document.activeElement);
        if (bk !== bodyKey && !typing) { bodyKey = bk; drawBody(m); }
        fillXP(m);
        if (board) {
          const ok = [d.rev, d.mirror, dpr].join('|');
          if (ok !== boardKey) { boardKey = ok; drawBoard(); }
          const tk = [d.tool, d.color, d.mirror, d.pixelPerfect, d.note, d.saving, lang].join('|');
          if (tk !== toolsKey && !typing) { toolsKey = tk; drawTools(); }
        }
      },
      resize(n) { el.classList.toggle('narrow', n < 1000); return true; },
      destroy() { document.removeEventListener('paste', pastePng); d.end(); },
    };
  }

  // "換角色…" and other menus ask for a tab by the old names ('equip:user', 'equip:resident:x',
  // 'gacha', ...): the page and person it means. A project has no slot here, so it dresses the AI mate.
  function open(tab) {
    const t = String(tab || '');
    if (t === 'equip' || t.startsWith('equip:')) {
      ui.page = 'wardrobe';
      const who = t.slice(6);
      if (who) ui.target = who === 'user' || who.startsWith('resident:') ? who : 'ai';
    } else if (t === 'studio' || t === 'friends') ui.page = 'studio';
    else if (t === 'gacha' || t === 'book') ui.page = 'gacha';
    else if (t === 'achievements' || t === 'stats') ui.page = 'trophies';
    else return;
    ui.note = null;
  }

  // Bursts over everything (the row is drawn again now and then; this stays): pixel bits flung out of a
  // point, a ring opening, and for the good ones a flash. One canvas over the window, there only while
  // something flies.
  const Burst = (() => {
    let cv = null;
    let g = null;
    const bits = [];
    const rings = [];
    let last = 0;
    const tick = (now) => {
      const dt = Math.min(0.05, (now - last) / 1000);
      last = now;
      const dpr = window.devicePixelRatio || 1;
      if (cv.width !== Math.round(window.innerWidth * dpr)) { cv.width = Math.round(window.innerWidth * dpr); cv.height = Math.round(window.innerHeight * dpr); }
      g.setTransform(dpr, 0, 0, dpr, 0, 0);
      g.clearRect(0, 0, window.innerWidth, window.innerHeight);
      for (let i = rings.length - 1; i >= 0; i--) {
        const r = rings[i];
        const k = (now - r.t0) / r.life;
        if (k >= 1) { rings.splice(i, 1); continue; }
        if (k < 0) continue;
        const e = 1 - (1 - k) ** 3;
        g.globalAlpha = (1 - k) * r.a;
        if (r.flash) {
          const grd = g.createRadialGradient(r.x, r.y, 0, r.x, r.y, r.size * (0.5 + e));
          grd.addColorStop(0, r.c);
          grd.addColorStop(1, 'rgba(0,0,0,0)');
          g.fillStyle = grd;
          g.fillRect(r.x - r.size * 2, r.y - r.size * 2, r.size * 4, r.size * 4);
        } else {
          g.strokeStyle = r.c;
          g.lineWidth = 3 * (1 - k) + 1;
          g.beginPath();
          g.arc(r.x, r.y, 8 + r.size * e, 0, Math.PI * 2);
          g.stroke();
        }
      }
      for (let i = bits.length - 1; i >= 0; i--) {
        const b = bits[i];
        const k = (now - b.t0) / b.life;
        if (k >= 1) { bits.splice(i, 1); continue; }
        b.vy += 520 * dt;
        b.vx *= 0.97;
        b.x += b.vx * dt;
        b.y += b.vy * dt;
        b.spin += dt * 12;
        g.globalAlpha = Math.min(1, (1 - k) * 1.6);
        g.fillStyle = b.c;
        const w = Math.max(1, Math.round(b.s * Math.abs(Math.cos(b.spin))));
        if (b.star) {
          g.fillRect(Math.round(b.x - b.s), Math.round(b.y), b.s * 2 + 1, 1.5);
          g.fillRect(Math.round(b.x), Math.round(b.y - b.s), 1.5, b.s * 2 + 1);
        } else g.fillRect(Math.round(b.x), Math.round(b.y), w, b.s);
      }
      g.globalAlpha = 1;
      if (bits.length || rings.length) requestAnimationFrame(tick);
      else { cv.remove(); cv = null; }
    };
    // rank: 0 a duplicate, 1 common, 2 rare, 3 epic, 4 legend, 5 secret.
    function at(x, y, color, rank) {
      if (!cv) {
        cv = document.createElement('canvas');
        cv.className = 'mt-burst';
        document.body.append(cv);
        g = cv.getContext('2d');
        last = performance.now();
        requestAnimationFrame(tick);
      }
      const now = performance.now();
      const n = [5, 7, 14, 24, 40, 40][rank] || 7;
      const fast = [140, 160, 230, 300, 380, 380][rank] || 160;
      const cols = rank <= 1 ? ['#ffffff', 'rgba(255,255,255,0.7)'] : [color, color, '#ffffff', rank >= 4 ? '#fff2a8' : color];
      for (let i = 0; i < n; i++) {
        const a = -Math.PI / 2 + (Math.random() - 0.5) * Math.PI * 1.9;
        const v = fast * (0.45 + Math.random() * 0.7);
        bits.push({ x, y, vx: Math.cos(a) * v, vy: Math.sin(a) * v - 60, t0: now, life: 520 + Math.random() * 420, c: cols[i % cols.length],
          s: rank >= 3 && Math.random() < 0.4 ? 4 : 2 + Math.floor(Math.random() * 2), spin: Math.random() * 6, star: rank >= 2 && Math.random() < 0.3 });
      }
      if (rank >= 2) rings.push({ x, y, c: color, t0: now, life: rank >= 3 ? 520 : 400, size: rank >= 4 ? 90 : rank >= 3 ? 64 : 42, a: 0.9 });
      if (rank >= 3) rings.push({ x, y, c: color, t0: now, life: 360, size: rank >= 4 ? 110 : 70, a: 0.85, flash: true });
      if (rank >= 4) rings.push({ x, y, c: '#ffffff', t0: now + 90, life: 600, size: 140, a: 0.6 });
    }
    return { at };
  })();


  // ---- The unlock route: a card page of its own, opened from the level under the clock (no tab) ----
  // The Mac's RouteView (mac/Sources/Deskmates/Mates/Route.swift). Ten stops in two rows: reached ones lit
  // with how much of them is collected, the next one glowing, the rest a silhouette and the level that
  // opens them. A stop clicked shows what it holds.
  // { narrow }: in the room's window, the bar that comes down from the top (RoomStage routeBar), as the
  // build bar is: one line over one row that scrolls sideways. The level and its bar are in the room's
  // corner already, so not over the route.
  function makeRoute(w, kit, { narrow = false } = {}) {
    const { L, esc, ic } = kit;
    if (!added) { kit.addIcons(ICONS); added = true; }
    const pic = (id, s = 1) => picTag(esc, id, s);
    const el = kit.plate(`mates route${narrow ? ' thin' : ''}`, w);
    el.innerHTML = '<div class="mt"><div class="mt-body"></div></div>';
    const body = el.querySelector('.mt-body');
    // A mouse wheel scrolls the road, and the row of what a stop holds, sideways.
    el.addEventListener('wheel', (e) => {
      const row = e.target.closest('.mt-road, .mt-sgrid');
      if (!row || row.scrollWidth <= row.clientWidth || Math.abs(e.deltaY) <= Math.abs(e.deltaX)) return;
      row.scrollLeft += e.deltaY;
      e.preventDefault();
    }, { passive: false });
    el.addEventListener('scroll', (e) => { if (e.target.classList?.contains('mt-road')) ui.road = e.target.scrollLeft; }, true);
    let key = '';
    let xpKey = '';
    let placed = false; // the road drawn last is scrolled to where it should be
    // The whole road is wider than the card: drawn again it would start over at Lv1, so it goes back to where
    // it was; just opened, the last stop reached is in the middle (the next one beside it).
    function placeRoad() {
      const road = body.querySelector('.mt-road');
      if (!road?.clientWidth) return false; // a stop open instead of it, or not laid out yet
      if (ui.road === null) {
        const at = [...road.querySelectorAll('.mt-st.done')].at(-1);
        ui.road = at ? Math.max(0, at.offsetLeft + at.offsetWidth / 2 - road.clientWidth / 2) : 0;
      }
      road.scrollLeft = ui.road;
      return true;
    }
    // Over the route: the level and how far to the next stop; a stop open, the way back to the route
    // (narrow: the stop's name and how much of it is found, in the line).
    function routeHead(m) {
      const next = m.route.find((st) => st.state === 'next');
      const have = m.items.filter((i) => i.owned).length;
      const st = narrow && ui.stage ? m.route.find((x) => x.level === ui.stage) : null;
      const back = st ? `<span class="mt-view" data-back="1">${esc(L('‹ 路線', '‹ Route'))}</span>` : '';
      let mid;
      if (st && narrow) mid = `<b>${esc(st.name)}</b><span class="mt-rt">${esc(stopSub(st))}</span>`;
      else {
        mid = (narrow ? (st ? '' : `<b>${esc(L('解鎖路線', 'Unlock route'))}</b>`) : `<b>Lv ${m.level}</b><i class="mt-xp wide"><b data-xp></b></i>`)
          + `<span class="mt-rt">${next
            ? L(`還差 <span data-xp-left></span> 經驗・下一站「${esc(next.name)}」`, `<span data-xp-left></span> XP to the next stop: ${esc(next.name)}`)
            : esc(L('路線走完了，什麼都抽得到', 'Route complete: everything is in the machine'))}</span>`;
      }
      return `<div class="mt-rh">${back}${mid}<span class="mt-sp"></span>`
        + (m.gifts.length ? `<span class="mt-rgift" data-gift="1" title="${esc(L('到招募免費抽一次', 'A free pull at Recruit'))}">${ic('gift')}${esc(L('升級禮物', 'Level-up gift'))}</span>` : '')
        + `<span class="mt-rbook">${esc(L(`圖鑑 ${have} / ${m.items.length}`, `Collection ${have} / ${m.items.length}`))}</span></div>`;
    }
    const stopSub = (st) => {
      const sub = [`${st.have}/${st.items.length}`];
      if (st.land) sub.push(L(`${st.land}×${st.land} 的地`, `${st.land}×${st.land} plot`));
      if (st.state === 'next') sub.push(L(`Lv${st.level} 解鎖`, `Opens at Lv${st.level}`));
      return sub.join('・');
    };
    // The route: ten stops in a row on a road. Over the road each stop's picture as big as its box
    // holds; on it a dot for each stop, the road lit as far as you've come (into the next stop by the
    // XP to the next level) with your character standing at the end of it; under it, how much of a
    // stop reached is collected, or the level that opens it. Reached ones lit, the next one glowing.
    // (How far that is, 0 to 1: update() moves it on with the XP.)
    function roadAt(m) {
      const n = m.route.length;
      const last = m.route.reduce((k, st, i) => (st.state === 'done' ? i : k), 0);
      const span = m.levelCeil - m.levelFloor;
      const p = last >= n - 1 ? 0 : span > 0 ? Math.max(0, Math.min(1, (m.xp - m.levelFloor) / span)) : 0;
      return n > 1 ? (last + p) / (n - 1) : 1;
    }
    const meOf = (m) => m.people.find((x) => x.target === 'user');
    function route(m) {
      const n = m.route.length;
      const at = roadAt(m);
      const me = meOf(m);
      const sel = selected(m);
      const fit = (id) => `<i class="mt-ic" data-ic="${esc(id)}" data-fit="1"></i>`;
      return `<div class="mt-road" style="--n:${n};--at:${at.toFixed(4)}"><i class="mt-track"><b></b></i>`
        + (me ? `<i class="mt-me" title="${esc(L('你在這裡', 'You are here'))}">${fit(`look:${me.skin || 'office'}|${me.accessory || ''}`)}</i>` : '')
        + m.route.map((st) => {
          const full = st.state === 'done' && st.items.length > 0 && st.have === st.items.length;
          const land = st.land ? L(`、${st.land}×${st.land} 的地`, `, a ${st.land}×${st.land} plot`) : '';
          const help = st.state === 'later' ? L(`Lv${st.level} 解鎖`, `Opens at Lv${st.level}`)
            : st.state === 'next' ? L(`Lv${st.level} 解鎖「${st.name}」${land}`, `Lv${st.level} opens ${st.name}${land}`)
              : L(`${st.name}：收集了 ${st.have}/${st.items.length}`, `${st.name}: ${st.have}/${st.items.length} collected`);
          const under = st.state === 'done' ? `<small>${full ? '✓ ' : ''}${st.have}/${st.items.length}</small>` : `<small>Lv${st.level}</small>`;
          return `<div class="mt-st ${st.state}${full ? ' full' : ''}${!narrow && st.level === sel ? ' sel' : ''}"${st.state === 'later' ? '' : ` data-stage="${st.level}"`} title="${esc(help)}">`
            + `<span class="mt-sti">${fit(st.icon)}</span><b>${esc(st.state === 'later' ? '？？？' : st.name)}</b><i class="mt-dot"></i>${under}</div>`;
        }).join('') + '</div>';
    }
    // The card shows a stop under the road: the one clicked, else the next one, else the last.
    const selected = (m) => ui.stage || m.route.find((st) => st.state === 'next')?.level || m.route.at(-1)?.level;
    // One stop opened: everything it holds, what isn't collected yet as a silhouette.
    function stopItems(m, level = ui.stage) {
      const st = m.route.find((x) => x.level === level);
      if (!st) return '';
      const grid = `<div class="mt-sgrid">${st.items.map((i) => `<span class="mt-si${i.owned ? ' have' : ''}" title="${esc(i.owned ? i.name : L(`${i.name}（還沒抽到）`, `${i.name} (not yet)`))}">${pic(i.id)}</span>`).join('')}</div>`;
      if (narrow) return grid; // (its name is in the line above)
      return `<div class="mt-stop"><div class="mt-sth"><b>${esc(st.name)}</b><small>${esc(stopSub(st))}</small></div>${grid}</div>`;
    }
    el.addEventListener('click', (e) => kit.live(() => {
      const t = e.target.closest('[data-stage],[data-back],[data-gift]');
      if (!t) return;
      if (t.dataset.stage) ui.stage = Number(t.dataset.stage);
      else if (t.dataset.back) ui.stage = null;
      else kit.go('mates', 'gacha');
      api.update(); // at once (the room window draws it only when something changes, not every frame)
    }));
    const api = {
      el,
      // Opened again: the whole route, not the stop that was open last time.
      reset() { ui.stage = null; ui.road = null; },
      update() {
        const m = collection(kit);
        const me = m && meOf(m);
        const k = m ? [m.keys.route, ui.stage, me?.skin, me?.accessory, L('zh', 'en'), window.devicePixelRatio, looksRev].join('|') : `none|${L('zh', 'en')}`;
        if (k !== key) {
          key = k;
          xpKey = '';
          placed = false;
          body.innerHTML = !m ? `<div class="mt-loading">${esc(L('讀取中…', 'Loading…'))}</div>`
            : routeHead(m) + (narrow ? (ui.stage ? stopItems(m) : route(m)) : route(m) + stopItems(m, selected(m)));
          fillIcons(body);
        }
        if (!placed || ui.road === null) placed = placeRoad();
        // The bar, "還差 N" and how far along the road you are follow the XP without drawing the page again.
        const xk = m ? [m.xp, m.level, key].join('|') : '';
        if (!m || xk === xpKey) return;
        xpKey = xk;
        const span = m.levelCeil - m.levelFloor;
        const got = m.xp - m.levelFloor;
        const bar = body.querySelector('[data-xp]');
        if (bar) bar.style.width = `${(span > 0 ? Math.max(0, Math.min(100, (got / span) * 100)) : 100).toFixed(1)}%`;
        const left = body.querySelector('[data-xp-left]');
        if (left) left.textContent = String(Math.max(0, Math.ceil(span - got)));
        body.querySelector('.mt-road')?.style.setProperty('--at', roadAt(m).toFixed(4));
      },
    };
    return api;
  }
  // The name of the stop a level opens, in the language shown (the clock's level line).
  const stopName = (level, L) => {
    const st = Catalog.stageAt(level);
    return st ? L(st.name, english(st.name)) : '';
  };

  (window.IsleElements ||= {}).mates = { make, open };
  window.IsleElements.route = { make: makeRoute, stopName };
})();
