"""Wallpaper Engine 場景 → 4K 循環影片（近似）
用法：
  uv run --with numpy --with opencv-python-headless --with pillow --with lz4 python -I we_scene.py \
      場景資料夾 素材資料夾 輸出.mp4 [--dur 22] [--fade 2] [--fps 30] [--size 3840x2160] [--pixel] [--preview 秒數]
圖層照 scene.json 由下往上疊：位置、大小、縮放、旋轉、翻面、透明度、顏色、混合模式；動畫貼圖照格子時間播。
每層的特效照原本 shader 的公式算，順序照場景：
  位移：waterripple、waterwaves、shake、foliagesway（UV 模式）、iris；waterflow
  顏色：pulse、opacity、blurprecise、godrays、shine
粒子（sprite、spritetrail）近似：發射器、系統的位置／縮放／旋轉、場景覆寫（數量、速率、大小、透明、壽命、速度、顏色）、
壽命、大小、顏色、淡入淡出、閃爍、飄動、阻力、旋轉、格子動畫、沒有事件的子系統。
不做：滑鼠互動（含 cursorripple、controlpointattract）、聲音反應、時鐘文字、景深模糊、
折射粒子（扭曲背後的畫面，例如折射雨、水面漣漪）、跟著粒子跑／粒子死掉才生的子系統、3D 透視。
照場景原本大小畫，最後放大／縮小到蓋滿 --size 再切中間；--pixel＝像素圖，用最近鄰放大整數倍。
--preview 只畫那一秒的一張圖（輸出路徑換成 .png）。
"""
import argparse, io, json, math, struct, subprocess, sys
from pathlib import Path
import numpy as np, cv2, lz4.block
from PIL import Image

TAU = math.tau
ap = argparse.ArgumentParser()
ap.add_argument('scene'); ap.add_argument('assets'); ap.add_argument('out')
ap.add_argument('--dur', type=float, default=22); ap.add_argument('--fade', type=float, default=2)
ap.add_argument('--fps', type=int, default=30); ap.add_argument('--preview', type=float)
ap.add_argument('--size', default='3840x2160', help='輸出大小，蓋滿再切中間')
ap.add_argument('--pixel', action='store_true', help='像素圖：最近鄰放大整數倍')
ap.add_argument('--ps', type=float, help='粒子用幾倍解析度畫（預設場景寬 ≤ 2600 用 1，不然 0.5）')
ap.add_argument('--life', help='人物動態設定 JSON（見 we_life.py），加在最底下那層')
args = ap.parse_args()
SCENE, ASSETS = Path(args.scene), Path(args.assets)
OW, OH = map(int, args.size.lower().split('x'))


# ---------- 讀檔 ----------
def find(rel):
    for root in (SCENE, ASSETS):
        if (root / rel).exists(): return root / rel
    raise FileNotFoundError(rel)

def jload(rel): return json.loads(find(rel).read_text(encoding='utf-8'))

def val(v):
    """場景裡的值可能包成 {"user": 屬性名, "value": 值}"""
    return v.get('value') if isinstance(v, dict) else v

def vec(s, n=3, default=0.0):
    s = val(s)
    if s is None: return [default] * n
    if isinstance(s, (int, float)): return [float(s)] * n
    v = [float(x) for x in str(s).split()]
    return (v + [default] * n)[:n]

def num(s, default):
    s = val(s)
    if isinstance(s, (int, float)): return float(s)
    if isinstance(s, str):
        try: return float(s.split()[0])
        except (ValueError, IndexError): return default
    return default       # 沒有、或是腳本（{"script": ...}）

def visible(v):
    if isinstance(v, dict): return bool(v.get('value', True))
    return v is not False

def decode(raw, w, h, fmt):
    """回傳 uint8 HxWx4"""
    if raw[:4] == b'\x89PNG' or raw[:3] == b'\xff\xd8\xff' or raw[:4] == b'GIF8':
        return np.asarray(Image.open(io.BytesIO(raw)).convert('RGBA'))
    if fmt == 0:
        return np.frombuffer(raw, np.uint8)[:w * h * 4].reshape(h, w, 4)
    if fmt == 8:     # RG88
        rg = np.frombuffer(raw, np.uint8)[:w * h * 2].reshape(h, w, 2)
        a = np.zeros((h, w, 4), np.uint8); a[..., :2] = rg; a[..., 3] = 255
        return a
    if fmt == 9:     # R8
        r = np.frombuffer(raw, np.uint8)[:w * h].reshape(h, w)
        a = np.zeros((h, w, 4), np.uint8); a[..., 0] = r; a[..., 3] = 255
        return a
    four = {4: b'DXT5', 6: b'DXT3', 7: b'DXT1'}[fmt]
    hdr = struct.pack('<4sIIIIIII44xII4s20xI16x', b'DDS ', 124, 0x1007, h, w, 0, 0, 0, 32, 4, four, 0x1000)
    return np.asarray(Image.open(io.BytesIO(hdr + raw)).convert('RGBA'))

_tex = {}
def load_tex(name):
    """回傳 (圖 HxWx4 float 或 None, 格子 [(uint8 圖, 秒)] 或 None, 格式)；圖已裁成實際大小"""
    if name in _tex: return _tex[name]
    d = find(f'materials/{name}.tex').read_bytes(); p = 0
    def tag():
        nonlocal p; e = d.index(b'\0', p); v = d[p:e].decode(); p = e + 1; return v
    def i32():
        nonlocal p; v = struct.unpack_from('<i', d, p)[0]; p += 4; return v
    def f32():
        nonlocal p; v = struct.unpack_from('<f', d, p)[0]; p += 4; return v
    tag(); tag()
    fmt, flags, tw, th, iw, ih, _ = [i32() for _ in range(7)]
    cont = tag(); ver = int(cont[-1]); count = i32()
    if ver >= 3: i32()
    if ver >= 4: i32()
    imgs = []
    for _ in range(count):
        mips = i32(); first = None
        for m in range(mips):
            w, h = i32(), i32()
            lz, unc = (i32(), i32()) if ver >= 2 else (0, 0)
            size = i32(); raw = d[p:p + size]; p += size
            if m == 0:
                if lz: raw = lz4.block.decompress(raw, uncompressed_size=unc)
                first = decode(raw, w, h, fmt)
        imgs.append(first)
    frames = None
    if flags & 4 and p < len(d):
        sv = tag(); n = i32()
        if sv == 'TEXS0003': i32(); i32()
        frames = []
        for _ in range(n):
            if sv == 'TEXS0001': vals = [i32(), f32()] + [float(i32()) for _ in range(6)]
            else: vals = [i32()] + [f32() for _ in range(7)]
            img, ft, x, y, w, a, b, h = vals
            W_ = w if w else a; H_ = h if h else b
            fr = imgs[img][round(y):round(y + abs(H_)), round(x):round(x + abs(W_))]
            if fr.shape[0] >= abs(H_) - 1 and fr.shape[1] >= abs(W_) - 1 and fr.size:   # 有些格子座標超出圖片，跳過
                frames.append((fr, max(float(ft), 1e-3)))
        if frames:      # 每格畫在同一塊上：大小不同的格子拉成第一格的大小
            h0, w0 = frames[0][0].shape[:2]
            frames = [(f if f.shape[:2] == (h0, w0) else cv2.resize(np.ascontiguousarray(f), (w0, h0), interpolation=cv2.INTER_NEAREST), ft)
                      for f, ft in frames]
        frames = frames or None
    img = None if frames else imgs[0][:ih or None, :iw or None].astype(np.float32) / 255
    _tex[name] = (img, frames, fmt)
    return _tex[name]

def tex_rgba(name):
    """不管是不是動畫，拿第一張 float 圖"""
    img, frames, _ = load_tex(name)
    return img if img is not None else frames[0][0].astype(np.float32) / 255

def sample_wrap(img, x, y):
    """在 [0,1) 包起來的 UV 上雙線性取樣（x、y 是陣列；texel 中心在 (i+0.5)/w）"""
    h, w = img.shape[:2]
    return cv2.remap(img, np.mod(x * w - 0.5, w).astype(np.float32), np.mod(y * h - 0.5, h).astype(np.float32),
                     cv2.INTER_LINEAR, borderMode=cv2.BORDER_WRAP)

