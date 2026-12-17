"""Generate a blank RGBA Aseprite timeline using the same action names as the editor."""
import re
from pathlib import Path
from struct import pack

root = Path(__file__).resolve().parents[1]
source = (root / 'src/shared/sprites.js').read_text(encoding='utf8')
poses = re.findall(r"'(\w+)'", re.search(r'const MOTIONS = \[(.*?)\]', source).group(1))

def string(s):
    return pack('<H', len(s)) + s.encode('ascii')

def chunk(key, data):
    return pack('<IH', len(data)+6, key) + data

layer = chunk(0x2004, pack('<6HB3x', 3, 0, 0, 0, 0, 0, 255) + string('Deskmates'))
tags = chunk(0x2018, pack('<H8x', len(poses)) + b''.join(
    pack('<HHB8x4x', i*2, i*2+1, 0) + string(pose) for i, pose in enumerate(poses)))
frames = bytearray()
for i in range(len(poses)*2):
    chunks = layer + tags if i == 0 else b''
    n = 2 if i == 0 else 0
    frames.extend(pack('<IHHH2xI', 16+len(chunks), 0xf1fa, n, 120, n) + chunks)
header = pack('<I5HIH10xHBB', 128+len(frames), 0xa5e0, len(poses)*2, 48, 44, 32, 1, 120, 0, 1, 1)
(root / 'src/creator/Deskmates.aseprite').write_bytes(header.ljust(128, b'\0') + frames)
