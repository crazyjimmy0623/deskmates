// The app icon, the same as the macOS one (mac/tools/icon/make-icon.swift): a little person with bean
// eyes peeking over a laptop, hands on the keys. Pixel art: a 32x32 drawing, plus a 16x16 one for
// the smallest size. The white tile in the drawings (a b c r) is left out: just the person, on
// nothing. Every size shows the person scaled by the biggest whole number that fits, centred, so
// nothing is ever blurred.
// build/icon.ico and build/icon.png come from here via scripts/make-icon.js (npm run icon, which
// npm run dist runs first). Keep the drawings in step with make-icon.swift.
const zlib = require('zlib');

const ART32 = [
  '................................',
  '................................',
  '......rrrrrrrrrrrrrrrrrrrr......',
  '....rraaaaaaaaaaaaaaaaaaaarr....',
  '...raaaaaaaaaaaaaaaaaaaaaaaar...',
  '...rbbbbbbbbbbbbbbbbbbbbbbbbr...',
  '..rbbbbbbbbbbbbbbbbbbbbbbbbbbr..',
  '..rbbbbbbbbbbbbbbbbbbbbbbbbbbr..',
  '..rbbbbbbbXXXXXXXXXXXXbbbbbbbr..',
  '..rbbbbbbXHHHHHHHHHHHHXbbbbbbr..',
  '..rbbbbbXHHhhHHHHHHHHHHXbbbbbr..',
  '..rbbbbXHHhHHHHHHHHHHHHHXbbbbr..',
  '..rbbbbXHHHHHHHSSSSHHHHHXbbbbr..',
  '..rbbbbXHHSSSSSSSSSSSSHHXbbbbr..',
  '..rbbbbXHSSSSSSSSSSSSSSHXbbbbr..',
  '..rbbbbYSSSSSSSSSSSSSSSSYbbbbr..',
  '..rbbbbYSSESSSSSSSSSSESSYbbbbr..',
  '..rbbbbYSBBSSSSSSSSSSBBSYbbbbr..',
  '..rbbbbbYSSSSSSSSSSSSSSYbbbbbr..',
  '..rbbbbbbYZZZZZZZZZZZZYbbbbbbr..',
  '..rbbbbbbbZGGGGGGGGGGZbbbbbbbr..',
  '..rbbbbbbbZGGGGggGGGGZbbbbbbbr..',
  '..rbbbbbYYZGGGGggGGGGZYYbbbbbr..',
  '..rbbbbYSSZGGGGGGGGGGZSSYbbbbr..',
  '..rbbbVYSSZGGGGGGGGGGZSSYVbbbr..',
  '..rbbVKKKKKKKKKKKKKKKKKKKKVbbr..',
  '...rccVVVVVVVVVVVVVVVVVVVVccr...',
  '...rccccccccccccccccccccccccr...',
  '....rrccccccccccccccccccccrr....',
  '......rrrrrrrrrrrrrrrrrrrr......',
  '................................',
  '................................',
];
const ART16 = [ // the same person, cut down to what still reads at 16 pixels
  '................',
  '..rrrrrrrrrrrr..',
  '.raaaaaaaaaaaar.',
  '.rbbbbbbbbbbbbr.',
  '.rbbXXXXXXXXbbr.',
  '.rbXHHHHHHHHXbr.',
  '.rbXHSSSSSSHXbr.',
  '.rbYSESSSSESYbr.',
  '.rbYBSSSSSSBYbr.',
  '.rbbZZZZZZZZbbr.',
  '.rbYSZGggGZSYbr.',
  '.rVKKKKKKKKKKVr.',
  '.rcVVVVVVVVVVcr.',
  '.rccccccccccccr.',
  '..rrrrrrrrrrrr..',
  '................',
];
const COLORS = {
  a: '#ffffff', b: '#f7f5f0', c: '#e9e4da', r: '#cfc8bb', // tile: top band, middle, bottom band, rim
  E: '#2b2233', // bean eyes (the sprites' ink, never pure black)
  X: '#1f140d', Y: '#c48a64', Z: '#9096a6', V: '#4e525e', // outlines: each a darker step of what it wraps
  H: '#3a2a20', h: '#6a5040', S: '#f6cfa6', B: '#f5a3a3', // hair, its shine, skin, blush
  G: '#d4d7e0', g: '#ffffff', K: '#8a8f9c', // laptop lid, its logo, the base
};
const RGB = Object.fromEntries(Object.entries(COLORS).map(([k, h]) => [k, [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16))]));

