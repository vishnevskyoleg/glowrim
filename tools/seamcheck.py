#!/usr/bin/env python3
"""Проверка стыков без экрана: складывает прямые участки модели (база + огни из атласа) с заданным нахлестом,
как layoutSegment в Garland.swift (s0, s1, s0…, следующий участок сверху), и меряет минимальное покрытие на стыках.
python3 tools/seamcheck.py <модель> <нахлест px> <out.png>"""
import json, sys
from pathlib import Path
import numpy as np
from PIL import Image
R = Path(__file__).resolve().parent.parent / "Sources" / "Warmwire" / "Resources"
mid, ov, out = sys.argv[1], int(sys.argv[2]), sys.argv[3]
meta = next(m for m in json.load(open(R / "assets.json"))["models"] if m["id"] == mid) if mid not in ("lightfur", "fur") else None
strips = meta["strips"]
pieces = [strips[i % len(strips)] for i in range(4)]
W = sum(p["width"] for p in pieces) - ov * (len(pieces) - 1) + 40
H = 270 + 40
canvas = Image.new("RGBA", (W, H), (20, 26, 43, 255))
alpha = np.zeros((H, W))
x = 20; joins = []
for k, p in enumerate(pieces):
    base = Image.open(R / f"{p['name']}-base.png").convert("RGBA")
    canvas.alpha_composite(base, (x, 20))
    a = np.asarray(base)[..., 3] / 255.0
    sl = alpha[20:20 + a.shape[0], x:x + a.shape[1]]
    alpha[20:20 + a.shape[0], x:x + a.shape[1]] = 1 - (1 - sl) * (1 - a)
    atlas = Image.open(R / f"{p['name']}-lights.png").convert("RGBA")
    for sp in p["sprites"]:
        e = sp["ember"]; c = sp["core"]; off = sp.get("coreOff") or [0, 0]
        canvas.alpha_composite(atlas.crop((e[0], e[1], e[0] + e[2], e[1] + e[3])), (x + sp["origin"][0], 20 + sp["origin"][1]))
        canvas.alpha_composite(atlas.crop((c[0], c[1], c[0] + c[2], c[1] + c[3])), (x + sp["origin"][0] + off[0], 20 + sp["origin"][1] + off[1]))
    if k: joins.append(x + ov // 2)
    x += p["width"] - ov
cov = alpha[20:290].mean(0)
body = cov[joins[0] + 200: joins[1] - 200].mean()
worst = min(cov[j - 60:j + 60].min() for j in joins)
canvas.convert("RGB").save(out)
print(f"{mid} нахлест {ov}: покрытие в середине участка {body:.2f}, минимум на стыках {worst:.2f} ({worst / body:.0%})")
