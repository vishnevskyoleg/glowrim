"""Независимый расчет кадра из тех же PNG, без Direct2D. Нужны numpy и Pillow.

python3 windows/tests/frames.py <папка сборки> <файл кадров> [картинка для просмотра]
Кадр 0 с ровным светом, дальше 40 кадров мерцания, BGRA с умноженной альфой.
"""
import math
import re
import sys
from pathlib import Path
import numpy as np
from PIL import Image

build = Path(sys.argv[1])
head = (build / "pieces.hpp").read_text(encoding="utf8")
scene = (Path(__file__).resolve().parents[1] / "scene.hpp").read_text(encoding="utf8")
W, H = map(int, re.search(r"width = (\d+), height = (\d+)", scene).groups())
S = 0.4
files = dict(re.findall(r'^(\d+) RCDATA "([^"]+)"', (build / "pieces.rc").read_text(encoding="utf8"), re.M))


def load(key):
    return np.asarray(Image.open(files[str(key)]).convert("RGBA"), dtype=np.float32) / 255


class Canvas:
    def __init__(self):
        self.a = np.zeros((H, W, 4), np.float32)

    def draw(self, image, x, y, w, h, strength=1.0):
        # Билинейная выборка в центре пикселя, как DrawBitmap с режимом LINEAR.
        ih, iw = image.shape[:2]
        x0, y0 = max(0, math.floor(x * S)), max(0, math.floor(y * S))
        x1, y1 = min(W, math.ceil((x + w) * S)), min(H, math.ceil((y + h) * S))
        if x0 >= x1 or y0 >= y1:
            return
        px = ((np.arange(x0, x1) + .5) / S - x) * iw / w
        py = ((np.arange(y0, y1) + .5) / S - y) * ih / h
        inside = ((py >= 0) & (py <= ih))[:, None] & ((px >= 0) & (px <= iw))[None]
        ux, uy = np.clip(px - .5, 0, iw - 1), np.clip(py - .5, 0, ih - 1)
        ix, iy = np.minimum(ux.astype(int), iw - 2), np.minimum(uy.astype(int), ih - 2)
        fx, fy = (ux - ix)[None, :, None], (uy - iy)[:, None, None]
        g = lambda dy, dx: image[np.ix_(iy + dy, ix + dx)]
        src = (g(0, 0) * (1 - fx) + g(0, 1) * fx) * (1 - fy) + (g(1, 0) * (1 - fx) + g(1, 1) * fx) * fy
        src = src * strength * inside[..., None]
        part = self.a[y0:y1, x0:x1]
        part[:] = src + part * (1 - src[..., 3:])


def pieces():
    for name in ("corner", "strip"):
        res, left, w, h, glow, shadow = map(int, re.search(r"Piece %s\{(\d+), (-?\d+), (\d+), (\d+), (\d+), (\d+)" % name, head).groups())
        block = re.search(r"%sBulbs\[\] = \{(.*?)\n\};" % name, head, re.S).group(1)
        bulbs = [list(map(int, re.findall(r"-?\d+", line))) for line in block.strip().splitlines()]
        base, atlas, halo, shade = (load(res + i) for i in range(4))
        base = np.concatenate([base[..., :3] * base[..., 3:], base[..., 3:]], 2)
        zero = np.zeros_like(shade)
        contact, wide = zero.copy(), zero.copy()
        contact[..., 3], wide[..., 3] = shade[..., 0], shade[..., 1]
        yield name, dict(left=left, w=w, h=h, glow=glow, shadow=shadow, bulbs=bulbs, base=base, atlas=atlas,
                         halo=halo, contact=contact, wide=wide)


P = dict(pieces())


def light(t, family):
    if t is None:
        return 1.0
    p = family * 2.4
    return .7 + .2 * math.sin(t * 2.3 + p) + .1 * math.sin(t * 4.1 + p * 2)


def frame(t):
    c = Canvas()
    for p, family in ((P["strip"], 2), (P["corner"], 0)):
        for image, pad, dx, dy, k in ((p["halo"], p["glow"], 0, 0, light(t, family)),
                                      (p["wide"], p["shadow"], 6, 18, .2), (p["contact"], p["shadow"], 2, 6, .4)):
            c.draw(image, p["left"] - pad + dx, dy - pad, p["w"] + 2 * pad, p["h"] + 2 * pad, k)
    for p in (P["strip"], P["corner"]):
        c.draw(p["base"], p["left"], 0, p["w"], p["h"])
    for core in (False, True):
        for p in (P["strip"], P["corner"]):
            for x, y, dx, dy, family, *r in p["bulbs"]:
                sx, sy, sw, sh = r[4:] if core else r[:4]
                l = light(t, family + (2 if p["left"] else 0))
                c.draw(p["atlas"][sy:sy + sh, sx:sx + sw], p["left"] + x + (dx if core else 0), y + (dy if core else 0),
                       sw, sh, l * l if core else l ** .85)
    return np.clip(np.rint(c.a * 255), 0, 255).astype(np.uint8)


if __name__ == "__main__":
    frames = [frame(None)] + [frame(i / 15) for i in range(40)]
    for f in frames:
        assert (f[..., :3].max(2).astype(int) <= f[..., 3].astype(int) + 1).all(), "цвет больше альфы"
    with open(sys.argv[2], "wb") as out:
        for f in frames:
            out.write(f[..., [2, 1, 0, 3]].tobytes())
    a = frames[0][..., 3]
    print("размер", W, H, "прозрачных", int((a == 0).sum()), "плотных", int((a >= 252).sum()),
          "край справа", int(a[:, -1].max()), "край снизу", int(a[-1].max()))
    if len(sys.argv) > 3:
        tiles = []
        for g in ((255,) * 3, (0,) * 3, (24, 56, 144)):
            f = frames[0].astype(float)
            tiles.append(np.clip(f[..., :3] + np.array(g) * (1 - f[..., 3:] / 255), 0, 255).astype(np.uint8))
        Image.fromarray(np.concatenate(tiles)).save(sys.argv[3])
