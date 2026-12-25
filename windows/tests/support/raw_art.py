"""Unpacks the artwork for tests without WIC. python3 raw_art.py <resources.rc> <output folder>

Writes <id>.bgra: two little-endian int32 (width, height), then straight BGRA rows, as stored in the PNG.
"""
from pathlib import Path
import re
import struct
import sys
import numpy as np
from PIL import Image

rc, out = Path(sys.argv[1]).read_text(encoding="utf8"), Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)
for key, name in re.findall(r'^(\d+) RCDATA "([^"]+\.png)"', rc, re.M):
    a = np.asarray(Image.open(name).convert("RGBA"))[..., [2, 1, 0, 3]]
    (out / f"{key}.bgra").write_bytes(struct.pack("<ii", a.shape[1], a.shape[0]) + a.tobytes())
