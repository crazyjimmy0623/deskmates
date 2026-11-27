"""把 Wallpaper Engine 的 .tex 轉成 png（RGBA8888、DXT1/3/5、LZ4、內嵌 png/jpg）
動畫貼圖（GIF 轉的 spritesheet）會切成一格一格，存在 輸出資料夾/frames/NNNN.png 和 durations.txt
用法：uv run --with pillow --with lz4 python -I we_tex.py 檔案.tex 輸出.png"""
import io, struct, sys
from pathlib import Path
import lz4.block
from PIL import Image

d = open(sys.argv[1], 'rb').read()
out = Path(sys.argv[2])
p = 0
def tag():
    global p
    e = d.index(b'\0', p); v = d[p:e].decode(); p = e + 1; return v
def i32():
    global p
    v = struct.unpack_from('<i', d, p)[0]; p += 4; return v
def f32():
    global p
    v = struct.unpack_from('<f', d, p)[0]; p += 4; return v

assert tag().startswith('TEXV'); assert tag().startswith('TEXI')
fmt, flags, tw, th, iw, ih, _ = [i32() for _ in range(7)]
cont = tag(); ver = int(cont[-1])
count = i32()
fif = i32() if ver >= 3 else -1
if ver >= 4: i32()   # isVideoMp4

def decode(raw, w, h):
    if raw[:4] == b'\x89PNG' or raw[:3] == b'\xff\xd8\xff':
        return Image.open(io.BytesIO(raw))
    if fmt == 0:
        return Image.frombytes('RGBA', (w, h), raw)
    if fmt == 8:   # RG88
        return Image.frombytes('LA', (w, h), raw)
    if fmt == 9:   # R8
        return Image.frombytes('L', (w, h), raw)
    four = {4: b'DXT5', 6: b'DXT3', 7: b'DXT1'}[fmt]
    hdr = struct.pack('<4sIIIIIII44xII4s20xI16x', b'DDS ', 124, 0x1007, h, w, 0, 0, 0, 32, 4, four, 0x1000)
    return Image.open(io.BytesIO(hdr + raw))

images = []
for _ in range(count):
    mips = i32()
    first = None
    for m in range(mips):
        w, h = i32(), i32()
        lz, unc = (i32(), i32()) if ver >= 2 else (0, 0)
        size = i32(); raw = d[p:p + size]; p += size
        if m == 0:
            if lz: raw = lz4.block.decompress(raw, uncompressed_size=unc)
            first = decode(raw, w, h).convert('RGBA')
    images.append(first)
print(f'{cont} fmt={fmt} flags={flags} tex={tw}x{th} img={iw}x{ih} images={count} mip0={images[0].size}')

if flags & 4 and p < len(d):   # 動畫
    sv = tag(); n = i32()
    gw, gh = (i32(), i32()) if sv == 'TEXS0003' else (0, 0)
    frames = []
    for _ in range(n):
        if sv == 'TEXS0001':
            vals = [i32(), struct.unpack_from('<f', d, p)[0]]; p += 4; vals += [i32() for _ in range(6)]
        else:
            vals = [i32()] + [f32() for _ in range(7)]
        frames.append(vals)
    print(f'{sv} frames={n} gif={gw}x{gh} first={frames[0]}')
    fd = out.parent / 'frames'; fd.mkdir(parents=True, exist_ok=True)
    with open(out.parent / 'durations.txt', 'w') as dur:
        for i, (img, ft, x, y, w, a, b, h) in enumerate(frames):
            W = w if w else a; H = h if h else b   # 有些是旋轉存的
            box = (round(x), round(y), round(x + abs(W)), round(y + abs(H)))
            images[img].crop(box).save(fd / f'{i:04d}.png')
            dur.write(f'{ft}\n')
    print('->', fd)
else:
    images[0].crop((0, 0, iw or images[0].width, ih or images[0].height)).save(out)
    print('->', out, images[0].size)
