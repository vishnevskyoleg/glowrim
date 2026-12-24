#!/usr/bin/env python3
"""Превью угла 16:9 для окна настроек и приветствия (разбор командой 24.12, п. 5): левый верхний угол экрана
из ресурсов приложения, как в Garland.swift (угол + участки верхнего и левого края с нахлестом), без запуска.
Выход: Sources/Warmwire/Resources/corner-<id>.jpg, 360×202 (180×101 pt @2x)."""
import json
from pathlib import Path
from PIL import Image

R = Path(__file__).resolve().parent.parent / "Sources/Warmwire/Resources"
meta = json.load(open(R / "assets.json"))
W, H, BG = 1120, 630, (20, 26, 43, 255)      # кадр 16:9 крупно: видны хвоя и лампы

def piece(p):
    im = Image.open(R / f"{p['name']}-base.png").convert("RGBA")
    atlas = Image.open(R / f"{p['name']}-lights.png").convert("RGBA")
    for sp in p["sprites"]:
        e, c = sp["ember"], sp["core"]; off = sp.get("coreOff") or [0, 0]
        ox, oy = sp["origin"]
        if ox >= 0 and oy >= 0:
            im.alpha_composite(atlas.crop((e[0], e[1], e[0] + e[2], e[1] + e[3])), (ox, oy))
        if ox + off[0] >= 0 and oy + off[1] >= 0:
            im.alpha_composite(atlas.crop((c[0], c[1], c[0] + c[2], c[1] + c[3])), (ox + off[0], oy + off[1]))
    return im

def glow(p):
    g = R / f"{p['name']}-glow.png"
    return Image.open(g).convert("RGBA") if g.exists() else None

for m in meta["models"]:
    can = Image.new("RGBA", (W, H), BG)
    strips = [piece(s) for s in m["strips"]]
    ov = m["strips"][0]["overlap"]; arm = m["corner"]["arm"]
    x, i = arm - ov, 0
    while x < W:
        s = strips[i % len(strips)]; can.alpha_composite(s, (x, 0)); x += s.width - ov; i += 1
    y, i = arm - ov, 1
    while y < H:
        s = strips[i % len(strips)].rotate(90, expand=True); can.alpha_composite(s, (0, y)); y += s.height - ov; i += 1
    can.alpha_composite(piece(m["corner"]), (0, 0))
    out = R / f"corner-{m['id']}.jpg"
    can.convert("RGB").resize((360, 202), Image.LANCZOS).save(out, quality=88)
    print(out.name, m["title"])
