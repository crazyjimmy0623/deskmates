"""循環桌布影片 → 深度圖（給 KnightNotch 的滑鼠視差用），存成 影片名.depth.png 放在影片旁邊。
抽十幾張平均分佈的畫面取中位數（雪、粒子、螢火蟲會動，中位數就把它們去掉），丟給 Depth Anything V2。
近＝白、遠＝黑；人物的邊往外撐一點再模糊，視差時背景才不會被拉進人物的輪廓裡。
用法：uv run --with torch --with transformers --with pillow --with opencv-python-headless python -I tools/wallpaper/make_depth.py 影片.mp4 [--frames 15]
"""
import argparse, json, subprocess
from pathlib import Path
import numpy as np, cv2, torch
from PIL import Image
from transformers import pipeline

ap = argparse.ArgumentParser()
ap.add_argument('videos', nargs='+'); ap.add_argument('--frames', type=int, default=15)
ap.add_argument('--model', default='depth-anything/Depth-Anything-V2-Base-hf')
args = ap.parse_args()
pipe = pipeline('depth-estimation', model=args.model, device='mps' if torch.backends.mps.is_available() else 'cpu')

for v in map(Path, args.videos):
    dur = float(subprocess.run(['ffprobe', '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', str(v)],
                               capture_output=True, text=True).stdout)
    W, H = 1920, 1080
    frames = []
    for i in range(args.frames):
        t = dur * (i + 0.5) / args.frames
        raw = subprocess.run(['ffmpeg', '-v', 'error', '-ss', f'{t:.3f}', '-i', str(v), '-frames:v', '1',
                              '-vf', f'scale={W}:{H}', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'], capture_output=True).stdout
        frames.append(np.frombuffer(raw, np.uint8).reshape(H, W, 3))
    still = np.median(np.stack(frames), axis=0).astype(np.uint8)
    d = np.asarray(pipe(Image.fromarray(still))['predicted_depth'].squeeze().float().cpu())
    d = cv2.resize(d, (W, H), interpolation=cv2.INTER_CUBIC)
    lo, hi = np.percentile(d, 1), np.percentile(d, 99.5)
    d = np.clip((d - lo) / max(hi - lo, 1e-6), 0, 1)   # 整張一樣深時不除以零
    d = cv2.dilate(d, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (19, 19)))   # 近的往外撐
    d = cv2.GaussianBlur(d, (0, 0), 5)
    out = v.with_suffix('.depth.png')
    Image.fromarray((d * 255 + 0.5).astype(np.uint8)).save(out)
    print('->', out)
