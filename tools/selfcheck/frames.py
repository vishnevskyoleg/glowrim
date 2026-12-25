#!/usr/bin/env python3
"""Фон под кадры из frames.sh и замеры просветов вдоль края.
python3 tools/selfcheck/frames.py <папка с PNG> <папка для JPG>"""
import sys
from pathlib import Path
import numpy as np
from PIL import Image

src, out = Path(sys.argv[1]), Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)

def backdrop(w, h, light):
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    t = (x / w * 0.4 + y / h * 0.6)[..., None]
    a, b = ((238, 241, 246), (205, 214, 226)) if light else ((24, 30, 48), (44, 38, 58))
    return Image.fromarray((np.array(a) * (1 - t) + np.array(b) * t).astype(np.uint8)).convert("RGBA")

for f in sorted(src.glob("*.png")):
    im = Image.open(f).convert("RGBA")
    bg = backdrop(*im.size, "_light" in f.stem)
    bg.alpha_composite(im)
    bg.convert("RGB").save(out / (f.stem + ".jpg"), quality=92)
