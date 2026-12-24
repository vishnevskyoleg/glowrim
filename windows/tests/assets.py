"""Optional Pillow check of the exact PNG palettes, icon and linked PE payload."""
from pathlib import Path
import re
import sys
from PIL import Image


def check(build, exe=None):
    rc = (build / 'pieces.rc').read_text(encoding='utf8')
    files = re.findall(r'^(\d+) RCDATA "([^"]+)"', rc, re.MULTILINE)
    if [int(key) for key, _ in files] != list(range(101, 109)):
        raise ValueError("Incomplete RC resource list")
    exe = exe or build / "Glowrim.exe"
    data = exe.read_bytes() if exe.exists() else None
    if data is not None and data.count(b"PerMonitorV2</dpiAwareness>") != 1:
        raise ValueError("The EXE must carry exactly one DPI manifest")
    for _, name in files:
        path = Path(name)
        if data is not None and path.read_bytes() not in data:
            raise ValueError(f"Missing embedded data: {path.name}")
        with Image.open(path) as image:
            rgba = image.convert('RGBA')
            if name.endswith(('-lights.png', '-glow.png')):
                if any(max(r, g, b) > a for r, g, b, a in rgba.getdata()):
                    raise ValueError(f"Non-premultiplied palette: {path.name}")
            if name.endswith('-base.png') and rgba.getextrema()[3] != (0, 255):
                raise ValueError(f"Unexpected branch alpha: {path.name}")
            if name.endswith('-shadow.png'):
                for channel in rgba.getextrema()[:2]:
                    if channel[0] == channel[1]:
                        raise ValueError(f"Empty shadow channel: {path.name}")
    with Image.open(build / 'Glowrim.ico') as ico:
        for side in [32, 64, 128, 256]:
            ico.ico.getimage((side, side)).load()
            if (side, side) not in ico.ico.sizes():
                raise ValueError(f"Missing icon: {side}px")
    print("OK: eight PNG layers, four icon sizes" + (", embedded PNGs" if data else ""))


if __name__ == "__main__":
    check(Path(sys.argv[1]), Path(sys.argv[2]) if len(sys.argv) > 2 else None)
