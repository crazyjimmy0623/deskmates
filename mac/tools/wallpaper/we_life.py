"""給靜態人物加「動態」：呼吸（上半身以屁股/地面為支點微微撐高）、頭和頭髮左右晃、鏡頭慢慢飄和推近拉遠。
週期都要整除循環長度，頭尾才接得起來。
設定（JSON）：
{"loop": 20,
 "camera": {"zoom": 0.01, "pan": [16, 8]},                 # 推近拉遠幅度、左右/上下飄幾個像素（4K）
 "bodies": [{"c": [cx, cy], "r": [rx, ry],                  # 人物大概在哪（橢圓，裡面整塊動、外面漸弱）
             "top": 頭頂y, "anchor": 支點y,                  # 支點不動、越往上動越多
             "breath": 7, "breathT": 4, "sway": 4, "swayT": 10, "phase": 0}],
 "hold": [{"c": [x, y], "r": [rx, ry]}]}                    # 不准動的地方（例如插在地上的劍）
"""
import json, math
import numpy as np, cv2

TAU = math.tau


def _ellipse(xx, yy, c, r, a=0.6, b=1.3):
    d = np.sqrt(((xx - c[0]) / r[0]) ** 2 + ((yy - c[1]) / r[1]) ** 2)
    s = np.clip((d - a) / (b - a), 0, 1)
    return (1 - s * s * (3 - 2 * s)).astype(np.float32)


class Life:
    def __init__(s, cfg, W, H):
        if isinstance(cfg, str): cfg = json.load(open(cfg, encoding='utf-8'))
        s.W, s.H, s.loop = W, H, float(cfg['loop'])
        yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
        hold = np.ones((H, W), np.float32)
        for h in cfg.get('hold', []): hold *= 1 - _ellipse(xx, yy, h['c'], h['r'], 0.5, 1.4)
        s.bodies = []
        for b in cfg.get('bodies', []):
            for k in ('breathT', 'swayT'):
                n = s.loop / b.get(k, 4 if k == 'breathT' else 10)
                assert abs(n - round(n)) < 1e-6, f'{k} 要整除 loop'
            m = _ellipse(xx, yy, b['c'], b['r']) * hold
            h = np.clip((b['anchor'] - yy) / (b['anchor'] - b['top']), -0.2, 1.2)
            s.bodies.append((b, (h * m).astype(np.float32), (np.sign(h) * h * h * m).astype(np.float32)))
        cam = cfg.get('camera')
        s.cam = (cam['zoom'], cam['pan']) if cam else None

    def offset(s, t, dx, dy):
        """加到 remap 的位移：dy 正＝內容往上"""
        for b, fy, fx in s.bodies:
            ph = b.get('phase', 0)
            if b.get('breath'):
                dy += np.float32(b['breath'] * 0.5 * (1 - math.cos(TAU * t / b.get('breathT', 4) + ph))) * fy
            if b.get('sway'):
                dx += np.float32(b['sway'] * math.sin(TAU * t / b.get('swayT', 10) + ph * 0.7)) * fx

    def camera(s, t, img):
        if not s.cam: return img
        za, (px, py) = s.cam
        z = 1 + 2 * za + za * math.sin(TAU * t / s.loop)            # 最小 1+za：邊留 W*za/2，飄的幅度要比這小
        ox, oy = px * math.sin(TAU * t / s.loop + 1.3), py * math.sin(TAU * t / s.loop * 2 + 0.4)
        cx, cy = s.W / 2, s.H / 2
        M = np.float32([[1 / z, 0, cx * (1 - 1 / z) - ox], [0, 1 / z, cy * (1 - 1 / z) - oy]])
        return cv2.warpAffine(img, M, (s.W, s.H), flags=cv2.INTER_LINEAR | cv2.WARP_INVERSE_MAP,
                              borderMode=cv2.BORDER_REFLECT)
