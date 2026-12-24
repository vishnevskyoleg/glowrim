#!/usr/bin/env python3
"""Сжатие ресурсов после prepare_assets.py: палитра 256 цветов (libimagequant) + oxipng.
Атласы огней и отсвет премультиплицированы: после квантования в палитре rgb ≤ a, иначе прозрачные пиксели засветятся.
Запуск: python с пакетами imagequant, pyoxipng, pillow, numpy (например, venv: pip install imagequant pyoxipng pillow numpy)
    <python> tools/compress_assets.py
"""
import io, json
from pathlib import Path
import numpy as np
from PIL import Image
import imagequant, oxipng

RES = Path(__file__).resolve().parent.parent / "Sources" / "Warmwire" / "Resources"


def save_png(img, path, premul):
    try:
        q = imagequant.quantize_pil_image(img, dithering_level=1.0, max_colors=256, min_quality=70, max_quality=95)
    except RuntimeError:
        q = imagequant.quantize_pil_image(img, dithering_level=1.0, max_colors=256, min_quality=0, max_quality=95)
    if premul:
        pal = np.array(q.getpalette(rawmode="RGBA")).reshape(-1, 4)
        pal[:, :3] = np.minimum(pal[:, :3], pal[:, 3:4])
        q.putpalette(pal.flatten().tolist(), rawmode="RGBA")
    buf = io.BytesIO(); q.save(buf, "PNG")
    path.write_bytes(oxipng.optimize_from_memory(buf.getvalue(), level=3))


before = sum(p.stat().st_size for p in RES.iterdir())
for p in sorted(RES.glob("*.png")):
    n = p.name
    if n.endswith(("-base.png",)):
        save_png(Image.open(p).convert("RGBA"), p, premul=False)
    elif n.endswith(("-lights.png", "-lightsL.png", "-glow.png", "-light.png")):
        save_png(Image.open(p).convert("RGBA"), p, premul=True)
    else:                                   # тени (каналы как данные) и прочее — только сжатие без потерь
        p.write_bytes(oxipng.optimize_from_memory(p.read_bytes(), level=3))
for j in ("assets.json",):
    f = RES / j
    f.write_text(json.dumps(json.loads(f.read_text()), ensure_ascii=False, separators=(",", ":")))
after = sum(p.stat().st_size for p in RES.iterdir())
print(f"ресурсы: {before/1e6:.1f} → {after/1e6:.1f} МБ")
