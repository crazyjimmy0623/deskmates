"""已經做好的循環影片 → 加上人物動態（we_life.py 的呼吸、搖晃），重新存一份。
用法：uv run --with numpy --with opencv-python-headless python -I tools/wallpaper/life_video.py 輸入.mp4 設定.json 輸出.mp4"""
import subprocess, sys
from pathlib import Path
import numpy as np, cv2
sys.path.insert(0, str(Path(__file__).resolve().parent))
from we_life import Life
src, cfg, out = sys.argv[1:4]
probe = subprocess.run(['ffprobe', '-v', 'error', '-select_streams', 'v:0', '-show_entries', 'stream=width,height,r_frame_rate',
                        '-of', 'csv=p=0', src], capture_output=True, text=True, check=True).stdout.strip().split(',')
W, H = int(probe[0]), int(probe[1])          # 照輸入影片的大小和格數
rate = probe[2] if probe[2] not in ('', '0/0') else '30'
num, den = (rate.split('/') + ['1'])[:2]
fps = float(num) / (float(den) or 1) or 30.0   # 23.976 這種照原樣，不四捨五入
L = Life(cfg, W, H)
yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
dec = subprocess.Popen(['ffmpeg', '-v', 'error', '-noautorotate', '-i', src, '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'], stdout=subprocess.PIPE)
enc = subprocess.Popen(['ffmpeg', '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-s', f'{W}x{H}', '-r', rate, '-i', '-',
                        '-an', '-c:v', 'hevc_videotoolbox', '-q:v', '65', '-tag:v', 'hvc1', '-pix_fmt', 'yuv420p', out], stdin=subprocess.PIPE)
i = 0
while True:
    raw = dec.stdout.read(W * H * 3)
    if len(raw) < W * H * 3: break
    img = np.frombuffer(raw, np.uint8).reshape(H, W, 3)
    dx = np.zeros((H, W), np.float32); dy = np.zeros((H, W), np.float32)
    L.offset(i / fps, dx, dy)
    enc.stdin.write(cv2.remap(img, xx + dx, yy + dy, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT).tobytes())
    i += 1
    if i % 150 == 0: print(i, flush=True)
enc.stdin.close(); enc.wait(); print('->', out, i, 'frames')