const TILE = new Set(['a', 'b', 'c', 'r']);
// The icon at size x size, as RGBA: the person (no tile) filling it, centred. When a whole number
// of times fills it (near enough) it is drawn that way, every pixel sharp; otherwise (24, 32, 48: the
// taskbar's sizes) it is scaled to fill and each pixel averaged from 8x8 samples, soft at the edges
// like any other icon, rather than small in the middle of an empty square.
function pixels(size) {
  const art = size <= 16 ? ART16 : ART32;
  let x0 = Infinity, y0 = Infinity, x1 = -1, y1 = -1;
  art.forEach((row, y) => [...row].forEach((ch, x) => {
    if (!RGB[ch] || TILE.has(ch)) return;
    x0 = Math.min(x0, x); y0 = Math.min(y0, y); x1 = Math.max(x1, x); y1 = Math.max(y1, y);
  }));
  const bw = x1 - x0 + 1, bh = y1 - y0 + 1;
  const fit = size / Math.max(bw, bh);
  const k = fit >= 1 && Math.floor(fit) / fit >= 0.9 ? Math.floor(fit) : fit;
  const ox = (size - bw * k) / 2, oy = (size - bh * k) / 2;
  const at = (ax, ay) => {
    const cx = Math.floor(ax), cy = Math.floor(ay);
    if (cx < 0 || cy < 0 || cx >= bw || cy >= bh) return null;
    const ch = art[y0 + cy][x0 + cx];
    return RGB[ch] && !TILE.has(ch) ? RGB[ch] : null;
  };
  const buf = Buffer.alloc(size * size * 4);
  const N = Number.isInteger(k) ? 1 : 8;
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      let r = 0, g = 0, bl = 0, n = 0;
      for (let j = 0; j < N; j++) for (let i = 0; i < N; i++) {
        const col = at((x + (i + 0.5) / N - ox) / k, (y + (j + 0.5) / N - oy) / k);
        if (!col) continue;
        r += col[0]; g += col[1]; bl += col[2]; n++;
      }
      if (!n) continue;
      buf.set([Math.round(r / n), Math.round(g / n), Math.round(bl / n), Math.round((255 * n) / (N * N))], (y * size + x) * 4);
    }
  }
  return buf;
}

// ---- PNG -----------------------------------------------------------------------

const CRC_TABLE = Array.from({ length: 256 }, (_, n) => {
  let c = n;
  for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  return c >>> 0;
});
function crc32(buf) {
  let c = 0xffffffff;
  for (const b of buf) c = CRC_TABLE[(c ^ b) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}
function chunk(type, data) {
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length);
  const body = Buffer.concat([Buffer.from(type, 'ascii'), data]);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(body));
  return Buffer.concat([len, body, crc]);
}
function png(size) {
  const rgba = pixels(size);
  const rows = [];
  for (let y = 0; y < size; y++) {
    const row = Buffer.alloc(1 + size * 4); // leading 0 = no filter
    rgba.copy(row, 1, y * size * 4, (y + 1) * size * 4);
    rows.push(row);
  }
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(size, 0);
  ihdr.writeUInt32BE(size, 4);
  ihdr.set([8, 6, 0, 0, 0], 8); // 8-bit RGBA
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk('IHDR', ihdr),
    chunk('IDAT', zlib.deflateSync(Buffer.concat(rows))),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

// For windows and the dock: one picture per screen scale, each drawn at its own size.
function buildIcon(base = 32) {
  const { nativeImage } = require('electron');
  const img = nativeImage.createEmpty();
  for (const scale of [1, 1.25, 1.5, 2, 3, 4]) {
    const size = Math.round(base * scale);
    img.addRepresentation({ scaleFactor: scale, width: size, height: size, buffer: png(size) });
  }
  return img;
}

module.exports = { buildIcon, pixels, png, ART32, ART16, COLORS };
