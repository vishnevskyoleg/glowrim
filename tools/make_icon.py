#!/usr/bin/env python3
"""Иконка Warmwire: тёмно-зелёный скруглённый квадрат, медный провод дугой и тёплая лампочка."""
import subprocess, tempfile
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
S = 1024

def draw():
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    # фон: скруглённый квадрат с вертикальным градиентом
    grad = np.zeros((S, S, 4), np.uint8)
    t = np.linspace(0, 1, S)[:, None]
    top, bot = np.array([28, 62, 44]), np.array([10, 26, 20])
    grad[..., :3] = (top * (1 - t) + bot * t)[:, None, :].astype(np.uint8).repeat(1, 1).reshape(S, 1, 3).repeat(S, 1)
    grad[..., 3] = 255
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle((100, 100, S - 100, S - 100), radius=185, fill=255)
    bg = Image.fromarray(grad, "RGBA")
    img.paste(bg, (0, 0), mask)
    # провод
    wire = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(wire)
    pts = [(x, 330 + 0.0009 * (x - 512) ** 2 * -1 + 150) for x in range(150, 875, 4)]
    d.line(pts, fill=(205, 140, 80, 255), width=14, joint="curve")
    # свечение лампочки
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse((330, 420, 694, 820), fill=(255, 190, 90, 200))
    glow = glow.filter(ImageFilter.GaussianBlur(70))
    # лампочка
    bulb = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    bd = ImageDraw.Draw(bulb)
    bd.rounded_rectangle((470, 455, 554, 530), radius=12, fill=(120, 90, 60, 255))
    bd.ellipse((420, 510, 604, 740), fill=(255, 214, 140, 255))
    bd.ellipse((470, 560, 560, 670), fill=(255, 246, 220, 255))
    core = bulb.filter(ImageFilter.GaussianBlur(2))
    inner = Image.new("L", (S, S), 0)
    inner.paste(mask, (0, 0))
    for layer in (glow, wire, core):
        clipped = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        clipped.paste(layer, (0, 0), Image.fromarray((np.asarray(layer.getchannel("A")) * (np.asarray(inner) / 255)).astype(np.uint8)))
        img = Image.alpha_composite(img, clipped)
    return img

def main():
    img = draw()
    out = ROOT / "Sources" / "Warmwire" / "Resources" / "AppIcon.icns"
    with tempfile.TemporaryDirectory() as td:
        iset = Path(td) / "AppIcon.iconset"
        iset.mkdir()
        for s in (16, 32, 128, 256, 512):
            img.resize((s, s), Image.LANCZOS).save(iset / f"icon_{s}x{s}.png")
            img.resize((s * 2, s * 2), Image.LANCZOS).save(iset / f"icon_{s}x{s}@2x.png")
        subprocess.run(["iconutil", "-c", "icns", str(iset), "-o", str(out)], check=True)
    img.save(ROOT / "tools" / "preview" / "app-icon.png")
    print("иконка:", out)

if __name__ == "__main__":
    main()