def smoothstep(e0, e1, x):
    if e1 == e0: return np.where(np.asarray(x) >= e0, 1.0, 0.0)
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)

def rot(v, r): return (v[0] * math.cos(r) - v[1] * math.sin(r), v[0] * math.sin(r) + v[1] * math.cos(r))

def bbox(m, pad=8):
    ys, xs = np.nonzero(m > 0.002)
    if len(xs) == 0: return None
    H_, W_ = m.shape
    return (max(ys.min() - pad, 0), min(ys.max() + pad + 1, H_), max(xs.min() - pad, 0), min(xs.max() + pad + 1, W_))

def union(boxes):
    boxes = [b for b in boxes if b]
    if not boxes: return None
    return (min(b[0] for b in boxes), max(b[1] for b in boxes), min(b[2] for b in boxes), max(b[3] for b in boxes))

# 特效參數：舊版場景用 label（ui_editor_properties_…）當名字，照 shader 的註解換成 material 名
_keys = {}
def keymap(effect):
    if effect not in _keys:
        m = {}
        root = ASSETS / 'effects' / effect / 'shaders'
        for f in (root.rglob('*') if root.exists() else []):
            if f.suffix not in ('.frag', '.vert'): continue
            for line in f.read_text(encoding='utf-8', errors='ignore').splitlines():
                i = line.find('// {')
                if i < 0: continue
                try: d = json.loads(line[i + 3:])
                except ValueError: continue
                if 'material' in d and 'label' in d: m[d['label']] = d['material']
        _keys[effect] = m
    return _keys[effect]


# ---------- 場景 ----------
scene = json.loads((SCENE / 'scene.json').read_text(encoding='utf-8'))
proj = scene['general']['orthogonalprojection']
W, H = int(proj['width']), int(proj['height'])
CLEAR = np.array(vec(scene['general'].get('clearcolor'), 3, 0.0), np.float32)
# 鏡頭視差開著的場景：不在正中間的圖層，位置會照它的深度從畫面中間往外推（深度 × 視差量），大小不變。
# 滑鼠不動時就是這樣；量過「海邊少女」的眨眼貼片，照這樣算跟底下的臉差不到 0.2 像素，不算就偏三分之一個貼片寬。
PARALLAX = num(scene['general'].get('cameraparallaxamount'), 0.0) if visible(scene['general'].get('cameraparallax', False)) else 0.0
PS = args.ps if args.ps else (1.0 if W <= 2600 else 0.5)
print('場景', W, 'x', H, '→', OW, 'x', OH, '粒子解析度', PS)


# ---------- 圖層特效（都在圖層自己的貼圖座標裡算） ----------
class Ripple:
    kind = 'disp'
    def __init__(s, L, c, tex, combos):
        s.L = L
        s.a2 = c.get('animationspeed', 0.15) ** 2; s.scale = c.get('scale', 1.0)
        s.ss2 = c.get('scrollspeed', 0.0) ** 2; s.dir = c.get('scrolldirection', 0.0)
        s.ratio = c.get('ratio', 1.0); s.k = c.get('ripplestrength', 0.1) ** 2
        m = L.mask(tex, 1)
        s.mask = m if m is not None else np.ones((L.h, L.w), np.float32)
        s.box = bbox(s.mask)
        s.N = np.ascontiguousarray(tex_rgba(tex[2] if len(tex) > 2 and tex[2] else 'effects/waterripplenormal')[..., :3])
    def offset(s, t, dx, dy):
        if not s.box: return
        y0, y1, x0, x1 = s.box; L = s.L
        u, v, m = L.U[y0:y1, x0:x1], L.V[y0:y1, x0:x1], s.mask[y0:y1, x0:x1]
        sc = rot((0, 1), s.dir); sx, sy = sc[0] * s.ss2 * t, sc[1] * s.ss2 * t
        at = t * s.a2; asp = L.w / L.h
        n1 = sample_wrap(s.N, (u + at + sx) * s.scale * asp, (v + at + sy) * s.scale * s.ratio) * 2 - 1
        n2 = sample_wrap(s.N, (u * 1.333 - at + sx) * s.scale * asp, (v * 1.333 - at + sy) * s.scale * s.ratio) * 2 - 1
        nx, ny, nz = n1[..., 0] + n2[..., 0], n1[..., 1] + n2[..., 1], n1[..., 2]
        l = np.sqrt(nx * nx + ny * ny + nz * nz) + 1e-6
        dx[y0:y1, x0:x1] += nx / l * s.k * m * L.w
        dy[y0:y1, x0:x1] += ny / l * s.k * m * L.h

class Waves:
    kind = 'disp'
    def __init__(s, L, c, tex, combos):
        s.L = L
        s.speed = c.get('speed', 5.0); s.scale = c.get('scale', 200.0); s.k = c.get('strength', 0.1) ** 2
        s.persp = c.get('perspective', 0.0); s.d = rot((0, 1), c.get('direction', 0.0))
        m = L.mask(tex, 1)
        s.mask = m if m is not None else np.ones((L.h, L.w), np.float32)
        s.box = bbox(s.mask)
    def offset(s, t, dx, dy):
        if not s.box: return
        y0, y1, x0, x1 = s.box; L = s.L
        u, v, m = L.U[y0:y1, x0:x1], L.V[y0:y1, x0:x1], s.mask[y0:y1, x0:x1]
        pos = np.abs((u - 0.5) * s.d[0] + (v - 0.5) * s.d[1])
        dist = t * s.speed + (u * s.d[0] + v * s.d[1]) * (s.scale + s.persp * pos)
        st = np.sin(dist) * (s.k + s.persp * pos) * m
        dx[y0:y1, x0:x1] += st * s.d[1] * L.w
        dy[y0:y1, x0:x1] += st * -s.d[0] * L.h

class Shake:
    kind = 'disp'
    def __init__(s, L, c, tex, combos):
        s.L = L; s.box = None
        s.speed = c.get('speed', 1.0); s.amp2 = c.get('strength', 0.1) ** 2
        s.fx, s.fy = vec(c.get('friction', '1 1'), 2, 1.0); b = vec(c.get('bounds', '0 1'), 2)
        s.bx, s.by = b[0], 1.0 / max(b[1] - b[0], 1e-6)
        if len(tex) < 2 or not tex[1]: return        # 沒有方向圖＝util/noflow，不會動
        s.flow = L.flow(tex[1])
        ph = L.mask(tex, 2)
        s.phase = (ph if ph is not None else np.zeros((L.h, L.w), np.float32)) * TAU
        s.mask = L.mask(tex, 3)
        mm = np.abs(s.flow).max(axis=2) * (s.mask if s.mask is not None else 1)
        s.box = bbox(mm)
    def offset(s, t, dx, dy):
        if not s.box: return
        y0, y1, x0, x1 = s.box; L = s.L
        time = s.speed * t + s.phase[y0:y1, x0:x1]
        o = np.sin(np.mod(time, TAU)) * 0.498 + 0.5
        o = np.where(np.cos(time) >= 0, o ** s.fy, 1 - (1 - o) ** s.fx)
        o = np.clip((o - s.bx) * s.by, 0, 1) * 2 - 1
        k = o * s.amp2
        if s.mask is not None: k = k * s.mask[y0:y1, x0:x1]
        dx[y0:y1, x0:x1] += k * s.flow[y0:y1, x0:x1, 0] * L.w
        dy[y0:y1, x0:x1] += k * s.flow[y0:y1, x0:x1, 1] * L.h

