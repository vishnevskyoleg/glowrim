#!/usr/bin/env python3
"""Превью моделей 16:9 для окна настроек и приветствия: крупный
горизонтальный отрезок гирлянды, без угла и боковой ветки, из ресурсов приложения, без запуска.
Отрезок берется из прямого участка, без стыков и без конца ветки; масштаб и высота одинаковы у всех моделей.
Выход: Sources/Warmwire/Resources/preview-<id>.jpg, 360×202 (180×101 pt @2x)."""
import json
from pathlib import Path
import numpy as np
from PIL import Image

R = Path(__file__).resolve().parent.parent / "Sources/Warmwire/Resources"
meta = json.load(open(R / "assets.json"))
OUT, BG = (360, 202), (20, 26, 43, 255)
SCALE = 0.70      # раньше угол шел в 0,32: гирлянда крупнее в 2,2 раза, хвоя помещается по высоте целиком

# участок и отступ слева: у каждой модели самое характерное место, чтобы ветки на карточках не повторялись
CUT = {"fir": (0, 190), "cedar": (0, 170), "spruce": (2, 300), "snowsilver": (1, 130), "whitesnow": (0, 120),
       "sprucecluster": (1, 90)}

def piece(p):
    im = Image.open(R / f"{p['name']}-base.png").convert("RGBA")
    atlas = Image.open(R / f"{p['name']}-lights.png").convert("RGBA")
    for sp in p["sprites"]:
        e, c = sp["ember"], sp["core"]; off = sp.get("coreOff") or [0, 0]
        ox, oy = sp["origin"]
        for box, x, y in ((e, ox, oy), (c, ox + off[0], oy + off[1])):
            if x >= 0 and y >= 0:
                im.alpha_composite(atlas.crop((box[0], box[1], box[0] + box[2], box[1] + box[3])), (x, y))
    return im

for m in meta["models"]:
    i, x = CUT.get(m["id"], (0, 190))
    s = piece(m["strips"][i % len(m["strips"])])
    # почти черная тень вокруг выключенных ламп на синем фоне карточки видна пятнами: в превью она прозрачная
    px = np.asarray(s).astype(float)
    s = Image.fromarray(np.dstack([px[..., :3], px[..., 3] * np.clip((px[..., :3].max(2) - 22) / 26, 0, 1)]).astype("uint8"))
    w, h = round(OUT[0] / SCALE), round(OUT[1] / SCALE)
    can = Image.new("RGBA", (w, h), BG)
    can.alpha_composite(s.crop((x, 0, x + w, s.height)), (0, (h - s.height) // 2))
    out = R / f"preview-{m['id']}.jpg"
    can.convert("RGB").resize(OUT, Image.LANCZOS).save(out, quality=90)
    print(out.name, m["title"])
