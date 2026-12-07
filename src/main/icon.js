// The app icon, the same as the macOS one (mac/tools/icon/make-icon.swift): a little person with bean
// eyes peeking over a laptop, hands on the keys, on a white tile. It is pixel art all the way
// down (the tile's stepped corners too): a 32x32 drawing, plus a 16x16 one for the smallest size.
// Every size shows one of them scaled by a whole number, centred, so nothing is ever blurred.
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

// The icon at size x size, as RGBA: the biggest drawing that fits a whole number of times, centred.
function pixels(size) {
  const art = size >= 32 ? ART32 : ART16;
  const n = art.length;
  const k = Math.max(1, Math.floor(size / n));
  const o = Math.floor((size - n * k) / 2);
  const buf = Buffer.alloc(size * size * 4);
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const col = RGB[art[Math.floor((y - o) / k)]?.[Math.floor((x - o) / k)]];
      if (!col || x < o || y < o) continue;
      buf.set([...col, 255], (y * size + x) * 4);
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
