# Reads .aseprite files without Aseprite: every frame flattened from its visible layers, and the tags.
# Used by game-art.py.
import struct, zlib, sys, json, os
from PIL import Image

SKIP = {'canvas_anchor', 'skeleton', 'BG'}

def read(path):
    d = open(path, 'rb').read()
    size, magic, nframes, w, h, depth, flags, speed = struct.unpack_from('<IHHHHHIH', d, 0)
    assert magic == 0xA5E0, 'not aseprite'
    transparent = d[28]
    pos = 128
    layers, frames, tags, palette = [], [], [], [(0, 0, 0, 0)] * 256
    for f in range(nframes):
        fsize, fmagic, old_chunks, dur = struct.unpack_from('<IHHH', d, pos)
        nchunks = struct.unpack_from('<I', d, pos + 12)[0] or old_chunks
        p = pos + 16
        cels = []
        for _ in range(nchunks):
            csize, ctype = struct.unpack_from('<IH', d, p)
            b = p + 6
            if ctype == 0x2004:
                lflags, ltype, child, _, _, blend, opacity = struct.unpack_from('<HHHHHHB', d, b)
                nlen = struct.unpack_from('<H', d, b + 16)[0]
                name = d[b + 18:b + 18 + nlen].decode('utf8', 'replace')
                layers.append({'visible': bool(lflags & 1), 'type': ltype, 'child': child, 'opacity': opacity, 'name': name, 'bg': bool(lflags & 8)})
            elif ctype == 0x2005:
                li, x, y, op, ct, z = struct.unpack_from('<HhhBHh', d, b)
                q = b + 16
                if ct in (0, 2):
                    cw, ch = struct.unpack_from('<HH', d, q)
                    raw = d[q + 4:p + csize]
                    if ct == 2: raw = zlib.decompress(raw)
                    cels.append({'layer': li, 'x': x, 'y': y, 'op': op, 'w': cw, 'h': ch, 'raw': raw})
                elif ct == 1:
                    link = struct.unpack_from('<H', d, q)[0]
                    cels.append({'layer': li, 'link': link, 'op': op})
            elif ctype == 0x2019:
                n, first, last = struct.unpack_from('<III', d, b)
                q = b + 20
                for i in range(first, last + 1):
                    ef = struct.unpack_from('<H', d, q)[0]
                    palette[i] = tuple(d[q + 2:q + 6])
                    q += 6
                    if ef & 1:
                        nl = struct.unpack_from('<H', d, q)[0]; q += 2 + nl
            elif ctype == 0x2018:
                n = struct.unpack_from('<H', d, b)[0]
                q = b + 10
                for _ in range(n):
                    fr, to, direction = struct.unpack_from('<HHB', d, q)
                    nl = struct.unpack_from('<H', d, q + 17)[0]
                    tags.append({'name': d[q + 19:q + 19 + nl].decode('utf8', 'replace'), 'from': fr, 'to': to, 'dir': direction})
                    q += 19 + nl
            p += csize
        frames.append({'dur': dur, 'cels': cels})
        pos += fsize
    # group visibility: a layer is hidden if any parent group is hidden
    vis = []
    stack = []
    for l in layers:
        while len(stack) > l['child']: stack.pop()
        v = l['visible'] and all(stack)
        vis.append(v)
        if l['type'] == 1: stack.append(v)
    def cel_image(fi, c):
        if 'link' in c:
            for o in frames[c['link']]['cels']:
                if o['layer'] == c['layer']: return cel_image(c['link'], o)
            return None, 0, 0
        raw, cw, ch = c['raw'], c['w'], c['h']
        if depth == 32: im = Image.frombytes('RGBA', (cw, ch), raw)
        elif depth == 16:
            im = Image.frombytes('LA', (cw, ch), raw).convert('RGBA')
        else:
            px = bytearray()
            for v in raw: px += bytes((0, 0, 0, 0) if v == transparent else palette[v])
            im = Image.frombytes('RGBA', (cw, ch), bytes(px))
        return im, c['x'], c['y']
    out = []
    for fi, f in enumerate(frames):
        canvas = Image.new('RGBA', (w, h), (0, 0, 0, 0))
        for c in sorted(f['cels'], key=lambda c: c['layer']):
            if c['layer'] >= len(layers) or not vis[c['layer']] or layers[c['layer']]['type'] != 0 or layers[c['layer']]['name'] in SKIP: continue
            im, x, y = cel_image(fi, c)
            if im is None: continue
            a = layers[c['layer']]['opacity'] * c['op'] // 255
            if a < 255: im.putalpha(im.getchannel('A').point(lambda v: v * a // 255))
            tmp = Image.new('RGBA', (w, h), (0, 0, 0, 0)); tmp.paste(im, (x, y))
            canvas = Image.alpha_composite(canvas, tmp)
        out.append(canvas)
    return {'w': w, 'h': h, 'depth': depth, 'frames': out, 'durs': [f['dur'] for f in frames], 'tags': tags, 'layers': [(l['name'], v) for l, v in zip(layers, vis)]}

if __name__ == '__main__':
    for path in sys.argv[1:]:
        a = read(path)
        name = os.path.splitext(os.path.basename(path))[0]
        print(name, a['w'], 'x', a['h'], 'depth', a['depth'], 'frames', len(a['frames']), 'durs', sorted(set(a['durs'])))
        print('  tags', [(t['name'], t['from'], t['to']) for t in a['tags']])
        print('  layers', a['layers'])
        n = len(a['frames']); cols = min(n, 12); rows = (n + cols - 1) // cols
        sheet = Image.new('RGBA', (cols * a['w'], rows * a['h']), (60, 60, 70, 255))
        for i, f in enumerate(a['frames']): sheet.alpha_composite(f, ((i % cols) * a['w'], (i // cols) * a['h']))
        sheet.save(name + '.sheet.png')
