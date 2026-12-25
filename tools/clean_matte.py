#!/usr/bin/env python3
"""Убирает из готовых деталей темные пятна, которые остались от вырезания фона.
Ореол лампы на синем фоне исходника принимался за материал и становился непрозрачным темно-лиловым пятном:
на темном экране его почти не видно, на светлом это черные «шары» под веткой.
Правит только альфу *-base.png и пересчитывает *-shadow.png по новому силуэту. Размеры, огни и отсвет прежние.
Пятно: гладкая темная область без зелени и охры, связанная с прозрачным фоном снаружи. Щели внутри хвои не трогает.
python3 tools/clean_matte.py [--check]   --check: только посчитать, выход 1, если пятна есть."""
import json, sys
from pathlib import Path
import numpy as np
from PIL import Image
sys.path.insert(0, str(Path(__file__).resolve().parent))
from prepare_assets import blur, u8, pt

RES = Path(__file__).resolve().parent.parent / "Sources" / "Warmwire" / "Resources"


def grow(m, n=1):
    for _ in range(n):
        p = np.pad(m, 1)
        m = p[1:-1, 1:-1] | p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:]
    return m


def flood(seed, allowed, limit=400):
    cur = seed & allowed
    for _ in range(limit):
        nxt = grow(cur) & allowed
        if nxt.sum() == cur.sum():
            break
        cur = nxt
    return cur


def stain(rgba):
    a = rgba[..., 3] / 255.0
    # цвет слегка усредняем: палитра на 256 цветов оставляет зерно
    wa = np.maximum(blur(a, 1.2), 1e-3)
    r, g, b = (blur(rgba[..., i] * a, 1.2) / wa for i in range(3))
    top = np.maximum(np.maximum(r, g), b)
    # темное и не зеленое, не охра: у хвои g > b, у пятна g ≤ r и g ≤ b
    dark = (a > 0.02) & (top < 78) & (g <= np.minimum(r, b) + 1.5) & (np.abs(r - b) < 14)
    clear = a <= 0.02
    smooth = dark & (blur((dark | clear).astype(float), 2.5) > 0.70)
    core = smooth & (blur(smooth.astype(float), 4.0) > 0.45)      # тонкие темные каймы иголок не считаем
    core = flood(core, dark, 6)
    # связь с фоном снаружи: щели внутри хвои остаются темными, иначе там появятся дырки
    edge = np.zeros_like(clear); edge[0] = edge[-1] = True; edge[:, 0] = edge[:, -1] = True
    haze = (a < 0.97) & (top < 100)                               # полупрозрачная кайма вокруг пятна
    outside = flood(edge, clear | haze, 2000)
    core = flood(grow(outside, 4), core, 600)
    big = blur(core.astype(float), 5.0) > 0.30                    # кайму убираем только рядом с настоящим пятном
    out = core | flood(core, (haze | (grow(core, 3) & dark)) & grow(big, 22), 26)
    mist = haze & ~clear & (a < 0.85)                             # широкая дымка без пятна: у иголок кайма тоньше
    mist &= blur(mist.astype(float), 3.0) > 0.60
    return (out | flood(grow(outside & clear, 2), mist, 200)) & ~clear


def islands(alpha):
    """Клочки до 1800 px, оторванные от ветки: висят в воздухе."""
    solid = alpha > 0.08
    left, out = solid.copy(), np.zeros_like(solid)
    while left.any():
        one = np.zeros_like(solid); one[tuple(np.argwhere(left)[0])] = True
        c = flood(one, left, 4000)
        left &= ~c
        if c.sum() < 1800:
            out |= c
    return out


def save_same_palette(path, old, new):
    """Пишет картинку в прежней палитре: нетронутые пиксели остаются бит в бит, измененным ищется ближайший цвет."""
    src = Image.open(path)
    if src.mode != "P":
        Image.fromarray(new).save(path, optimize=True)
        return new
    idx = np.asarray(src).copy()
    trns = src.info.get("transparency", b"")
    trns = trns if isinstance(trns, bytes) else bytes(0 if i == trns else 255 for i in range(256))
    raw = src.getpalette()
    n = len(raw) // 3
    pal = np.concatenate([np.array(raw).reshape(-1, 3), np.array(list(trns[:n].ljust(n, b"\xff")))[:, None]], 1).astype(np.float64)
    ch = (old != new).any(-1)
    pre = lambda c: np.concatenate([c[:, :3] * c[:, 3:] / 255, c[:, 3:]], 1)
    d = ((pre(new[ch].astype(np.float64))[:, None] - pre(pal)[None]) ** 2).sum(-1)
    idx[ch] = d.argmin(1)
    im = Image.frombytes("P", idx.shape[::-1], idx.tobytes())
    im.putpalette(raw)
    im.save(path, optimize=True, transparency=trns)
    return np.asarray(Image.open(path).convert("RGBA")).copy()


def main():
    check = "--check" in sys.argv
    meta = json.loads((RES / "assets.json").read_text())
    bad = 0
    for m in meta["models"]:
        for p in m["strips"] + [m["end"], m["corner"]]:
            f = RES / f"{p['name']}-base.png"
            im = np.asarray(Image.open(f).convert("RGBA")).copy()
            s = stain(im)
            n = int(s.sum())
            print(f"{p['name']}: пятно {n} px")
            if n < 60:
                continue
            bad += 1
            if check:
                continue
            a = im[..., 3] / 255.0 * (1 - np.clip(blur(s.astype(float), 0.8), 0, 1))
            a[s] = 0
            gone = grow(islands(a), 2)
            a[gone] = 0
            new = im.copy(); new[..., 3] = u8(a)
            im = save_same_palette(f, im, new)
            P = p["shadowPad"]
            sil = np.pad(im[..., 3] / 255.0, P)
            sh = np.stack([np.clip(blur(sil, pt(2.0)), 0, 1), np.clip(blur(sil, pt(12.0)) * 1.05, 0, 1),
                           np.zeros_like(sil)], -1)
            h, w = sil.shape
            Image.fromarray(u8(sh)).resize((w // 2, h // 2), Image.LANCZOS).save(RES / f"{p['name']}-shadow.png", optimize=True)
    print(f"деталей с пятнами: {bad}")
    return 1 if check and bad else 0


if __name__ == "__main__":
    sys.exit(main())
