#!/usr/bin/env python3
"""Возвращает стекло лампам, у которых его срезала clean_matte.py, и стирает оторванные крошки.
Без стекла от лампы оставалась светлая дужка, висящая под хвоей. Стекло берется с целой лампы той же картинки,
патрон и иголки остаются сверху. Меняет *-base.png и по новому силуэту *-shadow.png. Размеры, огни и отсвет прежние.
Запускать после clean_matte.py: python3 tools/restore_bulbs.py"""
import sys
from pathlib import Path
import numpy as np
from PIL import Image
sys.path.insert(0, str(Path(__file__).resolve().parent))
from prepare_assets import blur, u8, pt
from clean_matte import RES, save_same_palette

PAD = 76                                                          # shadowPad, одинаков у всех деталей
# деталь: целая лампа (x, y, радиус), поломанные лампы (x, y, радиус)
BULBS = {
    "sprucecluster-s0": ((264.5, 137.5, 7.4), [(303.3, 197.2, 8.0)]),
    "sprucecluster-s1": ((345.5, 125.0, 7.0), [(337.2, 210.7, 7.5)]),
    "sprucecluster-end": ((576.8, 168.6, 11.6), [
        (192.3, 221.2, 12.2), (399.5, 219.2, 12.0), (550.0, 228.4, 12.8), (759.7, 214.0, 12.7),
        (808.5, 206.0, 14.3), (470.2, 42.7, 14.3), (531.2, 70.7, 12.7), (620.3, 43.9, 14.2)]),
    "sprucecluster-corner": ((339.0, 110.6, 8.2), [
        (350.5, 246.4, 10.0), (311.5, 235.2, 9.3), (422.0, 207.5, 9.8), (60.8, 321.2, 11.0), (81.2, 400.3, 10.8)]),
}
# оторванные от ветки крошки: x, y, радиус
CRUMBS = {
    "whitesnow-s0": [(373, 205.5, 7), (431.5, 215.7, 6), (439.5, 212.8, 6.5), (446.8, 207.3, 6), (428.2, 221.5, 3)],
    "whitesnow-end": [(434.2, 221.5, 6)],
}


def shrink(m, n):
    for _ in range(n):
        p = np.pad(m, 1, constant_values=True)
        m = p[1:-1, 1:-1] & p[:-2, 1:-1] & p[2:, 1:-1] & p[1:-1, :-2] & p[1:-1, 2:]
    return m


def sample(a, x, y):
    x0, y0 = np.floor(x).astype(int), np.floor(y).astype(int)
    fx, fy = (x - x0)[..., None], (y - y0)[..., None]
    return (a[y0, x0] * (1 - fx) * (1 - fy) + a[y0, x0 + 1] * fx * (1 - fy)
            + a[y0 + 1, x0] * (1 - fx) * fy + a[y0 + 1, x0 + 1] * fx * fy)


def bulb(im, src, dst):
    """Стекло кладется под то, что уцелело: каемка среза (2 px) уходит, кольцо и патрон остаются."""
    x, y, r = dst
    h, w = im.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w].astype(float)
    dist = np.hypot(xx - x, yy - y)
    near = dist < r + 3
    k = (src[2] + 0.6) / (r + 0.6)
    glass = np.zeros_like(im)
    glass[near] = sample(im, src[0] + (xx[near] - x) * k, src[1] + (yy[near] - y) * k)
    disc = np.clip(r + 0.6 - dist, 0, 1)
    keep = blur(shrink(im[..., 3] > 215, 2).astype(float), 0.6)
    keep = np.where(near, keep, 1.0)
    top = im[..., 3] / 255 * np.where(disc > 0, keep, 1.0)
    under = disc * (1 - top)
    a = top + under
    rgb = (im[..., :3] * top[..., None] + glass[..., :3] * under[..., None]) / np.maximum(a, 1e-6)[..., None]
    out = im.copy()
    hit = disc > 0
    out[hit] = np.concatenate([rgb, a[..., None] * 255], -1)[hit]
    return out


def main():
    for name in sorted(set(BULBS) | set(CRUMBS)):
        f = RES / f"{name}-base.png"
        old = np.asarray(Image.open(f).convert("RGBA")).copy()
        im = old.astype(float)
        src, broken = BULBS.get(name, (None, []))
        for b in broken:
            im = bulb(im, src, b)
        yy, xx = np.mgrid[0:im.shape[0], 0:im.shape[1]]
        for x, y, r in CRUMBS.get(name, []):
            im[..., 3] *= np.clip(np.hypot(xx - x, yy - y) - r, 0, 1)
        new = np.clip(im + 0.5, 0, 255).astype(np.uint8)
        im = save_same_palette(f, old, new)
        sil = np.pad(im[..., 3] / 255.0, PAD)
        sh = np.stack([np.clip(blur(sil, pt(2.0)), 0, 1), np.clip(blur(sil, pt(12.0)) * 1.05, 0, 1),
                       np.zeros_like(sil)], -1)
        h, w = sil.shape
        Image.fromarray(u8(sh)).resize((w // 2, h // 2), Image.LANCZOS).save(RES / f"{name}-shadow.png", optimize=True)
        print(f"{name}: ламп {len(broken)}, крошек {len(CRUMBS.get(name, []))}")


if __name__ == "__main__":
    main()
