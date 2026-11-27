"""把 .aseprite 每一格（看得到的圖層疊起來）存成 png，不用裝 Aseprite。
用法：uv run --with pillow tools/ase_export.py 檔案.aseprite 輸出資料夾
"""
import struct
import sys
import zlib
from pathlib import Path

from PIL import Image


def read(path):
    data = Path(path).read_bytes()
    _, _, frames, w, h, depth = struct.unpack_from("<IHHHHH", data, 0)
    trans_idx = data[28]
    pos = 128
    layers, palette, tags, out = [], {}, [], []
    for _ in range(frames):
        fsize, _, old_chunks, dur = struct.unpack_from("<IHHH", data, pos)
        new_chunks = struct.unpack_from("<I", data, pos + 12)[0]
        p = pos + 16
        cels = []
        for _ in range(new_chunks or old_chunks):
            csize, ctype = struct.unpack_from("<IH", data, p)
            body = data[p + 6:p + csize]
            if ctype == 0x2004:  # 圖層
                lflags, ltype, child = struct.unpack_from("<HHH", body, 0)
                nlen = struct.unpack_from("<H", body, 16)[0]
                layers.append(dict(name=body[18:18 + nlen].decode("utf-8", "replace"),
                                   visible=bool(lflags & 1), type=ltype, child=child, opacity=body[12]))
            elif ctype == 0x2019:  # 調色盤
                _, first, last = struct.unpack_from("<III", body, 0)
                q = 20
                for i in range(first, last + 1):
                    eflags = struct.unpack_from("<H", body, q)[0]
                    palette[i] = tuple(body[q + 2:q + 6])
                    q += 6
                    if eflags & 1:
                        q += 2 + struct.unpack_from("<H", body, q)[0]
            elif ctype == 0x2018:  # 動畫標籤
                count = struct.unpack_from("<H", body, 0)[0]
                q = 10
                for _ in range(count):
                    a, b = struct.unpack_from("<HH", body, q)
                    nlen = struct.unpack_from("<H", body, q + 17)[0]
                    tags.append((body[q + 19:q + 19 + nlen].decode("utf-8", "replace"), a, b))
                    q += 19 + nlen
            elif ctype == 0x2005:  # 格子裡的圖
                li, x, y, op, ctyp = struct.unpack_from("<HhhBH", body, 0)
                if ctyp in (0, 2):
                    cw, ch = struct.unpack_from("<HH", body, 16)
                    raw = body[20:]
                    if ctyp == 2:
                        raw = zlib.decompress(raw)
                    cels.append(dict(layer=li, x=x, y=y, op=op, w=cw, h=ch, raw=raw))
                elif ctyp == 1:
                    cels.append(dict(layer=li, link=struct.unpack_from("<H", body, 16)[0], x=x, y=y, op=op))
            p += csize
        out.append(dict(dur=dur, cels=cels))
        pos += fsize
    return w, h, depth, layers, palette, trans_idx, tags, out


def cel_image(c, depth, palette, trans_idx):
    w, h, raw = c["w"], c["h"], c["raw"]
    if depth == 32:
        return Image.frombytes("RGBA", (w, h), raw[:w * h * 4])
    im = Image.new("RGBA", (w, h))
    if depth == 16:
        im.putdata([(raw[i * 2],) * 3 + (raw[i * 2 + 1],) for i in range(w * h)])
    else:
        im.putdata([(0, 0, 0, 0) if raw[i] == trans_idx else palette.get(raw[i], (0, 0, 0, 0))
                    for i in range(w * h)])
    return im


def visible(layers, i):
    """圖層和它上面每一層群組都要看得到"""
    if not layers[i]["visible"]:
        return False
    level = layers[i]["child"]
    for j in range(i - 1, -1, -1):
        if level == 0:
            break
        if layers[j]["child"] < level:
            if not layers[j]["visible"]:
                return False
            level = layers[j]["child"]
    return True


def render(src):
    """回傳 ([(圖, 毫秒)...], 動畫標籤)"""
    w, h, depth, layers, palette, ti, tags, frames = read(src)
    result = []
    for f in frames:
        canvas = Image.new("RGBA", (w, h))
        for c in sorted(f["cels"], key=lambda c: c["layer"]):
            li = c["layer"]
            if li >= len(layers) or layers[li]["type"] != 0 or not visible(layers, li) \
                    or layers[li]["name"] == "canvas_anchor":  # Unity 對齊用的定位點
                continue
            if "link" in c:
                src_c = next((x for x in frames[c["link"]]["cels"] if x["layer"] == li and "raw" in x), None)
                if not src_c:
                    continue
                c = dict(src_c, x=c["x"], y=c["y"])
            im = cel_image(c, depth, palette, ti)
            a = c["op"] * layers[li]["opacity"] / 255 / 255
            if a < 1:
                im.putalpha(im.getchannel("A").point(lambda v: int(v * a)))
            canvas.alpha_composite(im, (c["x"], c["y"]))
        result.append((canvas, f["dur"]))
    return result, tags


def main():
    src, dst = sys.argv[1], Path(sys.argv[2])
    dst.mkdir(parents=True, exist_ok=True)
    frames, tags = render(src)
    print(f"frames={len(frames)} tags={tags}")
    for i, (im, dur) in enumerate(frames):
        im.save(dst / f"f{i:02d}_{dur}ms.png")


if __name__ == "__main__":
    main()