class Foliage:   # foliagesway 的 UV 模式
    kind = 'disp'
    def __init__(s, L, c, tex, combos):
        s.L = L; s.box = None
        if int(combos.get('MODE', 0)) != 0:
            print('  略過 foliagesway 頂點模式'); return
        s.speed = c.get('speeduv', 5.0); s.power = c.get('power', 1.0); s.phase = c.get('phase', 0.5)
        aspect = L.w / L.h * c.get('ratio', 0.3)
        d = c.get('scrolldirection', 0.0)
        s.dv = rot((1 / aspect, aspect), d)
        ns = c.get('scale', 0.05)
        noise = tex_rgba(tex[2] if len(tex) > 2 and tex[2] else 'util/noise')
        g = sample_wrap(np.ascontiguousarray(noise[..., 1]), L.U * ns, L.V * ns)
        px = L.U * math.cos(d) - L.V * math.sin(d); py = L.U * math.sin(d) + L.V * math.cos(d)
        s.ph = ((g * TAU + px * 10 + py * 5) * s.phase).astype(np.float32)
        m = L.mask(tex, 1)
        s.amp = (c.get('strength', 0.4) ** 2 * 0.005) * (m if m is not None else np.ones((L.h, L.w), np.float32))
        s.box = bbox(s.amp / max(s.amp.max(), 1e-9))
    def offset(s, t, dx, dy):
        if not s.box: return
        y0, y1, x0, x1 = s.box; L = s.L
        ph, amp = s.ph[y0:y1, x0:x1], s.amp[y0:y1, x0:x1]
        def sp(v):
            return np.sign(v) * np.abs(v) ** s.power
        a = s.speed * t
        sx = sum(sp(np.sin(ph + a * k)) for k in (1, -0.16161616, 0.0083333, -0.00019841))
        sy = sum(sp(np.sin(0.4 + ph + a * k)) for k in (-0.5, 0.041666666, -0.0013888889, 0.000024801587))
        dx[y0:y1, x0:x1] += s.dv[0] * sx * amp * L.w
        dy[y0:y1, x0:x1] += s.dv[1] * sy * amp * L.h

class Iris:
    kind = 'disp'
    def __init__(s, L, c, tex, combos):
        s.L = L
        s.scale = vec(c.get('scale', '1 1'), 2, 1.0); s.speed = c.get('speed', 1.0); s.rough = c.get('rough', 0.2)
        s.noise = c.get('noiseamount', 0.5); s.phase = c.get('phase', 0.0)
        m = L.mask(tex, 1)
        s.mask = m if m is not None else np.ones((L.h, L.w), np.float32)
        s.box = bbox(s.mask)
    def offset(s, t, dx, dy):
        if not s.box: return
        y0, y1, x0, x1 = s.box; L = s.L
        time = t * s.speed + s.phase; lo = math.floor(time)
        m2 = [math.sin(1.9 * (lo + k)) for k in (0, 1)]
        m4 = [math.sin(2.5 * (lo + a) + b) for a, b in ((0, 1), (0, 2), (1, 1), (1, 2))]
        st = (m2[0] + m4[0], m2[0] + m4[1]); en = (m2[1] + m4[2], m2[1] + m4[3])
        f = float(smoothstep(1 - s.rough, 1, math.cos((time - lo) * math.pi) * -0.5 + 0.5))
        da = [st[i] + (en[i] - st[i]) * f for i in range(2)]
        da[0] += math.sin(time) * s.noise; da[1] += math.cos(time) * s.noise
        m = s.mask[y0:y1, x0:x1]
        dx[y0:y1, x0:x1] += da[0] * s.scale[0] * 0.001 * m * L.w
        dy[y0:y1, x0:x1] += da[1] * s.scale[1] * 0.001 * m * L.h

class LifeFx:   # we_life.py 的呼吸、搖晃（加在最底下那層；那層要跟場景一樣大、沒變形）
    kind = 'disp'
    def __init__(s, L, life):
        if not L.identity: sys.exit(f'--life 的底圖 {L.name} 要跟場景一樣大、沒變形（{L.w}x{L.h}，場景 {W}x{H}）')
        s.life = life; s.box = (0, H, 0, W)
    def offset(s, t, dx, dy): s.life.offset(t, dx, dy)

class Flow:   # 這個要混四張，不能合成一張位移
    kind = 'color'
    def __init__(s, L, c, tex, combos):
        s.L = L; s.box = None
        s.speed = c.get('speed', 1.0); s.k = c.get('strength', 1.0) * 0.1; s.ps = c.get('phasescale', 2.0)
        if len(tex) < 2 or not tex[1]: return
        s.flow = L.flow(tex[1])
        s.amount = np.clip(np.linalg.norm(s.flow, axis=2), 0, 1)
        s.box = bbox(s.amount)
        ph = tex_rgba(tex[2] if len(tex) > 2 and tex[2] else 'effects/waterflowphase')[..., 0]
        s.phase = sample_wrap(np.ascontiguousarray(ph), L.U * s.ps, L.V * s.ps)
        s.pblend = np.clip((s.phase - 0.2) / 0.6, 0, 1); s.pblend = s.pblend * s.pblend * (3 - 2 * s.pblend)
    def apply(s, t, img):
        if not s.box: return
        y0, y1, x0, x1 = s.box; L = s.L
        c = [(t * s.speed) % 1, (t * s.speed + 0.5) % 1, (0.25 + t * s.speed) % 1, (0.75 + t * s.speed) % 1]
        b1, b2 = 2 * abs(c[0] - 0.5), 2 * abs(c[2] - 0.5)
        fx, fy = s.flow[y0:y1, x0:x1, 0] * s.k * L.w, s.flow[y0:y1, x0:x1, 1] * s.k * L.h
        gx, gy = L.xx[y0:y1, x0:x1], L.yy[y0:y1, x0:x1]
        def samp(ci):
            return cv2.remap(img, gx + fx * (ci - 0.5), gy + fy * (ci - 0.5), cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT)
        A = samp(c[0]) * (1 - b1) + samp(c[1]) * b1
        B = samp(c[2]) * (1 - b2) + samp(c[3]) * b2
        pb = s.pblend[y0:y1, x0:x1, None]; am = s.amount[y0:y1, x0:x1, None]
        f = A * (1 - pb) + B * pb
        img[y0:y1, x0:x1] = img[y0:y1, x0:x1] * (1 - am) + f * am

def blend_rgb(mode, a, b):
    """common_blending.h 的混合（a＝底、b＝上面），不含透明度"""
    if mode == 1: return np.minimum(a, b)
    if mode == 2: return a * b
    if mode == 4 or mode == 20: return np.maximum(a + b - 1, 0)
    if mode == 5: return np.minimum(a, b)
    if mode == 6 or mode == 10: return np.maximum(a, b)
    if mode == 7: return 1 - (1 - a) * (1 - b)
    if mode == 8: return np.where(b >= 1, 1.0, np.minimum(a / np.maximum(1 - b, 1e-4), 1))
    if mode == 9: return np.minimum(a + b, 1)
    if mode == 11: return np.where(a < 0.5, 2 * a * b, 1 - 2 * (1 - a) * (1 - b))
    if mode == 12: return np.where(b < 0.5, 2 * a * b + a * a * (1 - 2 * b), np.sqrt(np.maximum(a, 0)) * (2 * b - 1) + 2 * a * (1 - b))
    if mode == 13: return np.where(b < 0.5, 2 * a * b, 1 - 2 * (1 - a) * (1 - b))
    if mode == 18: return np.abs(a - b)
    if mode == 19: return a + b - 2 * a * b
    def burn(a, b): return np.where(b <= 0, 0.0, np.maximum(1 - (1 - a) / np.maximum(b, 1e-4), 0))
    def dodge(a, b): return np.where(b >= 1, 1.0, np.minimum(a / np.maximum(1 - b, 1e-4), 1))
    if mode == 3: return burn(a, b)
    if mode in (14, 17):
        v = np.where(b < 0.5, burn(a, 2 * b), dodge(a, 2 * (b - 0.5)))
        return v if mode == 14 else np.where(v < 0.5, 0.0, 1.0)
    if mode == 15: return np.where(b < 0.5, np.maximum(a + 2 * b - 1, 0), a + 2 * (b - 0.5))
    if mode == 16: return np.where(b < 0.5, np.minimum(a, 2 * b), np.maximum(a, 2 * (b - 0.5)))
    if mode == 21: return np.where(b >= 1, 1.0, np.minimum(a * a / np.maximum(1 - b, 1e-4), 1))
    if mode == 22: return np.where(a >= 1, 1.0, np.minimum(b * b / np.maximum(1 - a, 1e-4), 1))
    if mode == 23: return np.minimum(a, b) - np.maximum(a, b) + 1
    if mode == 24: return (a + b) / 2
    if mode == 25: return 1 - np.abs(1 - a - b)
    if mode == 30: return a.max(axis=-1, keepdims=True) * b
    if mode == 31: return a + b             # A+B*opacity：照 a+(混合-a)*透明度 的算法就是這個
    if mode == 32: return a + a * b
    if mode != 0: print('  混合模式', mode, '沒做，當一般')
    return b

