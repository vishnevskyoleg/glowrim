#!/usr/bin/env python3
"""Яркость огней по 12 участкам верхнего края в 12 кадрах (шаг 0,2 с)."""
import sys
from pathlib import Path
import numpy as np
from PIL import Image
NAMES = ["Ровный свет", "Дыхание", "Бегущий огонь", "Мерцание", "Волна", "Искры", "Свеча", "Случайно", "Новогодняя"]
d = Path(sys.argv[1])
out = []
for m in range(9):
    frames = sorted(d.glob(f"m{m}-f*.png"))
    if not frames:
        continue
    M = []
    for f in frames:
        a = np.asarray(Image.open(f).convert("RGB")).astype(float) / 255
        lum = a @ np.array([0.299, 0.587, 0.114])
        light = np.where(lum > 0.70, lum, 0)      # яркие пиксели = ядра огней и плотный ореол (постоянные светлые детали отсекаются)
        segs = np.array_split(light, 12, axis=1)
        M.append([s.mean() * 1000 for s in segs])
    M = np.array(M)
    ratio = M.max(0) / np.maximum(M.min(0), 1e-6)
    argmax = M.argmax(1)
    out.append(f"\n### {NAMES[m]}\n")
    out.append("кадр | " + " | ".join(f"у{i+1}" for i in range(12)) + " | макс. участок")
    out.append("---|" + "---|" * 12 + "---")
    for i, row in enumerate(M):
        out.append(f"{i*0.2:.1f} с | " + " | ".join(f"{v:.0f}" for v in row) + f" | у{argmax[i]+1}")
    out.append("max/min | " + " | ".join(f"{r:.1f}" for r in ratio) + " |")
    # корреляция участков между собой (независимость)
    C = np.corrcoef(M.T)
    off = C[~np.eye(12, dtype=bool)]
    out.append(f"\nсредний перепад max/min по участку: {np.median(ratio):.2f}×; средняя корреляция участков: {np.nanmean(off):.2f}")
print("\n".join(out))

# движение: сдвиг профиля яркости между соседними кадрами (взаимная корреляция по колонкам)
def shift_report(m):
    frames = sorted(d.glob(f"m{m}-f*.png"))
    P = []
    for f in frames:
        a = np.asarray(Image.open(f).convert("RGB")).astype(float) / 255
        lum = a @ np.array([0.299, 0.587, 0.114])
        P.append(np.where(lum > 0.62, lum, 0).sum(0))
    P = np.array(P)
    P = P / np.maximum(P.mean(0), 1e-6) - 1          # отклонение от средней яркости колонки
    P = np.array([np.convolve(p, np.hanning(181) / np.hanning(181).sum(), mode="same") for p in P])
    shifts = []
    for i in range(len(P) - 1):
        best = max(range(-240, 241, 2), key=lambda s: float((np.roll(P[i], s) * P[i + 1]).sum()))
        shifts.append(best / 2)    # px Retina → pt
    return shifts
if len(sys.argv) > 2:
    for m in map(int, sys.argv[2:]):
        s = shift_report(m)
        print(f"\nсдвиг рисунка между кадрами, режим {NAMES[m]}, pt за 0,2 с: " + ", ".join(f"{v:+.0f}" for v in s) + f"; медиана {np.median(s):+.0f} pt (ожидается ≈ +48)")
