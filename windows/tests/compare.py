"""Compares Direct2D frames with the independent numpy frames and saves pictures.

python3 windows/tests/compare.py <expected.bin> <direct2d.bin> <output folder>
Both files come from tests/frames.py and tests/snapshot.cpp. Needs numpy and Pillow.
The limits are wide on purpose: they catch a missing layer, a wrong place or wrong alpha,
not a rounding difference between two samplers.
"""
import sys
from pathlib import Path
import numpy as np
from PIL import Image

W, H, FRAMES = 512, 224, 41
MEAN, SHARE = 2.0, 2.0  # average difference of 255 levels; percent of pixels off by more than 24


def read(name):
    data = np.fromfile(name, np.uint8)
    if data.size != FRAMES * H * W * 4:
        raise SystemExit(f"{name}: {data.size} bytes, expected {FRAMES * H * W * 4}")
    return data.reshape(FRAMES, H, W, 4)


def over(frame, color):
    f = frame.astype(float)
    rgb = f[..., 2::-1] + np.array(color) * (1 - f[..., 3:] / 255)
    return np.clip(np.rint(rgb), 0, 255).astype(np.uint8)


want, got = read(sys.argv[1]), read(sys.argv[2])
out = Path(sys.argv[3])
out.mkdir(parents=True, exist_ok=True)
grounds = ((255, 255, 255), (0, 0, 0), (24, 56, 144))
Image.fromarray(np.concatenate([over(got[0], g) for g in grounds])).save(out / "branch-steady.png")
Image.fromarray(np.concatenate([over(got[i], (0, 0, 0)) for i in (1, 11, 21)])).save(out / "branch-twinkle.png")

errors = []
if (got[..., :3].max(3) > got[..., 3]).any():
    errors.append("color above alpha")
diff = np.abs(want.astype(int) - got.astype(int))
Image.fromarray(np.clip(diff[0].max(2) * 4, 0, 255).astype(np.uint8)).save(out / "difference-x4.png")
mean = diff.mean((1, 2, 3)).max()
share = ((diff.max(3) > 24).mean((1, 2)) * 100).max()
if mean > MEAN or share > SHARE:
    errors.append("Direct2D differs from the independent frame")
edge = max(int(got[..., -1, 3].max()), int(got[:, -1, :, 3].max()))
if edge > 26:
    errors.append("visible right or bottom edge")
if not (got[0] != got[1:]).any((1, 2, 3)).all():
    errors.append("a twinkle frame equals the steady one")
alpha = got[0, ..., 3]
print(f"Worst frame: mean difference {mean:.3f} of 255, pixels off by more than 24: {share:.3f}%")
print(f"Steady frame: transparent {int((alpha == 0).sum())}, dense {int((alpha >= 252).sum())}, edge alpha {edge}")
if errors:
    raise SystemExit("FAILED: " + "; ".join(errors))
print("OK: Direct2D frames match")
