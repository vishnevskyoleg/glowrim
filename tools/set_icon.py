#!/usr/bin/env python3
"""Заменить значок приложения одним файлом: python3 tools/set_icon.py <картинка.png> (лучше 1024×1024).
Пишет Sources/Warmwire/Resources/AppIcon.icns (его берёт build.sh)."""
import subprocess, sys, tempfile
from pathlib import Path
from PIL import Image
src = Image.open(sys.argv[1]).convert("RGBA")
side = min(src.size); src = src.crop(((src.width - side) // 2, (src.height - side) // 2, (src.width + side) // 2, (src.height + side) // 2))
out = Path(__file__).resolve().parent.parent / "Sources" / "Warmwire" / "Resources" / "AppIcon.icns"
with tempfile.TemporaryDirectory() as td:
    iset = Path(td) / "AppIcon.iconset"; iset.mkdir()
    for s in (16, 32, 128, 256, 512):
        src.resize((s, s), Image.LANCZOS).save(iset / f"icon_{s}x{s}.png")
        src.resize((s * 2, s * 2), Image.LANCZOS).save(iset / f"icon_{s}x{s}@2x.png")
    subprocess.run(["iconutil", "-c", "icns", str(iset), "-o", str(out)], check=True)
print("значок:", out)
