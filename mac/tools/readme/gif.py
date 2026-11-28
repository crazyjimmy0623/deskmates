# README 的 GIF 和圖是這樣做的（圖放在 docs/images/）：
#   1. swiftc -O rec.swift -o rec        連桌布一起錄（液態玻璃要有底下的桌布）：只合成 Deskmates 自己的視窗，別的 app、選單列、桌面圖示不會進來（要給終端機「螢幕錄製」權限）
#   2. 桌布換成自己的圖（別人的桌布不能放上公開的頁面），DESKMATES_DEMO=1（音樂、AI 清單用假的）DESKMATES_WALLPAPER_DIR=<只放自己桌布的資料夾> DESKMATES_PIN=mates DESKMATES_TEST="…" 開島，假滑鼠照劇本點（步驟看 Sources/Deskmates/SelfTest.swift）
#      ./rec 50 rec/tour2.mp4 25 2 268,0,1200,520      框是螢幕左上角算起的點；招募那段用 DESKMATES_PIN=cheer、換桌布那段用 w:名字、整個螢幕錄
#   3. uv run --with pillow --with numpy python gif.py     圓角、共用色盤、沒變的地方不重存（GIF 才會小）
# 錄影放在這支旁邊的 rec/，做好的在 media/。最下面那幾行是每一張從哪一段、第幾秒剪的
import os, subprocess, sys
import numpy as np
from PIL import Image, ImageDraw
S = os.path.dirname(os.path.abspath(__file__))
OUT = S + "/media"
os.makedirs(OUT, exist_ok=True)

def read(mov, ss, dur, crop, w, h, fps=None):
    vf = f"crop={crop[2]}:{crop[3]}:{crop[0]}:{crop[1]}" + (f",fps={fps}" if fps else "") + f",scale={w}:{h}:flags=lanczos"
    args = ["ffmpeg", "-loglevel", "error", "-ss", str(ss)] + (["-t", str(dur)] if dur else []) + ["-i", S + "/rec/" + mov, "-vf", vf]
    if not dur: args += ["-frames:v", "1"]
    raw = subprocess.run(args + ["-f", "rawvideo", "-pix_fmt", "rgb24", "-"], check=True, capture_output=True).stdout
    return np.frombuffer(raw, np.uint8).reshape(-1, h, w, 3)

def rounded(w, h, r):
    k = 4
    m = Image.new("L", (w * k, h * k), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, w * k - 1, h * k - 1], radius=r * k, fill=255)
    return np.asarray(m.resize((w, h), Image.LANCZOS))

CARD = (60, 0, 2280, 880)     # 卡片連旁邊一圈桌布

def size(crop, W):
    return W, round(crop[3] * W / crop[2]) // 2 * 2

def gif(name, mov, ss, dur, W=900, fps=12, colors=255, tol=10, crop=CARD):
    w, h = size(crop, W)
    frames = read(mov, ss, dur, crop, w, h, fps)
    n = len(frames)
    sample = list(frames[:: max(1, n // 24)])
    pal = Image.fromarray(np.concatenate(sample, axis=0)).quantize(colors=colors, method=Image.MEDIANCUT, kmeans=3, dither=Image.NONE)
    inside = rounded(w, h, round(w * 0.022)) > 127
    T = 255
    shown = np.zeros((h, w, 3), np.int16) - 999
    out, durs = [], []
    for f in frames:
        q = Image.fromarray(f).quantize(palette=pal, dither=Image.NONE)
        idx = np.asarray(q).copy()
        rgb = np.asarray(q.convert("RGB")).astype(np.int16)
        same = (np.abs(f.astype(np.int16) - shown).max(axis=2) <= tol) & inside
        idx[same | ~inside] = T
        if out and not (idx != T).any():
            durs[-1] += 1000 // fps
            continue
        if not out:
            idx = np.asarray(q).copy(); idx[~inside] = T
        shown[~same] = rgb[~same]
        im = Image.fromarray(idx, "P")
        im.putpalette(pal.getpalette()[:765] + [0, 0, 0])
        out.append(im)
        durs.append(1000 // fps)
    path = f"{OUT}/{name}.gif"
    out[0].save(path, save_all=True, append_images=out[1:], duration=durs, loop=0, transparency=T, disposal=1, optimize=False)
    print(name, f"{w}x{h}", f"{len(out)}/{n} frames", round(os.path.getsize(path) / 1e6, 2), "MB")

def still(name, mov, t, W=1600, crop=CARD):
    w, h = size(crop, W)
    f = read(mov, t, None, crop, w, h)[0]
    im = Image.fromarray(f).convert("RGBA")
    im.putalpha(Image.fromarray(rounded(w, h, round(w * 0.022))))
    path = f"{OUT}/{name}.png"
    im.save(path, optimize=True)
    print(name, im.size, os.path.getsize(path) // 1024, "KB")

jobs = sys.argv[1:]
def want(n): return not jobs or n in jobs
if want("open"): gif("open", "home.mp4", 7.2, 6.6, W=960, fps=15, crop=(60, 0, 2280, 560))
if want("cheer"): gif("cheer", "cheer2.mp4", 0.6, 7.0, fps=15)
if want("studio"): gif("studio", "tour2.mp4", 14.6, 6.0)
if want("theme"): gif("theme", "tour2.mp4", 30.2, 9.0)
if want("switch"): gif("switch", "switch2.mp4", 4.4, 9.6, W=720, fps=10, colors=220, tol=16, crop=(0, 0, 1736, 1132))
if want("stills"):
    still("wardrobe", "tour2.mp4", 12.5)
    still("achievements", "tour2.mp4", 25.5)
    still("pomodoro", "tour2.mp4", 28.5)
