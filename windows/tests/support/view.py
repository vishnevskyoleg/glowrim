"""Shows a frame on a plain background. python3 view.py <frame.bgra> <out.png> [r g b]"""
import struct
import sys
import numpy as np
from PIL import Image

data = open(sys.argv[1], "rb").read()
w, h = struct.unpack("<ii", data[:8])
f = np.frombuffer(data, np.uint8, offset=8).reshape(h, w, 4).astype(float)
ground = np.array([float(v) for v in sys.argv[3:6]] or [30, 34, 48])
Image.fromarray(np.clip(f[..., 2::-1] + ground * (1 - f[..., 3:] / 255), 0, 255).astype(np.uint8)).save(sys.argv[2])
