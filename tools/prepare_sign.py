#!/usr/bin/env python3
"""Надпись «Happy New Year» / «С Новым годом» под вырезом камеры.

Вход: assets-src/sign/sign-{marquee,neon,wire}-en-on.png, sign-wire-ru-on.png (ровный синий фон, только «вкл»).
«Выключенное» состояние — приглушение по маске ярких пикселей. Ключ по синему — как у гирлянды.
Выход (Sources/Warmwire/Resources/):
  sign-{id}-base.png    выключенная надпись + запечённые тень (контактная и широкая) и тёплый отсвет снизу
  sign-{id}-light.png   слой света (on − off, премультиплицированный), режется приложением на полосы-«каналы»
  sign.json             размеры, поля
"""
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from prepare_assets import blue_matte, blur, resize, u8, hexc, LUMW  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "assets-src" / "sign"
OUT = ROOT / "Sources" / "Warmwire" / "Resources"
W_OUT = 1000          # px по ширине надписи (26% ширины экрана ≈ 450 pt → 900 px Retina)


def synth_off(on):
    """Приглушить светящиеся точки/трубки: яркие тёплые пиксели → тёмная бронза/стекло."""
    lum = on @ LUMW
    warm = (on[..., 0] + on[..., 1]) / 2 - on[..., 2]
    m = np.clip((lum - 0.38) / 0.22, 0, 1) * np.clip((warm + 0.1) / 0.2, 0, 1)
    m = np.maximum(m, blur(m, 2.5) * 0.9)
    dim = on * np.array([0.22, 0.18, 0.15])          # нить и стекло без накала
    return on * (1 - m[..., None]) + dim * m[..., None]


def main():
    meta = {}
    for name in ["marquee-en", "neon-en", "wire-en", "wire-ru"]:
        p = SRC / f"sign-{name}-on.png"
        on = np.asarray(Image.open(p).convert("RGB")).astype(np.float64) / 255
        off = synth_off(on)
        fg, alpha = blue_matte(off, on)
        light = np.clip(on - off, 0, 1) * (blur(alpha, 3) > 0.05)[..., None]
        if name.startswith("neon"):
            # неон: непрозрачна только трубка; ореол вокруг на синем вырезается как тёмная кайма — убираем,
            # свечение даёт слой света
            tube = np.clip((on @ LUMW - 0.45) / 0.25, 0, 1)
            tube = np.maximum(tube, blur(tube, 1.5) * 0.9)
            alpha = alpha * tube
        ys, xs = np.nonzero(alpha > 0.3)
        pad = 20
        y0, y1, x0, x1 = max(0, ys.min() - pad), ys.max() + pad, max(0, xs.min() - pad), xs.max() + pad
        fg, alpha, light = fg[y0:y1, x0:x1], alpha[y0:y1, x0:x1], light[y0:y1, x0:x1]
        h, w = alpha.shape
        Wo = W_OUT
        Ho = int(round(h * Wo / w))
        pm = resize(np.concatenate([fg * alpha[..., None], alpha[..., None]], -1), (Wo, Ho))
        a = np.clip(pm[..., 3], 0, 1)
        col = np.where(a[..., None] > 1e-3, pm[..., :3] / np.maximum(a[..., None], 1e-3), 0)
        light = np.clip(resize(light, (Wo, Ho)), 0, 1)
        # поля под тень и отсвет
        P = 40
        a_p = np.pad(a, P); col_p = np.pad(col, ((P, P), (P, P), (0, 0))); l_p = np.pad(light, ((P, P), (P, P), (0, 0)))
        sk = 0.4 if name.startswith("neon") else 1.0   # неон висит на стекле — тень слабее
        sh_contact = np.roll(np.roll(blur(a_p, 2.5), 3, 0), 1, 1) * 0.40 * sk
        sh_wide = np.roll(np.roll(blur(a_p, 12), 9, 0), 3, 1) * 0.22 * sk
        shadow = np.clip(sh_contact + sh_wide * (1 - sh_contact), 0, 1)
        glow = np.clip(blur(l_p.max(-1), 22) * 3.0, 0, 1) * 0.16
        # сборка базы: отсвет и тень под надписью, сверху надпись (прямая альфа на выходе)
        base_pm = np.zeros(a_p.shape + (4,))
        g_rgb = hexc("FFB868")
        base_pm[..., :3] = glow[..., None] * g_rgb
        base_pm[..., 3] = glow
        base_pm = base_pm * (1 - shadow[..., None]) + np.concatenate([np.zeros(a_p.shape + (3,)), shadow[..., None]], -1)
        base_pm = base_pm * (1 - a_p[..., None]) + np.concatenate([col_p * a_p[..., None], a_p[..., None]], -1)
        A = np.clip(base_pm[..., 3:4], 0, 1)
        base = np.concatenate([np.where(A > 1e-3, base_pm[..., :3] / np.maximum(A, 1e-3), 0), A], -1)
        Image.fromarray(u8(base), "RGBA").save(OUT / f"sign-{name}-base.png", optimize=True)
        # свет: тело (on − off) ×1,3 + мягкий ореол
        halo = blur(l_p.max(-1), 5) * 1.2
        rgb = np.clip(l_p * 1.3 + halo[..., None] * hexc("FFC070") * 0.6, 0, 1)
        la = np.clip(rgb.max(-1), 0, 1)
        Image.fromarray(u8(np.concatenate([rgb, la[..., None]], -1)), "RGBA").save(OUT / f"sign-{name}-light.png", optimize=True)
        meta[name] = {"width": Wo + 2 * P, "height": Ho + 2 * P, "pad": P, "signWidth": Wo}
        Image.fromarray(u8(np.concatenate([np.clip(base[..., :3] * base[..., 3:4] + rgb, 0, 1)], -1))).save(
            ROOT / "tools" / "preview" / f"sign-{name}-black.png")
        print(f"{name}: {Wo}×{Ho}")
    (OUT / "sign.json").write_text(json.dumps(meta, indent=1))


if __name__ == "__main__":
    main()