class Pulse:
    kind = 'color'
    def __init__(s, L, c, tex, combos):
        s.speed = c.get('speed', 3.0); s.phase = c.get('phase', 0.0); s.amount = c.get('amount', 1.0)
        s.b = vec(c.get('bounds', '0 1'), 2); s.nspeed = c.get('noisespeed', 0.5); s.namount = c.get('noiseamount', 0.0)
        s.power = c.get('power', 1.0)
        s.t1 = np.array(vec(c.get('tintlow', '1 1 1'), 3, 1.0), np.float32); s.t2 = np.array(vec(c.get('tinthigh', '1 1 1'), 3, 1.0), np.float32)
        s.color = int(combos.get('PULSECOLOR', 1)); s.alpha = int(combos.get('PULSEALPHA', 0)); s.mode = int(combos.get('BLENDMODE', 9))
        s.noise = np.ascontiguousarray(tex_rgba(tex[1] if len(tex) > 1 and tex[1] else 'util/noise')[..., 0]) if s.namount else None
        s.mask = L.mask(tex, 2)
        s.box = bbox(s.mask) if s.mask is not None else (0, L.h, 0, L.w)
    def apply(s, t, img):
        if not s.box: return
        p = float(smoothstep(s.b[0], s.b[1], math.sin(t * s.speed + (s.phase - math.pi / 2)) * 0.5 + 0.5)) * s.amount
        if s.noise is not None:
            p += float(sample_wrap(s.noise, np.float32([[t * 0.08333333 * s.nspeed]]), np.float32([[t * 0.02777777 * s.nspeed]]))[0, 0]) * s.namount
        p = max(p, 0) ** s.power
        y0, y1, x0, x1 = s.box
        src = img[y0:y1, x0:x1]; out = src.copy()
        if s.color:
            A, B = src[..., :3] * s.t1, src[..., :3] * s.t2
            out[..., :3] = A + (blend_rgb(s.mode, A, B) - A) * p if s.mode not in (5, 10) else blend_rgb(s.mode, A, B)
        if s.alpha: out[..., 3] *= p
        if s.mask is not None:
            m = s.mask[y0:y1, x0:x1, None]; out = src + (out - src) * m
        out[..., :3] = np.maximum(out[..., :3], 0)
        img[y0:y1, x0:x1] = out

class Opacity:
    kind = 'color'
    def __init__(s, L, c, tex, combos):
        s.mask = L.mask(tex, 1); s.alpha = c.get('alpha', 1.0)
    def apply(s, t, img):
        if s.mask is not None: img[..., 3] *= s.mask
        if s.alpha != 1: img[..., 3] *= s.alpha

class Blur:
    kind = 'color'
    def __init__(s, L, c, tex, combos, texs):
        sc = vec(c.get('scale', '1 1'), 2, 1.0)
        k = {0: 2.3, 1: 1.3, 2: 0.6}[int(combos.get('KERNEL', 0))]
        s.sx, s.sy = sc[0] * k, sc[1] * k
        s.mask = L.mask(texs[1] if len(texs) > 1 else [], 2)
        s.keep_alpha = int(combos.get('BLURALPHA', 1)) == 0
    def apply(s, t, img):
        if max(s.sx, s.sy) < 0.3: return          # 比半個像素還小，看不出來
        b = cv2.GaussianBlur(img, (0, 0), sigmaX=max(s.sx, 0.01), sigmaY=max(s.sy, 0.01))
        if s.mask is not None: b = img + (b - img) * s.mask[..., None]
        if s.keep_alpha: b[..., 3] = img[..., 3]
        img[:] = b

