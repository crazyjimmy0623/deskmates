"""拆 Wallpaper Engine 的 scene.pkg：python3 we_pkg.py scene.pkg 輸出資料夾 [只列出]"""
import struct, sys
from pathlib import Path
src, dst = Path(sys.argv[1]), Path(sys.argv[2])
listonly = len(sys.argv) > 3
data = src.read_bytes()
p = 0
def u32():
    global p
    v = struct.unpack_from("<I", data, p)[0]; p += 4; return v
def s():
    global p
    n = u32(); v = data[p:p + n].decode("utf-8", "replace"); p += n; return v
magic = s(); count = u32()
entries = [(s(), u32(), u32()) for _ in range(count)]
base = p
root = dst.resolve()
print(magic, count, "files")
for name, off, size in entries:
    print(f"{size:>10}  {name}")
    if not listonly:
        if base + off + size > len(data):
            sys.exit(f"pkg is cut short: {name}")
        out = (dst / name).resolve()
        if root not in out.parents:   # 工坊的檔是別人做的：名字帶 .. 或絕對路徑的不寫
            sys.exit(f"bad path in pkg: {name}")
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_bytes(data[base + off: base + off + size])
