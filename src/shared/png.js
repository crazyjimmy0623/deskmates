// PNG files into RGBA pixels. A small decoder of its own (8-bit colour, palette and grey at any
// depth, every filter, no interlacing), so the pictures come out byte for byte the same in the
// browser, in Node and in the Mac app (mac/Sources/DeskArt/Png.swift does the same steps).
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.Png = factory();
})(typeof self !== 'undefined' ? self : this, () => {
  // ---- Inflate (RFC 1951) ---------------------------------------------------------------------
  const LBASE = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258];
  const LEXT = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0];
  const DBASE = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577];
  const DEXT = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13];
  const ORDER = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15];

  // A canonical Huffman code: how many codes of each length, and the symbols in code order.
  const tree = () => ({ counts: new Uint16Array(16), symbols: new Uint16Array(320) });
  function build(t, lengths, off, n) {
    t.counts.fill(0);
    for (let i = 0; i < n; i++) t.counts[lengths[off + i]]++;
    t.counts[0] = 0;
    const offs = new Uint16Array(16);
    for (let i = 0, sum = 0; i < 16; i++) { offs[i] = sum; sum += t.counts[i]; }
    for (let i = 0; i < n; i++) if (lengths[off + i]) t.symbols[offs[lengths[off + i]]++] = i;
    return t;
  }
  const FIXED_L = (() => {
    const l = new Uint8Array(288);
    for (let i = 0; i < 288; i++) l[i] = i < 144 ? 8 : i < 256 ? 9 : i < 280 ? 7 : 8;
    return build(tree(), l, 0, 288);
  })();
  const FIXED_D = build(tree(), new Uint8Array(30).fill(5), 0, 30);

  // Raw DEFLATE data (no zlib header) into bytes; `size` is a guess at the output's length.
  function inflate(src, size) {
    let out = new Uint8Array(Math.max(size || 0, 64));
    let n = 0;
    let pos = 0;
    let buf = 0;
    let nb = 0;
    const bits = (k) => {
      while (nb < k) {
        if (pos >= src.length) throw new Error('png: the picture data ends early');
        buf |= src[pos++] << nb;
        nb += 8;
      }
      const v = buf & ((1 << k) - 1);
      buf >>>= k;
      nb -= k;
      return v;
    };
    const put = (b) => {
      if (n >= out.length) { const o = new Uint8Array(out.length * 2); o.set(out); out = o; }
      out[n++] = b;
    };
    const sym = (t) => {
      let sum = 0;
      let cur = 0;
      let len = 0;
      do {
        cur = 2 * cur + bits(1);
        len++;
        if (len > 15) throw new Error('png: bad Huffman code');
        sum += t.counts[len];
        cur -= t.counts[len];
      } while (cur >= 0);
      return t.symbols[sum + cur];
    };
    const lt = tree();
    const dt = tree();
    const ct = tree();
    let last = 0;
    do {
      last = bits(1);
      const type = bits(2);
      if (type === 0) {
        // Stored: skip to the next byte boundary, giving back whole bytes already read.
        pos -= nb >> 3;
        buf = 0;
        nb = 0;
        if (pos + 4 > src.length) throw new Error('png: the picture data ends early');
        const len = src[pos] | (src[pos + 1] << 8);
        pos += 4;
        if (pos + len > src.length) throw new Error('png: the picture data ends early');
        for (let i = 0; i < len; i++) put(src[pos + i]);
        pos += len;
        continue;
      }
      let L = FIXED_L;
      let D = FIXED_D;
      if (type === 2) {
        const hlit = bits(5) + 257;
        const hdist = bits(5) + 1;
        const hclen = bits(4) + 4;
        const cl = new Uint8Array(19);
        for (let i = 0; i < hclen; i++) cl[ORDER[i]] = bits(3);
        build(ct, cl, 0, 19);
        const all = new Uint8Array(hlit + hdist);
        for (let i = 0; i < hlit + hdist;) {
          const s = sym(ct);
          if (s < 16) { all[i++] = s; continue; }
          let rep;
          let v = 0;
          if (s === 16) {
            if (!i) throw new Error('png: bad code lengths');
            v = all[i - 1];
            rep = bits(2) + 3;
          } else rep = s === 17 ? bits(3) + 3 : bits(7) + 11;
          if (i + rep > hlit + hdist) throw new Error('png: bad code lengths');
          while (rep--) all[i++] = v;
        }
        L = build(lt, all, 0, hlit);
        D = build(dt, all, hlit, hdist);
      } else if (type !== 1) throw new Error('png: bad block type');
      for (;;) {
        const s = sym(L);
        if (s < 256) { put(s); continue; }
        if (s === 256) break;
        const li = s - 257;
        if (li >= 29) throw new Error('png: bad length code');
        const len = LBASE[li] + bits(LEXT[li]);
        const di = sym(D);
        if (di >= 30) throw new Error('png: bad distance code');
        const dist = DBASE[di] + bits(DEXT[di]);
        if (dist > n) throw new Error('png: distance too far back');
        for (let k = 0; k < len; k++) put(out[n - dist]);
      }
    } while (!last);
    return out.subarray(0, n);
  }

  // ---- PNG ------------------------------------------------------------------------------------
  const SIG = [137, 80, 78, 71, 13, 10, 26, 10];
  const CHANNELS = { 0: 1, 2: 3, 3: 1, 4: 2, 6: 4 };

  // Bytes of a PNG file into { w, h, data }: data is RGBA, 4 bytes a pixel, not premultiplied.
  function decode(bytes) {
    const b = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
    for (let i = 0; i < 8; i++) if (b[i] !== SIG[i]) throw new Error('png: not a PNG file');
    const u32 = (i) => ((b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3]) >>> 0;
    let p = 8;
    let w = 0;
    let h = 0;
    let depth = 0;
    let type = -1;
    let interlace = 0;
    let pal = null;
    let trns = null;
    const idat = [];
    while (p + 8 <= b.length) {
      const len = u32(p);
      const name = String.fromCharCode(b[p + 4], b[p + 5], b[p + 6], b[p + 7]);
      const d = b.subarray(p + 8, p + 8 + len);
      if (name === 'IHDR') { w = u32(p + 8); h = u32(p + 12); depth = d[8]; type = d[9]; interlace = d[12]; }
      else if (name === 'PLTE') pal = d;
      else if (name === 'tRNS') trns = d;
      else if (name === 'IDAT') idat.push(d);
      else if (name === 'IEND') break;
      p += 12 + len;
    }
    const ch = CHANNELS[type];
    if (!ch || !w || !h) throw new Error('png: unknown colour type');
    if (interlace) throw new Error('png: interlaced pictures are not supported');
    if (depth !== 8 && !((type === 0 || type === 3) && (depth === 1 || depth === 2 || depth === 4))) throw new Error(`png: ${depth}-bit pictures are not supported`);
    if (type === 3 && !pal) throw new Error('png: palette missing');
    const bitsPP = ch * depth;
    const stride = Math.ceil((w * bitsPP) / 8);
    const bpp = Math.max(1, bitsPP >> 3);
    let total = 0;
    for (const c of idat) total += c.length;
    const z = new Uint8Array(total);
    for (let i = 0, o = 0; i < idat.length; o += idat[i].length, i++) z.set(idat[i], o);
    const raw = inflate(z.subarray(2), h * (stride + 1));
    if (raw.length < h * (stride + 1)) throw new Error('png: the picture data ends early');
    // Undo each row's filter.
    const px = new Uint8Array(h * stride);
    for (let y = 0; y < h; y++) {
      const f = raw[y * (stride + 1)];
      const src = y * (stride + 1) + 1;
      const row = y * stride;
      for (let x = 0; x < stride; x++) {
        const a = x >= bpp ? px[row + x - bpp] : 0;
        const u = y ? px[row - stride + x] : 0;
        const c = y && x >= bpp ? px[row - stride + x - bpp] : 0;
        let v = raw[src + x];
        if (f === 1) v += a;
        else if (f === 2) v += u;
        else if (f === 3) v += (a + u) >> 1;
        else if (f === 4) {
          const q = a + u - c;
          const pa = Math.abs(q - a);
          const pb = Math.abs(q - u);
          const pc = Math.abs(q - c);
          v += pa <= pb && pa <= pc ? a : pb <= pc ? u : c;
        } else if (f !== 0) throw new Error('png: bad filter');
        px[row + x] = v & 255;
      }
    }
    // Into RGBA.
    const data = new Uint8Array(w * h * 4);
    const max = (1 << depth) - 1;
    const sample = (row, x) => (depth === 8 ? px[row + x] : (px[row + ((x * depth) >> 3)] >> (8 - depth - ((x * depth) & 7))) & max);
    for (let y = 0; y < h; y++) {
      const row = y * stride;
      for (let x = 0; x < w; x++) {
        const o = (y * w + x) * 4;
        if (type === 6) {
          const i = row + x * 4;
          data[o] = px[i]; data[o + 1] = px[i + 1]; data[o + 2] = px[i + 2]; data[o + 3] = px[i + 3];
        } else if (type === 2) {
          const i = row + x * 3;
          data[o] = px[i]; data[o + 1] = px[i + 1]; data[o + 2] = px[i + 2];
          const key = trns && trns.length >= 6 && px[i] === ((trns[0] << 8) | trns[1]) && px[i + 1] === ((trns[2] << 8) | trns[3]) && px[i + 2] === ((trns[4] << 8) | trns[5]);
          data[o + 3] = key ? 0 : 255;
        } else if (type === 3) {
          const k = sample(row, x);
          if (k * 3 + 2 >= pal.length) throw new Error('png: colour outside the palette');
          data[o] = pal[k * 3]; data[o + 1] = pal[k * 3 + 1]; data[o + 2] = pal[k * 3 + 2];
          data[o + 3] = trns && k < trns.length ? trns[k] : 255;
        } else if (type === 4) {
          const i = row + x * 2;
          data[o] = data[o + 1] = data[o + 2] = px[i];
          data[o + 3] = px[i + 1];
        } else {
          const v = sample(row, x);
          data[o] = data[o + 1] = data[o + 2] = depth === 8 ? v : (v * 255) / max;
          data[o + 3] = trns && trns.length >= 2 && v === ((trns[0] << 8) | trns[1]) ? 0 : 255;
        }
      }
    }
    return { w, h, data };
  }

  return { decode, inflate };
});
