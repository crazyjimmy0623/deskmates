"""把一段動畫裁成 KnightNotch 用的格子圖，放進 ~/.knightnotch/ 某個角色的資料夾。

用法：uv run --with pillow tools/import_frames.py 檔案 名字 [標籤名或 起-迄] [選項]
  檔案：.aseprite，或一張橫排的格子圖 .png（要給 --frame）
  名字：idle（平常）、pet（被摸）、rest（深夜休息）
  --character 角色名   放進 characters/<角色名>/；不給＝邦邦（frames/）
  --frame 寬          .png 每格多寬（高＝整張圖的高）
  --ms 150 或 167,150,167,183   .png 每格幾毫秒（一個數＝每格一樣）
  --scale 2           整數倍放大（不模糊）。一格像素＝螢幕一點，小圖可以放大
  --hole 000000       角色身上被圍起來的透明洞（例：騎士頭盔的 T）填這個顏色，不然會透出後面的桌布

例：import_frames.py bunbun.aseprite idle Idle
    import_frames.py hotspring.aseprite rest 0-7
    import_frames.py Player_Idle.png idle --frame 16 --ms 167,150,167,183 --scale 3 --hole 000000 --character 數字地下城

同一段動畫每格用一樣的框裁（全部格子的聯集），腳底對齊不會跳。
"""
import argparse
import shutil
import sys
from pathlib import Path

from PIL import Image

ap = argparse.ArgumentParser()
ap.add_argument("src")
ap.add_argument("name", choices=["idle", "pet", "rest"])
ap.add_argument("pick", nargs="?")
ap.add_argument("--character")
ap.add_argument("--frame", type=int)
ap.add_argument("--ms", default="100")
ap.add_argument("--scale", type=int, default=1)
ap.add_argument("--hole")
a = ap.parse_args()
if a.character in ("邦邦", ""):
    a.character = None                     # 邦邦固定放 frames/
if a.character and (Path(a.character).name != a.character or a.character in (".", "..")):
    ap.error("--character 只能是一個資料夾名字")
if a.scale < 1:
    ap.error("--scale 至少 1")
try:
    hole = (*bytes.fromhex(a.hole), 255) if a.hole else None
    assert hole is None or len(hole) == 4
except (ValueError, AssertionError):
    ap.error("--hole 要是 6 位數的顏色，例：000000")


def fill_holes(im):
    """從圖的邊往裡走透明的格子，走不到的透明格子就是被圍起來的洞"""
    w, h = im.size
    px = im.load()
    seen = set()
    todo = [(x, y) for x in range(w) for y in (0, h - 1)] + [(x, y) for y in range(h) for x in (0, w - 1)]
    while todo:
        x, y = todo.pop()
        if (x, y) in seen or not (0 <= x < w and 0 <= y < h) or px[x, y][3]:
            continue
        seen.add((x, y))
        todo += [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]
    for y in range(h):
        for x in range(w):
            if not px[x, y][3] and (x, y) not in seen:
                px[x, y] = hole
    return im

if a.src.lower().endswith(".png"):
    if not a.frame:
        sys.exit(".png 要給 --frame（每格多寬）")
    sheet = Image.open(a.src).convert("RGBA")
    if a.frame <= 0 or sheet.width % a.frame:
        ap.error(f"圖寬 {sheet.width} 不能被 --frame {a.frame} 整除")
    n = sheet.width // a.frame
    ms = [int(v) for v in a.ms.split(",")]
    if any(v <= 0 for v in ms) or len(ms) not in (1, n):
        ap.error(f"--ms 要是正數，給 1 個或 {n} 個")
    frames = [(sheet.crop((i * a.frame, 0, (i + 1) * a.frame, sheet.height)), ms[i % len(ms)]) for i in range(n)]
    tags = []
else:
    sys.path.insert(0, str(Path(__file__).parent))
    from ase_export import render  # noqa: E402
    frames, tags = render(a.src)

lo, hi = 0, len(frames) - 1
if a.pick:
    tag = next((t for t in tags if t[0] == a.pick), None)
    if tag:
        lo, hi = tag[1], tag[2]
    else:
        lo, hi = (int(v) for v in a.pick.split("-"))
if not 0 <= lo <= hi < len(frames):
    ap.error(f"範圍 {lo}-{hi} 超出 0-{len(frames) - 1}")
frames = frames[lo:hi + 1]

box = None
for im, _ in frames:
    bb = im.getbbox()
    if bb:
        box = bb if box is None else (min(box[0], bb[0]), min(box[1], bb[1]), max(box[2], bb[2]), max(box[3], bb[3]))
if box is None:
    sys.exit("這段動畫全部是透明的")

base = Path.home() / ".knightnotch"
dst = (base / "characters" / a.character if a.character else base / "frames") / a.name
# 先寫進暫存資料夾，寫完才換掉舊的（中途失敗舊圖還在）
tmp = dst.with_name(dst.name + ".new")
shutil.rmtree(tmp, ignore_errors=True)
tmp.mkdir(parents=True)
for i, (im, dur) in enumerate(frames):
    im = im.crop(box)
    if hole:
        im = fill_holes(im)
    if a.scale > 1:
        im = im.resize((im.width * a.scale, im.height * a.scale), Image.NEAREST)
    im.save(tmp / f"{i:02d}_{dur}ms.png")
shutil.rmtree(dst, ignore_errors=True)
tmp.rename(dst)
w, h = (box[2] - box[0]) * a.scale, (box[3] - box[1]) * a.scale
print(f"{a.character or '邦邦'} {a.name}: {len(frames)} 格，{w}x{h}，存在 {dst}")