class Rays:
    """godrays（從中心往外的光束）和 shine（往幾個方向拉的閃光）：
    縮小 → 亮的地方留下來（乘遮罩和雲的雜訊）→ 沿方向疊幾十次 → 模糊 → 加回原圖"""
    kind = 'color'
    def __init__(s, L, name, c, combos, texs):
        s.L, s.shine = L, name == 'shine'
        t0 = texs[0] if texs else []
        s.mask = L.mask(t0, 1)
        s.noise = int(combos.get('NOISE', 1))
        s.cloud = np.ascontiguousarray(tex_rgba(t0[2] if len(t0) > 2 and t0[2] else 'util/clouds_256')[..., 0]) if s.noise else None
        s.nspeed = c.get('noisespeed', 0.15); s.nscale = c.get('noisescale', 3.0); s.thr = c.get('raythreshold', 0.5)
        s.namount = c.get('noiseamount', 0.4); s.nsmooth = c.get('noisesmoothness', 0.2)
        s.color = np.array(vec(c.get('color', '1 1 1'), 3, 1.0), np.float32)
        s.length = c.get('raylength', 0.1 if s.shine else 0.5); s.intensity = c.get('rayintensity', 1.0)
        s.center = vec(c.get('center', '0.5 0.5'), 2, 0.5); s.caster = int(combos.get('CASTER', 0))
        s.direction = c.get('direction', math.pi if not s.shine else 0.0); s.speed = c.get('speed', 0.0)
        s.edges = int(combos.get('EDGES', 4))
        s.samples = {0: 4, 1: 8, 2: 15, 3: 30, 4: 50}[int(combos.get('SAMPLES', 1))] if s.shine else (30 if int(combos.get('SAMPLES', 0)) == 0 else 50)
        s.blur = vec(c.get('scale' if s.shine else 'blurscale', '1 1'), 2, 1.0)
        s.mode = int(combos.get('BLENDMODE', 9))
        f = max(1, math.ceil(max(L.w, L.h) / 1024))          # 光束都很糊，在一千像素左右算就好
        s.sw, s.sh = max(L.w // f, 8), max(L.h // f, 8)
        s.half = (L.w / 2) / s.sw                               # 原本在半解析度的模糊，換算到這裡
        yy, xx = np.mgrid[0:s.sh, 0:s.sw].astype(np.float32)
        s.u, s.v = (xx + 0.5) / s.sw, (yy + 0.5) / s.sh
        s.m = cv2.resize(s.mask, (s.sw, s.sh), interpolation=cv2.INTER_AREA) if s.mask is not None else None
    def apply(s, t, img):
        small = cv2.resize(img, (s.sw, s.sh), interpolation=cv2.INTER_AREA)
        a = small[..., 3]; rgb = small[..., :3] * a[..., None]
        keep = (rgb @ np.float32([0.11, 0.59, 0.3]) >= s.thr).astype(np.float32)
        if s.m is not None: keep = keep * s.m
        src = np.dstack([rgb * keep[..., None], keep])
        if s.noise:
            n1 = sample_wrap(s.cloud, (s.u + t * s.nspeed) * s.nscale, (s.v + t * s.nspeed) * s.nscale)
            n2 = sample_wrap(s.cloud, (-s.u * 0.633 + t * 0.5 * s.nspeed) * s.nscale, (s.v * 0.633 - t * 0.5 * s.nspeed) * s.nscale)
            ns = a + (a * n1 * n2 - a) * s.namount
            src[..., 3] *= ns if s.shine else smoothstep(0.5 - s.nsmooth, 0.5 + s.nsmooth, ns)
        src = np.ascontiguousarray(src, np.float32)
        acc = np.zeros_like(src)
        def gather(du, dv):        # 從 uv+方向*長度 一路取樣回 uv，越靠近自己權重越大
            n = s.samples
            for i in range(n):
                k = 1 - i / (n - 1)
                acc[:] += cv2.remap(src, (s.u + du * k) * s.sw - 0.5, (s.v + dv * k) * s.sh - 0.5,
                                    cv2.INTER_LINEAR, borderMode=cv2.BORDER_CONSTANT) * (i / (n - 1))
        if s.shine:
            base = rot((0, 0.5), t * s.speed); ratio = s.sw / s.sh
            dirs = {2: [0, math.pi], 3: [0, math.pi / 6, math.pi / 3], 4: [0, math.pi, math.pi / 2, -math.pi / 2],
                    5: [0, math.pi * 0.1, math.pi * 0.2, math.pi * 0.3, math.pi * 0.4]}[s.edges]
            for extra in dirs:
                d = rot(base, s.direction + extra); d = (d[0], d[1] * ratio)
                ln = math.hypot(*d) * s.length
                if ln < 1e-6: continue
                nd = (d[0] / math.hypot(*d), d[1] / math.hypot(*d))
                gather(nd[0] * ln, nd[1] * ln)
            k = 0.1 * 30 / s.samples
        else:
            if s.caster == 0:
                du, dv = (s.center[0] - s.u) * s.length, (s.center[1] - s.v) * s.length
            else:
                d = rot((0, -0.5), s.direction - math.pi); du, dv = d[0] * s.length, d[1] * s.length
            gather(du, dv)
            k = 0.1 if s.samples == 30 else 0.1 * 30 / 50
        rays = acc * (s.intensity * k)
        rays[..., :3] *= s.color; rays[..., 3] = np.clip(rays[..., 3], 0, 1)
        sg = 1.3 * s.half
        rays = cv2.GaussianBlur(rays, (0, 0), sigmaX=max(sg * s.blur[0], 0.01), sigmaY=max(sg * s.blur[1], 0.01))
        L = s.L
        rays = cv2.resize(rays, (L.w, L.h), interpolation=cv2.INTER_LINEAR)
        ra = rays[..., 3:4]
        if s.mode == 0:
            img[:] = rays
        else:
            img[..., :3] = img[..., :3] + (blend_rgb(s.mode, img[..., :3], rays[..., :3]) - img[..., :3]) * ra
            img[..., 3] = np.clip(img[..., 3] + ra[..., 0], 0, 1)

EFFECTS = {'waterripple': Ripple, 'waterwaves': Waves, 'shake': Shake, 'foliagesway': Foliage, 'iris': Iris,
           'waterflow': Flow, 'pulse': Pulse, 'opacity': Opacity}


# ---------- 圖層 ----------
def composite(dst, pm, mode, box=None):
    """dst（HxWx3）上面疊一張預乘過的 RGBA（box 範圍內）"""
    y0, y1, x0, x1 = box or (0, dst.shape[0], 0, dst.shape[1])
    d = dst[y0:y1, x0:x1]; a = pm[..., 3:4]
    if mode == 0:
        d *= 1 - a; d += pm[..., :3]
    else:
        c = pm[..., :3] / np.maximum(a, 1e-6)
        d += (blend_rgb(mode, d, c) - d) * a

class Layer:
    def __init__(s, obj):
        s.name = obj['name']
        model = jload(obj['image']); mat = jload(model['material'])
        tname = mat['passes'][0]['textures'][0]
        img, frames, _ = load_tex(tname)
        s.frames = frames
        s.img = img
        if frames:
            s.cum = np.cumsum([f[1] for f in frames]); s.period = float(s.cum[-1])
            src0 = frames[0][0]
        else:
            src0 = img
        s.h, s.w = src0.shape[:2]
        size = vec(obj.get('size'), 2, 0.0)
        if size[0] <= 0: size = [float(model.get('width', s.w)), float(model.get('height', s.h))]
        sc = vec(obj.get('scale'), 3, 1.0); ang = vec(obj.get('angles'), 3, 0.0); org = vec(obj.get('origin'))
        if PARALLAX and obj.get('parallaxDepth') is not None:
            dep = vec(obj.get('parallaxDepth'), 2, 0.0)
            org = [org[0] + (org[0] - W / 2) * dep[0] * PARALLAX, org[1] + (org[1] - H / 2) * dep[1] * PARALLAX, org[2]]
        s.alpha = num(obj.get('alpha'), 1.0); s.tint = np.array(vec(obj.get('color'), 3, 1.0), np.float32)
        s.mode = int(num(obj.get('colorBlendMode'), 0))
        SW, SH = size[0] * sc[0], size[1] * sc[1]
        fx = -1 if math.cos(ang[1]) < 0 else 1; fy = -1 if math.cos(ang[0]) < 0 else 1
        def to_canvas(px, py):          # 貼圖像素座標 → 畫面像素座標
            lx = ((px + 0.5) / s.w - 0.5) * SW * fx; ly = (0.5 - (py + 0.5) / s.h) * SH * fy
            wx, wy = rot((lx, ly), ang[2])
            return org[0] + wx - 0.5, H - (org[1] + wy) - 0.5
        pts = [to_canvas(*p) for p in ((0, 0), (s.w, 0), (0, s.h))]
        s.M = cv2.getAffineTransform(np.float32([(0, 0), (s.w, 0), (0, s.h)]), np.float32(pts))
        s.identity = (s.w, s.h) == (W, H) and np.allclose(s.M, [[1, 0, 0], [0, 1, 0]], atol=1e-3)
        cs = [to_canvas(*p) for p in ((-1, -1), (s.w + 1, -1), (-1, s.h + 1), (s.w + 1, s.h + 1))]
        x0 = max(int(math.floor(min(c[0] for c in cs))), 0); x1 = min(int(math.ceil(max(c[0] for c in cs))) + 1, W)
        y0 = max(int(math.floor(min(c[1] for c in cs))), 0); y1 = min(int(math.ceil(max(c[1] for c in cs))) + 1, H)
        s.box = (y0, y1, x0, x1) if x1 > x0 and y1 > y0 else None
        s._grid = None
        s.effects = []
        for e in obj.get('effects', []):
            if not visible(e.get('visible', True)): continue
            name = e['file'].split('/')[1]; km = keymap(name)
            c, combos, texs = {}, {}, []
            for p in e.get('passes', []) or []:
                for k, v in (p.get('constantshadervalues') or {}).items():
                    v = val(v)
                    c[km.get(k, k)] = float(v) if isinstance(v, (int, float)) else v
                combos.update(p.get('combos') or {})
                texs.append(p.get('textures') or [])
            try:
                if name in EFFECTS: fx_ = EFFECTS[name](s, c, texs[0] if texs else [], combos)
                elif name == 'blurprecise': fx_ = Blur(s, c, texs[0] if texs else [], combos, texs)
                elif name in ('godrays', 'shine'): fx_ = Rays(s, name, c, combos, texs)
                else:
                    print('  略過特效', s.name, name); continue
            except Exception as ex:   # 工坊的檔是別人做的：缺圖、欄位怪都略過這個特效
                print('  略過特效', s.name, name, ex); continue
            s.effects.append(fx_)
            print('  特效', s.name, name, {k: v for k, v in c.items() if not isinstance(v, dict)})
        s.static = not s.effects and not s.frames
        s.cache = None
        print('圖層', s.name, f'{s.w}x{s.h}', '原樣' if s.identity else '變形', '混合', s.mode, '靜態' if s.static else '會動',
              f'{len(frames)} 格 {s.period:.2f} 秒' if frames else '')

    # 格線、遮罩（照圖層貼圖大小）
    def grid(s):
        if s._grid is None:
            yy, xx = np.mgrid[0:s.h, 0:s.w].astype(np.float32)
            s._grid = (xx, yy, (xx + 0.5) / s.w, (yy + 0.5) / s.h)
        return s._grid
    xx = property(lambda s: s.grid()[0]); yy = property(lambda s: s.grid()[1])
    U = property(lambda s: s.grid()[2]); V = property(lambda s: s.grid()[3])

    def mask(s, tex, i, ch=0):
        name = tex[i] if len(tex) > i else None
        if not name or name.startswith('util/white'): return None
        return cv2.resize(np.ascontiguousarray(tex_rgba(name)[..., ch]), (s.w, s.h), interpolation=cv2.INTER_LINEAR)

    def flow(s, name):
        rg = cv2.resize(np.ascontiguousarray(tex_rgba(name)[..., :2]), (s.w, s.h), interpolation=cv2.INTER_LINEAR)
        return (rg - 0.498) * 2.0

    def source(s, t):
        if not s.frames: return s.img
        i = int(np.searchsorted(s.cum, t % s.period, side='right'))
        return s.frames[min(i, len(s.frames) - 1)][0].astype(np.float32) / 255

    def render(s, t):
        """回傳 (預乘 RGBA, 畫面上的範圍)"""
        if s.static and s.cache is not None: return s.cache
        img = s.source(t).copy() if s.effects else s.source(t)
        pending = []
        def flush():
            if not pending: return
            box = union([e.box for e in pending])
            if box:
                y0, y1, x0, x1 = box
                dx = np.zeros((s.h, s.w), np.float32); dy = np.zeros((s.h, s.w), np.float32)
                for e in pending: e.offset(t, dx, dy)
                img[y0:y1, x0:x1] = cv2.remap(img, s.xx[y0:y1, x0:x1] + dx[y0:y1, x0:x1], s.yy[y0:y1, x0:x1] + dy[y0:y1, x0:x1],
                                              cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT)
            pending.clear()
        for e in s.effects:
            if e.kind == 'disp': pending.append(e)
            else: flush(); e.apply(t, img)
        flush()
        a = np.clip(img[..., 3:4], 0, 1) * s.alpha
        pm = np.concatenate([np.clip(img[..., :3], 0, None) * s.tint * a, a], axis=2).astype(np.float32)
        if s.box is None: out = (None, None)
        elif s.identity: out = (pm, (0, H, 0, W))
        else:
            y0, y1, x0, x1 = s.box
            M = s.M.copy(); M[0, 2] -= x0; M[1, 2] -= y0
            interp = cv2.INTER_NEAREST if args.pixel else cv2.INTER_LINEAR
            out = (cv2.warpAffine(pm, M, (x1 - x0, y1 - y0), flags=interp, borderMode=cv2.BORDER_CONSTANT, borderValue=(0, 0, 0, 0)), s.box)
        if s.static: s.cache = out
        return out


# ---------- 粒子 ----------
SPRITE_CACHE_MB = 500
_spr_cache, _spr_bytes = {}, [0]

def gauss_sprite(n=64):
    r = np.hypot(*np.mgrid[-1:1:n * 1j, -1:1:n * 1j])
    a = np.clip(np.exp(-r * r * 4) - 0.02, 0, 1).astype(np.float32)
    return np.dstack([np.ones_like(a)] * 3 + [a])

def to_sprite(img, fmt):
    if img.dtype == np.uint8: img = img.astype(np.float32) / 255
    if fmt == 8: return np.dstack([img[..., 0]] * 3 + [img[..., 1]])
    if fmt == 9: return np.dstack([np.ones_like(img[..., 0])] * 3 + [img[..., 0]])
    return img

class PSys:
    def __init__(s, obj, seed, rel=None, child=None, parent=None):
        pd = jload(rel or obj['particle'])
        s.name = obj['name'] + (' / ' + Path(rel).stem if rel else '')
        if parent:     # 子系統從父系統（可能也是子系統）的變換接著算
            s.sx, s.sy, s.rz, s.ox, s.oy = parent.sx, parent.sy, parent.rz, parent.ox, parent.oy
        else:
            o = vec(obj.get('origin')); sc = vec(obj.get('scale'), 3, 1.0); ang = vec(obj.get('angles'))
            s.sx, s.sy, s.rz = sc[0], sc[1], ang[2]
            s.ox, s.oy = o[0], o[1]
        if child:      # 子系統：位置在父系統裡面，縮放、角度疊上去（父層不等比縮放＋子層旋轉時是近似）
            co = vec(child.get('origin')); cs = vec(child.get('scale'), 3, 1.0); ca = vec(child.get('angles'))
            dx, dy = rot((co[0] * s.sx, co[1] * s.sy), s.rz)
            s.ox += dx; s.oy += dy; s.sx *= cs[0]; s.sy *= cs[1]; s.rz += ca[2]
        s.sz = (abs(s.sx) + abs(s.sy)) / 2
        io = obj.get('instanceoverride') or {}
        m = jload(pd['material']); pas = m['passes'][0]
        s.add = pas.get('blending', 'translucent') == 'additive'
        if int((pas.get('combos') or {}).get('REFRACT', 0)) == 1:
            raise ValueError('折射粒子（扭曲背後的畫面）不畫')
        rends = pd.get('renderer') or [{'name': 'sprite'}]
        r0 = rends[0]
        s.trail = r0.get('name') == 'spritetrail'
        s.tlen, s.tmax, s.tmin = num(r0.get('length'), 0.05), num(r0.get('maxlength'), 10.0), num(r0.get('minlength'), 0.0)
        if r0.get('name') == 'rope':
            s.sprites, fmt = [gauss_sprite()], 0
        else:
            img, frames, fmt = load_tex(pas['textures'][0])
            s.sprites = [to_sprite(f[0], fmt) for f in frames] if frames else [to_sprite(img, fmt)]
        if s.sx < 0: s.sprites = [sp[:, ::-1].copy() for sp in s.sprites]
        s.ratio = s.sprites[0].shape[0] / s.sprites[0].shape[1]
        s.seq = pd.get('animationmode') != 'randomframe'; s.seqm = num(pd.get('sequencemultiplier'), 1.0)
        rng = np.random.default_rng(seed)
        ru = lambda lo, hi, size: lo + (hi - lo) * rng.random(size)   # 最小比最大大也可以
        ini = {i['name']: i for i in pd.get('initializer') or []}
        ops = {i['name']: i for i in pd.get('operator') or []}
        cnt, ratem = num(io.get('count'), 1.0), num(io.get('rate'), 1.0)
        lifem, speedm = num(io.get('lifetime'), 1.0), num(io.get('speed'), 1.0)
        lt = ini.get('lifetimerandom', {})
        lmin, lmax = num(lt.get('min'), 1.0) * lifem, num(lt.get('max'), 1.0) * lifem
        maxc = num(pd.get('maxcount'), 100) * cnt
        px, py, t0s = [], [], []
        ems = pd.get('emitter') or []
        rates = [num(em.get('rate'), 1e9) * ratem * cnt for em in ems]
        cap = maxc / max((lmin + lmax) / 2, 1e-3)        # 所有發射器一起不超過 maxcount 顆
        tot = sum(r for r in rates if r > 0)
        if tot > cap: rates = [r * cap / tot for r in rates]
        for em, rate in zip(ems, rates):
            if rate <= 0: continue
            n = int(math.ceil((args.dur + lmax + 1) * rate))
            t0s.append(-lmax - 1 + np.arange(n) / rate + ru(0, 1 / rate, n))
            eo = vec(em.get('origin')); dirs = vec(em.get('directions'), 3, 1.0)
            if em['name'] == 'boxrandom':
                dm = vec(em.get('distancemax'), 3, 0)
                ex, ey = ru(-dm[0], dm[0], n) * dirs[0], ru(-dm[1], dm[1], n) * dirs[1]
            else:
                dist = ru(num(em.get('distancemin'), 0), num(em.get('distancemax'), 256), n)
                th = ru(0, TAU, n)
                ex, ey = np.cos(th) * dist * dirs[0], np.sin(th) * dist * dirs[1]
            px.append(ex + eo[0]); py.append(ey + eo[1])
        if not t0s: t0s, px, py = [np.zeros(0)], [np.zeros(0)], [np.zeros(0)]   # 只有子系統的父系統
        s.t0 = np.concatenate(t0s); s.px = np.concatenate(px); s.py = np.concatenate(py); n = len(s.t0)
        s.life = ru(lmin, lmax, n)
        sr = ini.get('sizerandom', {})
        s.size = ru(num(sr.get('min'), 20), num(sr.get('max'), 20), n) * num(io.get('size'), 1.0)
        cr = ini.get('colorrandom', {})
        c0, c1 = np.array(vec(cr.get('min'), 3, 255)), np.array(vec(cr.get('max'), 3, 255))
        s.color = (c0 + (c1 - c0) * ru(0, 1, (n, 1))) / 255
        if io.get('colorn') is not None or io.get('color') is not None:   # 場景指定顏色：整個系統換成這個顏色
            cc = np.array(vec(io['colorn'], 3, 1.0)) if io.get('colorn') is not None else np.array(vec(io['color'], 3, 1.0))
            if io.get('colorn') is None and cc.max() > 1: cc = cc / 255
            s.color = np.tile(cc, (n, 1))
        ar = ini.get('alpharandom')
        s.alpha = (ru(num(ar.get('min'), 1), num(ar.get('max'), 1), n) if ar else np.ones(n)) * num(io.get('alpha'), 1.0)
        rr = ini.get('rotationrandom')
        if rr is not None:
            r0_, r1_ = vec(rr.get('min'), 3, 0)[2], vec(rr.get('max'), 3, TAU)[2]
            if 'min' not in rr and 'max' not in rr: r0_, r1_ = 0, TAU
            s.rot = ru(r0_, r1_, n)
        else:
            s.rot = np.zeros(n)
        avr = ini.get('angularvelocityrandom')
        s.av = ru(vec(avr.get('min'), 3, 0)[2], vec(avr.get('max'), 3, 0)[2], n) if avr else np.zeros(n)
        vr = ini.get('velocityrandom')
        vx = ru(vec(vr.get('min'))[0], vec(vr.get('max'))[0], n) if vr else np.zeros(n)
        vy = ru(vec(vr.get('min'))[1], vec(vr.get('max'))[1], n) if vr else np.zeros(n)
        tv = ini.get('turbulentvelocityrandom')
        if tv:
            sp = ru(num(tv.get('speedmin'), 100), num(tv.get('speedmax'), 250), n)
            angv = num(tv.get('offset'), 0) + ru(-1, 1, n) * num(tv.get('scale'), 1) * math.pi
            vx, vy = vx - np.sin(angv) * sp, vy + np.cos(angv) * sp
        s.vx, s.vy = vx * speedm, vy * speedm
        mv = ops.get('movement', {}); s.drag = num(mv.get('drag'), 0); g = vec(mv.get('gravity'))
        s.gx, s.gy = g[0], g[1]
        af = ops.get('alphafade')       # 沒有這個 operator＝不淡入淡出
        s.fin, s.fout = (num(af.get('fadeintime'), 0.5), num(af.get('fadeouttime'), 0.5)) if af is not None else (0.0, 1.0)
        oa = ops.get('oscillatealpha')
        s.oa = (num(oa.get('scalemin'), 0), num(oa.get('scalemax'), 1),
                ru(num(oa.get('frequencymin'), 0), num(oa.get('frequencymax'), 10), n), ru(0, TAU, n)) if oa else None
        op = ops.get('oscillateposition')
        if op:
            msk = vec(op.get('mask'), 3, 1.0); fmin = num(op.get('frequencymin'), 0)
            s.op = (ru(num(op.get('scalemin'), 0), num(op.get('scalemax'), 1), (n, 2)) * msk[:2],
                    ru(fmin, num(op.get('frequencymax'), fmin + 1), (n, 2)),
                    ru(0, TAU, (n, 2)))
        else:
            s.op = None
        tb = ops.get('turbulence')
        if tb:
            msk = vec(tb.get('mask'), 3, 1.0)
            w = ru(0.3, 1.0, (n, 2))
            s.tb = (ru(num(tb.get('speedmin'), 500), num(tb.get('speedmax'), 1000), (n, 1)) / w * 0.3 * msk[:2], w,
                    ru(0, TAU, (n, 2)))
        else:
            s.tb = None
        osz = ops.get('oscillatesize')
        if osz:
            fmin = num(osz.get('frequencymin'), 1)
            s.osz = (num(osz.get('scalemin'), 0.8), num(osz.get('scalemax'), 1.2),
                     ru(fmin, num(osz.get('frequencymax'), fmin), n), ru(0, TAU, n))
        else:
            s.osz = None
        def change(o, sv, ev):
            return (num(o.get('starttime'), 0), num(o.get('endtime'), 1), num(o.get('startvalue'), sv), num(o.get('endvalue'), ev)) if o else None
        s.szc = change(ops.get('sizechange'), 1, 0)
        s.alc = change(ops.get('alphachange'), 1, 0)
        cc_ = ops.get('colorchange')
        def c01(v):
            a = np.array(vec(v, 3, 1.0)); return a / 255 if a.max() > 1 else a
        s.cc = (num(cc_.get('starttime'), 0), num(cc_.get('endtime'), 1), c01(cc_.get('startvalue')),
                c01(cc_.get('endvalue'))) if cc_ else None
        s.frame = rng.integers(0, len(s.sprites), n)
        s.cr, s.sr = math.cos(s.rz), math.sin(s.rz)
        print(f'粒子 {s.name}: {n} 顆 life={lmin:.2f}-{lmax:.2f} {"加亮" if s.add else "蓋上"} 貼圖{len(s.sprites)}格'
              f'{" 拖尾" if s.trail else ""} 覆寫{ {k: v for k, v in io.items() if k != "id" and not isinstance(v, dict)} }')
        s.children = []
        for k, c in enumerate(pd.get('children') or []):
            if c.get('type') in (None, 'static'):
                try: s.children.append(PSys(obj, seed * 7 + k + 1, c['name'], c, s))
                except Exception as ex: print('  略過子粒子', c.get('name'), ex)
            else:
                print('  略過子粒子', c.get('name'), c.get('type'))
        if n == 0 and not s.children: raise ValueError('沒有發射器')

    def to_canvas(s, x, y):
        lx, ly = x * s.sx, y * s.sy
        return s.ox + lx * s.cr - ly * s.sr, H - (s.oy + lx * s.sr + ly * s.cr)

    def draw(s, t, add, over_rgb, over_a, scale):
        for c in s.children: c.draw(t, add, over_rgb, over_a, scale)
        age = t - s.t0
        alive = np.nonzero((age >= 0) & (age < s.life))[0]
        for i in alive:
            a_ = age[i]; u = a_ / s.life[i]
            if s.drag > 0: k = (1 - math.exp(-s.drag * a_)) / s.drag
            else: k = a_
            x = s.px[i] + s.vx[i] * k + 0.5 * s.gx * a_ * a_
            y = s.py[i] + s.vy[i] * k + 0.5 * s.gy * a_ * a_
            if s.op is not None:
                amp, f, ph = s.op[0][i], s.op[1][i], s.op[2][i]
                x += amp[0] * math.sin(f[0] * a_ + ph[0]); y += amp[1] * math.sin(f[1] * a_ + ph[1])
            if s.tb is not None:
                amp, w, ph = s.tb[0][i], s.tb[1][i], s.tb[2][i]
                x += amp[0] * (math.sin(w[0] * a_ + ph[0]) - math.sin(ph[0]))
                y += amp[1] * (math.sin(w[1] * a_ + ph[1]) - math.sin(ph[1]))
            alpha = s.alpha[i]
            if u < s.fin: alpha *= u / s.fin
            if u > s.fout: alpha *= (1 - u) / max(1 - s.fout, 1e-3)
            if s.oa is not None:
                lo, hi, f, ph = s.oa
                alpha *= lo + (hi - lo) * (0.5 + 0.5 * math.sin(f[i] * a_ + ph[i]))
            if s.alc is not None:
                st, et, sv, ev = s.alc; alpha *= sv + (ev - sv) * min(max((u - st) / max(et - st, 1e-3), 0), 1)
            size = s.size[i]
            if s.osz is not None:
                lo, hi, f, ph = s.osz; size *= lo + (hi - lo) * (0.5 + 0.5 * math.sin(f[i] * a_ + ph[i]))
            if s.szc is not None:
                st, et, sv, ev = s.szc; size *= sv + (ev - sv) * min(max((u - st) / max(et - st, 1e-3), 0), 1)
            col = s.color[i]
            if s.cc is not None:
                st, et, sv, ev = s.cc; col = col * (sv + (ev - sv) * min(max((u - st) / max(et - st, 1e-3), 0), 1))
            if alpha <= 0.003: continue
            X, Y = s.to_canvas(x, y); X *= scale; Y *= scale
            px = size * s.sz * scale
            if px < 1: continue
            nf = len(s.sprites)
            fi = s.frame[i] if not s.seq or nf == 1 else min(int((u * s.seqm) % 1 * nf), nf - 1)
            if s.trail:
                ev_ = math.exp(-s.drag * a_) if s.drag > 0 else 1.0
                lvx, lvy = s.vx[i] * ev_ + s.gx * a_, s.vy[i] * ev_ + s.gy * a_
                speed = math.hypot(lvx, lvy)
                ln = max(s.tmin, min(speed * s.tlen, s.tmax))
                cx, cy = lvx * s.sx, lvy * s.sy
                vxc, vyc = cx * s.cr - cy * s.sr, -(cx * s.sr + cy * s.cr)
                ang = math.degrees(math.atan2(-vyc, vxc)) - 90 if speed > 1e-6 else 0.0
                spr = s.sprite_trail(fi, px, px * ln * s.ratio, ang)
            else:
                r = s.rot[i] + s.av[i] * a_
                if s.sx < 0: r = -r
                spr = s.sprite(fi, px, math.degrees(s.rz) - math.degrees(r))
            s.blit(spr, X, Y, col, alpha, add, over_rgb, over_a)

    # 大小取到 2 像素、角度取到 2 度：快取鍵和實際畫的圖用同一個量化值，畫的順序不影響結果
    def sprite(s, f, px, deg):
        n = max(int(round(px / 2)) * 2, 2); h = max(int(round(n * s.ratio)), 2); d = round(deg / 2) * 2
        return s.cached((f, n, h, d), lambda: s.resized(f, n, h, d))

    def sprite_trail(s, f, w, h, deg):
        n = max(int(round(w / 2)) * 2, 2); m = max(int(round(h / 2)) * 2, 2); d = round(deg / 2) * 2
        return s.cached(('t', f, n, m, d), lambda: s.resized(f, n, m, d))

    def resized(s, f, w, h, d):
        src = s.sprites[f]
        return s.rotate(cv2.resize(src, (w, h), interpolation=cv2.INTER_AREA if w < src.shape[1] else cv2.INTER_LINEAR), d)

    def cached(s, key, make):
        """所有粒子系統共用一個快取，照位元組算上限（大顆的光束轉一下一張就上百 MB，照張數算會吃光記憶體）"""
        key = (id(s),) + key
        sp = _spr_cache.get(key)
        if sp is None:
            sp = make()
            if _spr_bytes[0] + sp.nbytes > SPRITE_CACHE_MB << 20: _spr_cache.clear(); _spr_bytes[0] = 0
            _spr_cache[key] = sp; _spr_bytes[0] += sp.nbytes
        return sp

    @staticmethod
    def rotate(sp, deg):
        if abs(deg) % 360 < 0.5: return sp
        h, w = sp.shape[:2]; m = int(math.ceil(math.hypot(w, h))) + 2
        M = cv2.getRotationMatrix2D((w / 2, h / 2), deg, 1)
        M[0, 2] += (m - w) / 2; M[1, 2] += (m - h) / 2
        return cv2.warpAffine(sp, M, (m, m), flags=cv2.INTER_LINEAR, borderValue=(0, 0, 0, 0))

    def blit(s, sp, X, Y, col, alpha, add, over_rgb, over_a):
        h, w = sp.shape[:2]; HH, WW = add.shape[:2]
        x0, y0 = int(round(X - w / 2)), int(round(Y - h / 2))
        ax0, ay0, ax1, ay1 = max(x0, 0), max(y0, 0), min(x0 + w, WW), min(y0 + h, HH)
        if ax0 >= ax1 or ay0 >= ay1: return
        p = sp[ay0 - y0:ay1 - y0, ax0 - x0:ax1 - x0]
        a = p[..., 3:4] * alpha; rgb = p[..., :3] * col
        if s.add:
            add[ay0:ay1, ax0:ax1] += rgb * a
        else:            # 蓋上去的粒子也會遮住先前畫的加亮粒子
            o = over_rgb[ay0:ay1, ax0:ax1]; oa = over_a[ay0:ay1, ax0:ax1]
            over_rgb[ay0:ay1, ax0:ax1] = rgb * a + o * (1 - a)
            over_a[ay0:ay1, ax0:ax1] = a + oa * (1 - a)
            add[ay0:ay1, ax0:ax1] *= 1 - a


# ---------- 照順序建圖層、粒子 ----------
LIFE = None
if args.life:
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from we_life import Life
    LIFE = Life(args.life, W, H)
    if abs((args.dur - args.fade) - LIFE.loop) > 1e-6: ap.error('人物動態的 loop 要等於 --dur 減 --fade')

items = []           # ('layer', Layer) 或 ('ps', [PSys…])（連續的粒子一起畫）
for k, o in enumerate(scene['objects']):
    if not visible(o.get('visible', True)): continue
    if o.get('image'):
        try:
            items.append(('layer', Layer(o)))
        except Exception as ex:
            print('略過圖層', o.get('name'), ex)
    elif o.get('particle'):
        if 'mouse' in o['name'].lower(): continue
        try:
            p = PSys(o, 1000 + k)
        except Exception as ex:
            print('略過粒子', o['name'], ex); continue
        if items and items[-1][0] == 'ps': items[-1][1].append(p)
        else: items.append(('ps', [p]))
    elif o.get('text'): print('略過文字', o['name'])
    elif o.get('sound'): pass
if LIFE:
    base = next(L for kind, L in items if kind == 'layer')
    base.effects.insert(0, LifeFx(base, LIFE)); base.static = False

# 最底下連續的靜態圖層先疊好
prefix = np.empty((H, W, 3), np.float32); prefix[:] = CLEAR
n_static = 0
for kind, it in items:
    if kind != 'layer' or not it.static: break
    pm, box = it.render(0)
    if pm is not None: composite(prefix, pm, it.mode, box)
    n_static += 1
print('靜態底圖', n_static, '層；之後', len(items) - n_static, '組要每格畫')


# ---------- 畫一張 ----------
def render(t):
    img = prefix.copy()
    for kind, it in items[n_static:]:
        if kind == 'layer':
            pm, box = it.render(t)
            if pm is not None: composite(img, pm, it.mode, box)
        else:
            h2, w2 = int(round(H * PS)), int(round(W * PS))
            add = np.zeros((h2, w2, 3), np.float32); orgb = np.zeros((h2, w2, 3), np.float32); oa = np.zeros((h2, w2, 1), np.float32)
            for sy in it: sy.draw(t, add, orgb, oa, PS)
            if PS != 1:
                up = lambda a: cv2.resize(a, (W, H), interpolation=cv2.INTER_LINEAR)
                oa, orgb, add = up(oa)[..., None], up(orgb), up(add)
            img *= 1 - oa; img += orgb + add
    if LIFE: img = LIFE.camera(t, img)
    return img

def to8(img): return (np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)

# 蓋滿輸出大小再切中間
if args.pixel:
    K = int(math.ceil(max(OW / W, OH / H) - 1e-9)); RW, RH = W * K, H * K
else:
    K = max(OW / W, OH / H); RW, RH = int(round(W * K)), int(round(H * K))
CX, CY = (RW - OW) // 2, (RH - OH) // 2
def fit(img8):
    if (RW, RH) != (W, H):
        interp = cv2.INTER_NEAREST if args.pixel else (cv2.INTER_AREA if RW < W else cv2.INTER_LANCZOS4)
        img8 = cv2.resize(img8, (RW, RH), interpolation=interp)
    return np.ascontiguousarray(img8[CY:CY + OH, CX:CX + OW])
print('輸出：', f'{W}x{H} → {RW}x{RH} → 切 {OW}x{OH}', '最近鄰' if args.pixel else '')

if args.preview is not None:
    png = Path(args.out).with_suffix('.png')
    Image.fromarray(fit(to8(render(args.preview)))).save(png)
    print('->', png); raise SystemExit

D, F, fps = args.dur, args.fade, args.fps
if not 0 <= F <= D / 2: ap.error('--fade 要在 0 到 --dur 的一半之間，頭尾才接得起來')
n_out = int(round((D - F) * fps))
if n_out < 1: ap.error('影片至少要一格')
# Mac: HEVC on the media engine. Elsewhere (the Windows app plays it in Chromium): H.264, which every
# build of Chromium decodes.
enc = (['-c:v', 'hevc_videotoolbox', '-q:v', '60', '-tag:v', 'hvc1'] if sys.platform == 'darwin'
       else ['-c:v', 'libx264', '-preset', 'medium', '-crf', '18', '-movflags', '+faststart'])
ff = subprocess.Popen(['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgb24',
                       '-s', f'{OW}x{OH}', '-r', str(fps), '-i', '-', '-an', *enc, '-pix_fmt', 'yuv420p', args.out], stdin=subprocess.PIPE)
for i in range(n_out):
    t = i / fps
    img = render(t)
    if t < F:   # 頭尾交叉淡化，接起來看不出縫
        a = t / F
        img = img * a + render(t + D - F) * (1 - a)
    ff.stdin.write(fit(to8(img)).tobytes())
    if i % 60 == 0: print(f'{i}/{n_out}', flush=True)
ff.stdin.close()
if ff.wait() != 0: sys.exit(f'ffmpeg 失敗（{ff.returncode}），{args.out} 不完整')
print('->', args.out)
