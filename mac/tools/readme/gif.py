# README 的 GIF 和圖是這樣做的（圖放在 docs/images/）：
#   1. swiftc -O rec.swift -o rec        只錄島那一個視窗、連透明度一起（要給終端機「螢幕錄製」權限）
#   2. DESKMATES_PIN=mates DESKMATES_TEST="…" 開島，假滑鼠照劇本點（步驟看 Sources/Deskmates/SelfTest.swift）
#      ./rec <視窗編號> <秒> rec/tour.mkv 25 2
#   3. uv run --with pillow --with numpy python gif.py     墊上底色、圓角、沒變的地方不重存（GIF 才會小）
# 錄影放在這支旁邊的 rec/，做好的在 media/。最下面那幾行是每一張從哪一段、第幾秒剪的
import os, subprocess, sys
import numpy as np
from PIL import Image, ImageDraw
S = os.path.dirname(os.path.abspath(__file__))
OUT = S + "/media"
os.makedirs(OUT, exist_ok=True)
BG = np.array([0x6b, 0x7f, 0xa8], np.float32)      # 墊在島後面的底色

def read(mov, ss, dur, crop, w, h, fps=None):
    vf = f"crop={crop[2]}:{crop[3]}:{crop[0]}:{crop[1]}" + (f",fps={fps}" if fps else "") + f",scale={w}:{h}:flags=lanczos"
    args = ["ffmpeg", "-loglevel", "error", "-ss", str(ss)] + (["-t", str(dur)] if dur else []) + ["-i", S + "/rec/" + mov, "-vf", vf]
    if not dur: args += ["-frames:v", "1"]
    raw = subprocess.run(args + ["-f", "rawvideo", "-pix_fmt", "rgba", "-"], check=True, capture_output=True).stdout
    return np.frombuffer(raw, np.uint8).reshape(-1, h, w, 4)

def card_height(mov, t):
    f = read(mov, t, None, (0, 0, 2160, 960), 2160, 960)[0]
    rows = np.where(f[:, :, 3].max(axis=1) > 20)[0]
    return int(rows.max() + 2) // 2 * 2

def rounded(w, h, r):
    k = 4
    m = Image.new("L", (w * k, h * k), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, w * k - 1, h * k - 1], radius=r * k, fill=255)
    return np.asarray(m.resize((w, h), Image.LANCZOS))

def stage(frames, W, padx, pady):
    """島（已乘過透明度的 RGBA）墊在底色上，左右下留邊"""
    n, h, w, _ = frames.shape
    H = h + pady
    out = np.empty((n, H, W, 3), np.uint8)
    out[:] = BG.astype(np.uint8)
    a = frames[..., 3:4].astype(np.float32) / 255
    out[:, :h, padx:padx + w] = np.clip(frames[..., :3].astype(np.float32) + (1 - a) * BG, 0, 255).astype(np.uint8)
    return out

def layout(mov, at, W, pad, crop=None):
    ch = crop[3] if crop else card_height(mov, at)
    crop = crop or (0, 0, 2160, ch)
    padx = round(W * pad)
    w = W - 2 * padx
    h = round(crop[3] * w / crop[2])
    return crop, w, h, padx

def gif(name, mov, ss, dur, at, W=900, fps=15, colors=160, tol=6, pad=0.045, crop=None, pady=None, shape=None):
    # shape＝（另一段錄影, 秒）：這段沒錄到透明度，島的形狀借那一格的
    crop, w, h, padx = layout(shape[0] if shape else mov, shape[1] if shape else at, W, pad, crop)
    got = read(mov, ss, dur, crop, w, h, fps)
    if shape:
        got = got.copy()
        got[..., 3] = read(shape[0], shape[1], None, crop, w, h)[0][..., 3]
    frames = stage(got, W, padx, padx if pady is None else pady)
    n, H = len(frames), frames.shape[1]
    # 色盤只看島裡面（底色佔太多會把金色、彩色擠掉），底色另外補一條
    px = padx if padx else 0
    sample = [f[:, px:W - px] if px else f for f in frames[:: max(1, n // 24)]]
    strip = np.empty((8, sample[0].shape[1], 3), np.uint8); strip[:] = BG.astype(np.uint8)
    pal = Image.fromarray(np.concatenate(sample + [strip], axis=0)).quantize(colors=colors, method=Image.MEDIANCUT, kmeans=3, dither=Image.NONE)
    inside = rounded(W, H, round(W * 0.022)) > 127
    T = 255
    shown = np.zeros((H, W, 3), np.int16) - 999
    out, durs = [], []
    for f in frames:
        q = Image.fromarray(f).quantize(palette=pal, dither=Image.NONE)
        idx = np.asarray(q).copy()
        rgb = np.asarray(q.convert("RGB")).astype(np.int16)
        same = (np.abs(f.astype(np.int16) - shown).max(axis=2) <= tol) | ~inside
        idx[same] = T
        if (idx != T).sum() == 0 and out:
            durs[-1] += 1000 // fps
            continue
        shown[~same] = rgb[~same]
        im = Image.fromarray(idx, "P")
        im.putpalette(pal.getpalette())
        out.append(im)
        durs.append(1000 // fps)
    path = f"{OUT}/{name}.gif"
    out[0].save(path, save_all=True, append_images=out[1:], duration=durs, loop=0, transparency=T, disposal=1, optimize=False)
    print(name, f"{W}x{H}", f"{len(out)}/{n} frames", round(os.path.getsize(path) / 1e6, 2), "MB")

def still(name, mov, t, W=1600, pad=0.045):
    crop, w, h, padx = layout(mov, t, W, pad)
    f = stage(read(mov, t, None, crop, w, h), W, padx, padx)[0]
    im = Image.fromarray(f).convert("RGBA")
    im.putalpha(Image.fromarray(rounded(W, f.shape[0], round(W * 0.022))))
    path = f"{OUT}/{name}.png"
    im.save(path, optimize=True)
    print(name, im.size, os.path.getsize(path) // 1024, "KB")

jobs = sys.argv[1:]
def want(n): return not jobs or n in jobs
if want("check"):
    f = read("cheer.mkv", 4.0, None, (0, 0, 2160, 960), 2160, 960)[0].astype(int)
    print("premultiplied:", round(float((f[..., :3].max(axis=2) <= f[..., 3] + 3).mean()), 4), "alpha values:", len(np.unique(f[..., 3])))
if want("open"): gif("open", "tour.mkv", 6.6, 6.6, 12.0, W=960, fps=20)
if want("cheer"): gif("cheer", "cheer.mov", 0.5, 6.8, 3.0, W=900, fps=15, colors=255, tol=3, shape=("tour.mkv", 11.5))
if want("studio"): gif("studio", "tour.mkv", 14.7, 5.5, 16.0, W=900, fps=12)
if want("theme"): gif("theme", "tour.mkv", 30.2, 9.0, 33.0, W=900, fps=12)
if want("island"): gif("island", "tour.mkv", 3.8, 5.0, 5.0, W=720, fps=12, pad=0, crop=(360, 0, 1440, 150), pady=0)
if want("stills"):
    still("wardrobe", "tour.mkv", 11.5)
    still("achievements", "tour.mkv", 24.6)
    still("pomodoro", "tour.mkv", 27.6)
