#!/usr/bin/env python3
"""Подготовка ассетов Warmwire (этап 2: детали крупного плана на синем фоне).

Вход: assets-src/closeup/{model}-{1..3}-on.png (прямые участки), {model}-corner-on.png (угол, левый верхний),
      {model}-end-on.png (конец справа); пары *-off.png, если есть.
      Если *-off нет или не совпадает с *-on — «выключенное» делаем сами: приглушаем диоды по маске.

Выход (Sources/Warmwire/Resources/), для каждой детали {name}:
  {name}-base.png    выключенная гирлянда, прямая альфа; высота = полная толщина F (кончик–кончик) = H_OUT px.
                     Концы участков обрезаны ломаной по просветам между ветками (без растворения, без зеркала).
  {name}-lights.png  атлас спрайтов, премультиплицированный RGBA:
                     core  — белое ядро ⌀8 pt (#FFFBEA) + плотный ореол r≈10 pt (#FFD08A, 70%→0)
                     ember — свет на иголках (on − off)×1,1 + широкий ореол r≈20 pt (#FFB45A, 14%)
                     lcore — для светлой подложки: янтарное ядро с горячим центром, ободок, ореол 20%
  {name}-glow.png    отсвет на интерфейс (#FFB868, пик ~10%), 1/4 разрешения, с полями
  {name}-shadow.png  R — контактная тень σ≈2 pt, G — широкая σ≈12 pt (непрозрачный PNG-данные), 1/2 разрешения
assets.json — геометрия деталей, диоды (центр, семья), размеры. Масштаб: H_OUT px ↔ F.
"""
import json
from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "assets-src" / "closeup"
OUT = ROOT / "Sources" / "Warmwire" / "Resources"
PREVIEW = ROOT / "tools" / "preview"

H_OUT = 270             # px на полную толщину F («Пышная» 11,5% на Retina ≈ 257 px — без растягивания)
F_REF_PT = 106.0        # «Средняя» F, pt — для перевода размеров эскиза (pt) в px детали
LUMW = np.array([0.299, 0.587, 0.114])
import os
ADD = float(os.environ.get("WW_ADD", "1.0"))   # доля альфы ореолов. Проверено: rgb > a (сложение) WindowServer обрезает — оставляем 1


def pt(v):
    return v / F_REF_PT * H_OUT


def u8(a):
    return (np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8)


def load(p):
    if p is None or not Path(p).exists():
        return None
    return np.asarray(Image.open(p).convert("RGB")).astype(np.float64) / 255.0


def _box(a, r, axis):
    pad = [(0, 0)] * a.ndim
    pad[axis] = (r + 1, r)
    c = np.cumsum(np.pad(a, pad, mode="edge"), axis=axis)
    n = a.shape[axis]
    return (np.take(c, np.arange(2 * r + 1, 2 * r + 1 + n), axis=axis) - np.take(c, np.arange(n), axis=axis)) / (2 * r + 1)


def blur(arr, sigma):
    out = arr.astype(np.float64)
    if sigma < 0.5:
        return out
    r = max(1, int(round((np.sqrt(4 * sigma * sigma + 1) - 1) / 2)))
    for _ in range(3):
        out = _box(_box(out, r, 0), r, 1)
    return out


def resize(arr, size):
    if arr.ndim == 2:
        return np.asarray(Image.fromarray(arr.astype(np.float32)).resize(size, Image.LANCZOS), dtype=np.float64)
    return np.stack([resize(arr[..., c], size) for c in range(arr.shape[2])], -1)


def components(mask):
    h, w = mask.shape
    seen = np.zeros_like(mask, dtype=bool)
    comps = []
    for y0, x0 in zip(*np.nonzero(mask)):
        if seen[y0, x0]:
            continue
        q = deque([(y0, x0)])
        seen[y0, x0] = True
        pts = []
        while q:
            y, x = q.popleft()
            pts.append((y, x))
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    ny, nx = y + dy, x + dx
                    if 0 <= ny < h and 0 <= nx < w and mask[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        q.append((ny, nx))
        comps.append(np.array(pts))
    return comps


def bright_points(on):
    lum = on @ LUMW
    warm = (on[..., 0] + on[..., 1]) / 2 - on[..., 2]
    lt, wt = OPTS.get("bpLum", 0.60), OPTS.get("bpWarm", -0.05)
    return ((lum - blur(lum, 12)) > 0.10) & (lum > lt) & (warm > wt)


def synth_off(on):
    """Запасной «off»: диоды и их ближний свет заменяем окрестностью (нормированная свёртка), чуть приглушаем."""
    core = blur(bright_points(on).astype(float), 3.0) > 0.06
    keep = (~core).astype(float)
    fill = blur(on * keep[..., None], 8) / np.maximum(blur(keep, 8)[..., None], 1e-3)
    return np.clip(np.where(core[..., None], fill * 0.9, on), 0, 1)


def blue_matte(off, on):
    """Ключ по ровному синему фону. Тень на фоне — затемнённый синий (≈ bg·k), её не берём.
    dev — отклонение от синей оси (R, G и «несинева»), dark — тёмное внутри гирлянды."""
    R, G, B = off[..., 0], off[..., 1], off[..., 2]
    dev = np.sqrt(R * R + G * G)                   # синий фон и его тень: R≈G≈0
    alpha = np.clip(np.maximum((dev - 0.03) / 0.07, (0.30 - B) / 0.18), 0, 1)
    lit = blur((np.clip(on - off, 0, 1).min(-1) > 0.35).astype(float), 1.5) > 0.2
    if OPTS.get("key") == "light":
        # модели без хвои: тёплый ореол над синим поднимает R и G — по отклонению от синей оси он стал бы «туманом».
        # Берём тёмный материал (провод, цоколи) по провалу синего, светлый (бусины, блики стекла) — по min(R, G).
        bgB0 = np.percentile(B, 90)
        dark = np.clip((bgB0 - B - 0.25) / 0.25, 0, 1)   # мягкая тень на фото (синий чуть темнее) — не материал
        white = np.clip((np.minimum(R, G) - 0.55) / 0.25, 0, 1)
        alpha = np.maximum(dark, white)
    alpha = np.where(lit, 1.0, alpha)
    alpha = np.clip((alpha - 0.06) / 0.94, 0, 1)
    # местный уровень синего фона (с учётом тени) — нормированная свёртка по прозрачным пикселям
    bgw = (alpha < 0.02).astype(float)
    bgB = blur(B * bgw, 12) / np.maximum(blur(bgw, 12), 1e-3)
    bgB = np.where(blur(bgw, 12) > 1e-3, bgB, 1.0)
    bg = np.stack([np.zeros_like(B), np.zeros_like(B), bgB], -1)
    a3 = alpha[..., None]
    with np.errstate(divide="ignore", invalid="ignore"):
        fg = np.where(a3 > 0.02, (off - bg * (1 - a3)) / np.maximum(a3, 1e-3), 0)
    fg = np.clip(fg, 0, 1)
    # despill: синий не выше max(R, G) (хвоя зелёная, свет и медь тёплые)
    fg[..., 2] = np.minimum(fg[..., 2], np.maximum(fg[..., 0], fg[..., 1]) * 1.02)
    fg = np.where(lit[..., None], np.minimum(off, np.concatenate([off[..., :2], np.maximum(off[..., :1], off[..., 1:2])], -1)), fg)
    if OPTS.get("key") == "light":
        # тёплая палитра без синевы: медь, тёмный провод, цоколи — синий не выше 0,85·G, G не выше R
        fg[..., 1] = np.minimum(fg[..., 1], fg[..., 0] * 0.97 + 0.02)
        fg[..., 2] = np.minimum(fg[..., 2], fg[..., 1] * 0.85)
        bead = lit & (np.minimum(on[..., 0], on[..., 1]) > 0.75)
        fg = np.where(bead[..., None], np.array([0.62, 0.58, 0.52]), fg)   # незажжённая бусина — молочное стекло, не жёлтое пятно
    return fg, alpha


def prepare(name, on_p):
    on = load(on_p)
    off_p = Path(str(on_p).replace("-on.png", "-off.png"))
    off = load(off_p)
    synth = False
    if off is not None:
        bp = blur(bright_points(on).astype(float), 10) > 0.01
        resid = np.abs(on - off).max(-1)[~bp].mean()
        print(f"    {off_p.name}: разница с on вне диодов {resid*255:.1f}/255")
        if resid > 8 / 255:
            print("    off не совпадает с on по положению — генерирую сам")
            off = None
    if off is None:
        off, synth = synth_off(on), True
        print("    «off» сгенерирован по маске ярких точек")
    fg, alpha = blue_matte(off, on)
    light = np.clip(on - off, 0, 1)
    light *= np.clip((light.max(-1, keepdims=True) - 0.02) / 0.04, 0, 1)
    light *= (alpha > 0.05)[..., None] | (blur(alpha, 6) > 0.2)[..., None]   # не тащить синий шум фона
    if OPTS.get("key") == "light":
        light[..., 1] = np.minimum(light[..., 1], light[..., 0])
        light[..., 2] = np.minimum(light[..., 2], light[..., 1] * 0.8)
    return fg, alpha, light, synth


def find_diodes(lum):
    sig = OPTS.get("diodeBlur", 1.2)
    sm = blur(lum, sig)
    if sig > 2:
        # крупные лампы: один огонь на лампу — локальные максимумы размытого света
        sm = sm / max(sm.max(), 1e-3)
        r = int(sig * 2.2)
        mx = np.pad(sm, r, mode="constant")
        m = sm.copy()
        for dy in range(-r, r + 1, 2):
            for dx in range(-r, r + 1, 2):
                if dy * dy + dx * dx <= r * r:
                    m = np.maximum(m, mx[r + dy:r + dy + sm.shape[0], r + dx:r + dx + sm.shape[1]])
        peaks = (sm >= m - 1e-6) & (sm > OPTS.get("diodeThr", 0.22))
        return [{"x": float(x), "y": float(y), "b": float(sm[y, x]), "area": 9} for y, x in zip(*np.nonzero(peaks))]
    out = []
    for c in components(sm > OPTS.get("diodeThr", 0.22)):
        if len(c) < 3:
            continue
        ys, xs = c[:, 0], c[:, 1]
        w = sm[ys, xs] + 1e-6
        out.append({"x": float((xs * w).sum() / w.sum()), "y": float((ys * w).sum() / w.sum()),
                    "b": float(sm[ys, xs].max()), "area": len(c)})
    return out


def seam(alpha, c0, c1):
    """Вертикальная ломаная через просветы между ветками в колонках [c0, c1): x(y)."""
    a = alpha[:, c0:c1]
    h, w = a.shape
    cost = blur(a, 1.5) + 0.002
    acc = cost.copy()
    back = np.zeros((h, w), int)
    for y in range(1, h):
        prev = acc[y - 1]
        cand = np.stack([np.r_[np.inf, prev[:-1]], prev, np.r_[prev[1:], np.inf]])
        i = np.argmin(cand, 0)
        acc[y] += cand[i, np.arange(w)]
        back[y] = np.arange(w) + (i - 1)
    xs = np.zeros(h, int)
    xs[-1] = int(np.argmin(acc[-1]))
    for y in range(h - 1, 0, -1):
        xs[y - 1] = back[y, xs[y]]
    return xs + c0


class Atlas:
    def __init__(self, width=2048):
        self.w, self.x, self.y, self.row = width, 0, 0, 0
        self.items = []

    def add(self, arr):
        h, w = arr.shape[:2]
        if self.x + w > self.w:
            self.x, self.y, self.row = 0, self.y + self.row + 2, 0
        r = (self.x, self.y, w, h)
        self.items.append((r, arr))
        self.x += w + 2
        self.row = max(self.row, h)
        return [int(v) for v in r]

    def image(self):
        img = np.zeros((self.y + self.row + 2, self.w, 4))
        for (x, y, w, h), arr in self.items:
            img[y:y + h, x:x + w] = arr
        return img


def hexc(h):
    return np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)])


def gauss(shape, cx, cy, s):
    yy, xx = np.mgrid[0:shape[0], 0:shape[1]]
    return np.exp(-((xx - cx) ** 2 + (yy - cy) ** 2) / (2 * s * s))


def disc(shape, cx, cy, r, soft):
    yy, xx = np.mgrid[0:shape[0], 0:shape[1]]
    d = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2)
    return np.clip((r - d) / soft + 0.5, 0, 1)


# Параметры моделей: alternate — зажигать диоды «через один» (у крупных планов хвои диоды вдвое гуще эскиза);
# у моделей без хвои огонь — главное, горят все.
MODELS = [   # порядок = эскизы v9 01–08 (выбор Олега в Figma 20.12)
    # keep — зажигать каждый n-й найденный огонь (плотность как на эскизе), cornerKeep — то же в углу;
    # haloScale — сила ореолов, baseGain — яркость базы (снег ночью не белый, иначе мигание тонет в постоянном свете)
    ("fir", "Пихта", {"coreScale": 0.6, "alternate": False, "bpLum": 0.90, "bpWarm": 0.06}),
    ("cedar", "Кедр и эвкалипт", {"coreScale": 0.6, "alternate": False, "bpLum": 0.90, "bpWarm": 0.06}),
    ("spruce", "Ель в медной росе", {"keep": 4, "cornerKeep": 2}),
    ("snowsilver", "Заснеженная ель с серебром", {"coreScale": 0.6, "keep": 2, "cornerKeep": 2, "bpLum": 0.90, "bpWarm": 0.06,
                                                   "haloScale": 0.5, "baseGain": 0.8}),
    ("whitesnow", "Белая снежная", {"keep": 2, "cornerKeep": 2, "bpLum": 0.95, "bpWarm": 0.06, "haloScale": 0.5, "baseGain": 0.72}),
    ("sprucecluster", "Ель и кластер", {"keep": 2, "cornerKeep": 2, "bpLum": 0.90, "bpWarm": 0.06}),
    # 07 «Мех света» и 08 «Пихта и мех света» убраны 24.12 по комментарию Олега в Figma («хуевый вариант, убираем»)
]
OPTS = {}


def tight(arr):
    """Обрезка спрайта по видимой части (альфа ≥ 1/255): (массив, сдвиг x, сдвиг y)."""
    a = arr[..., 3] >= 1 / 255
    if not a.any():
        return arr[:1, :1], 0, 0
    ys, xs = np.nonzero(a)
    y0, y1, x0, x1 = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
    return arr[y0:y1, x0:x1], int(x0), int(y0)


def build_light(name, alpha, light):
    h, w = alpha.shape
    lum = light.max(-1)
    diodes = [d for d in find_diodes(lum)
              if alpha[min(h - 1, int(d["y"])), min(w - 1, int(d["x"]))] > 0.3]
    dense = OPTS.get("dense", len(diodes) > 90)
    skipped = []
    keep = OPTS.get("keep", 2 if OPTS.get("alternate", True) else 1)
    if name.endswith("corner"):
        keep = OPTS.get("cornerKeep", 1)    # в углах огней мало: по умолчанию горят все
    if keep > 1 and (not dense or "keep" in OPTS):
        # у крупных планов диоды вдвое гуще эскиза (шаг ~12 pt против 36) — зажигаем через один
        # (в углах — все: там огней мало, и угол иначе мигает слабее остальных участков)
        diodes.sort(key=lambda d: d["x"] + d["y"])
        skipped = [d for i, d in enumerate(diodes) if i % keep]
        diodes = diodes[::keep]
        # свет «выключенных» диодов убрать из слоя света (их бусины остаются в базе)
        yy, xx = np.mgrid[0:h, 0:w]
        kill = np.zeros((h, w))
        for d in skipped:
            x0_, y0_ = int(d["x"]), int(d["y"])
            r = int(pt(12))
            sl = (slice(max(0, y0_ - r), y0_ + r), slice(max(0, x0_ - r), x0_ + r))
            kill[sl] = np.maximum(kill[sl], np.exp(-((xx[sl] - d["x"]) ** 2 + (yy[sl] - d["y"]) ** 2) / (2 * pt(4.5) ** 2)))
        light = light * (1 - np.clip(kill * 1.3, 0, 1))[..., None]
        lum = light.max(-1)
    print(f"    горящих диодов: {len(diodes)}{' — плотная модель, группирую в пучки' if dense else ''}")
    if dense:
        cw = pt(26)
        groups = {}
        for d in diodes:
            groups.setdefault((int(d["x"] // cw), int(d["y"] // (h * 0.5))), []).append(d)
        units = [{"x": float(np.mean([d["x"] for d in g])), "y": float(np.mean([d["y"] for d in g])), "members": g}
                 for _, g in sorted(groups.items())]
    else:
        units = [{"x": d["x"], "y": d["y"], "members": [d]} for d in diodes]
    units.sort(key=lambda u: u["x"] + u["y"])

    gy, gx = np.mgrid[0:h, 0:w]
    best = np.full((h, w), np.inf)
    owner = np.full((h, w), -1)
    for ui, u in enumerate(units):
        for d in u["members"]:
            dist = (gx - d["x"]) ** 2 + (gy - d["y"]) ** 2
            b = dist < best
            best[b], owner[b] = dist[b], ui

    c_core, c_edge = hexc("FFFDF3"), hexc("FFF0C4")     # этап 7: ядро светлее (рефы Dribbble 01, 08, 16)
    c_n, c_w = hexc("FFC878"), hexc("FFA848")
    sc = OPTS.get("coreScale", 0.6 if dense else 1.0)
    core_r, s_n, s_w = pt(3.5) * sc, pt(5.0) * sc, pt(12.5) * (0.8 if dense else 1.0)   # ореол крупнее…
    R = int(3 * s_w) + 2
    atlas, atlasL = Atlas(), Atlas()
    sprites = []
    for ui, u in enumerate(units):
        mx = [d["x"] for d in u["members"]]
        my = [d["y"] for d in u["members"]]
        x0, x1 = int(min(mx) - R), int(max(mx) + R) + 1
        y0, y1 = int(min(my) - R), int(max(my) + R) + 1
        shp = (y1 - y0, x1 - x0)
        m = owner == ui
        lk = np.zeros(shp + (3,))
        sx0, sx1, sy0, sy1 = max(0, x0), min(w, x1), max(0, y0), min(h, y1)
        if sx1 > sx0 and sy1 > sy0:
            lk[sy0 - y0:sy1 - y0, sx0 - x0:sx1 - x0] = light[sy0:sy1, sx0:sx1] * m[sy0:sy1, sx0:sx1, None]
        core = np.zeros(shp); nh = np.zeros(shp); wh = np.zeros(shp)
        lc = np.zeros(shp); lh = np.zeros(shp); lrim = np.zeros(shp)
        yy, xx = np.mgrid[0:shp[0], 0:shp[1]]
        for d in u["members"]:
            cx, cy = d["x"] - x0, d["y"] - y0
            dd = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2)
            core = np.maximum(core, np.clip((core_r - dd) / max(1.0, pt(0.6)) + 0.5, 0, 1))
            nh = np.maximum(nh, np.exp(-dd ** 2 / (2 * s_n ** 2)))
            wh = np.maximum(wh, np.exp(-dd ** 2 / (2 * s_w ** 2)))
            lr = core_r * 1.12
            lc = np.maximum(lc, np.clip((lr - dd) / 1.2 + 0.5, 0, 1))
            lh = np.maximum(lh, np.clip((lr * 0.4 - dd) / 1.2 + 0.5, 0, 1))
            lrim = np.maximum(lrim, np.exp(-((dd - lr) ** 2) / (2 * 1.5 ** 2)))
        # core: белое непрозрачное ядро + плотный тёплый ореол
        col = c_core * core[..., None] + c_edge * (1 - core[..., None])
        hs = OPTS.get("haloScale", 1.0)
        n_a = nh * 0.78 * (0.5 + 0.5 * hs) * (1 - core)
        rgb_c = col * core[..., None] + c_n * n_a[..., None]
        a_c = np.clip(core + n_a * ADD, 0, 1)          # ореол: альфа занижена → сложение со светом под окном
        # ember: свет на иголках + широкий ореол
        w_a = wh * (0.14 if dense else 0.30) * hs * 0.72          # …и прозрачнее
        bead = np.clip(core * 1.0, 0, 1)               # янтарная «бусина» под ядром: при затухании диод оранжевый, не серый
        rgb_e = np.clip(lk * 1.5 + c_w * w_a[..., None], 0, 1)
        rgb_e = rgb_e * (1 - bead[..., None]) + hexc("FFA24A") * bead[..., None]
        a_e = np.clip(np.maximum(rgb_e.max(-1) * ADD, (lk.max(-1) > 0) * lk.max(-1) * 0.0), 0, 1)
        # светлая подложка
        amber, rimc, hot = hexc("FFB23E"), hexc("C77A1E"), hexc("FFF6E0")
        colL = amber * (1 - lh[..., None]) + hot * lh[..., None]
        rim_a = lrim * 0.35 * (1 - lc)
        halo_a = nh * 0.20 * (1 - lc) * (1 - rim_a)
        rgb_l = colL * lc[..., None] + rimc * rim_a[..., None] + hexc("FFA030") * halo_a[..., None]
        a_l = np.clip(lc + rim_a + halo_a, 0, 1)
        # плотные атласы: каждый спрайт обрезан по видимой части (альфа ≥ 1/255), ядро и «светлое ядро» — со смещением
        # относительно тела; спрайты светлой подложки — в отдельном атласе (грузится, только если подложка светлая)
        E = np.concatenate([rgb_e, a_e[..., None]], -1)
        C = np.concatenate([np.clip(rgb_c, 0, 1), a_c[..., None]], -1)
        Lc = np.concatenate([np.clip(rgb_l, 0, 1), a_l[..., None]], -1)
        E, ex, ey = tight(E)
        C, cx_, cy_ = tight(C)
        Lc, lx_, ly_ = tight(Lc)
        sprites.append({"x": round(u["x"], 1), "y": round(u["y"], 1), "origin": [x0 + ex, y0 + ey],
                        "core": atlas.add(C), "coreOff": [cx_ - ex, cy_ - ey],
                        "ember": atlas.add(E),
                        "lcore": atlasL.add(Lc), "lcoreOff": [lx_ - ex, ly_ - ey],
                        "n": len(u["members"])})
    # «семьи» по 4–6 соседних диодов вдоль провода (для плотной модели пучок = семья)
    rng = np.random.default_rng(len(sprites) + 7)
    i = fam = 0
    while i < len(sprites):
        n = 1 if dense else int(rng.integers(4, 6))
        for sp in sprites[i:i + n]:
            sp["family"] = fam
        fam += 1
        i += n
    atlas_img = atlas.image()
    Image.fromarray(u8(atlas_img), "RGBA").save(OUT / f"{name}-lights.png", optimize=True)
    atlasL_img = atlasL.image()
    Image.fromarray(u8(atlasL_img), "RGBA").save(OUT / f"{name}-lightsL.png", optimize=True)
    return sprites, (atlas_img, atlasL_img), len(diodes), fam, skipped


def save_aux(name, alpha_b, lum):
    h, w = alpha_b.shape
    P = int(pt(30))
    sil = np.pad(alpha_b, P)
    contact = np.clip(blur(sil, pt(2.0)), 0, 1)
    wide = np.clip(blur(sil, pt(12.0)) * 1.05, 0, 1)
    sh = np.stack([contact, wide, np.zeros_like(sil), np.ones_like(sil)], -1)
    Image.fromarray(u8(sh), "RGBA").resize(((w + 2 * P) // 2, (h + 2 * P) // 2), Image.LANCZOS) \
        .save(OUT / f"{name}-shadow.png", optimize=True)
    G = int(pt(44))
    g = blur(np.pad(lum, G), pt(26)) * 10.0
    ga = np.clip(g, 0, 1) * 0.24       # теплый отсвет на край экрана под лампой (рефы 09–11)
    if OPTS.get("key") == "light":
        # плотный свет насыщает отсвет до ровной полосы — держим пик как у ели (~6–7%) и форму по огням
        ga = blur(np.pad(lum, G), pt(26))
        ga = ga / max(ga.max(), 1e-6) * 0.085
    gimg = np.concatenate([ga[..., None] * hexc("FFB868"), ga[..., None]], -1)
    Image.fromarray(u8(gimg), "RGBA").resize(((w + 2 * G) // 4, (h + 2 * G) // 4), Image.LANCZOS) \
        .save(OUT / f"{name}-glow.png", optimize=True)
    return P, G


def thickness_rows(alpha):
    rows = np.nonzero((alpha > 0.35).sum(1) > 8)[0]
    return rows.min(), rows.max() + 1


def finish(name, kind, fg, alpha, light, synth, extra):
    """Масштабирование готово; сохраняем базу, свет, тени, отсвет."""
    sprites, atlas_img, nd, nf, skipped = build_light(name, alpha, light)
    # незажжённые бусины (огни «через один») — темнее: светлое стекло не должно светиться как огонь
    h_, w_ = alpha.shape
    yy, xx = np.mgrid[0:h_, 0:w_]
    dark = np.ones((h_, w_))
    beads = list(skipped) + [{"x": sp["x"], "y": sp["y"]} for sp in sprites if sp.get("n", 1) == 1]
    for d in beads:
        r = int(pt(9))
        y0_, x0_ = int(d["y"]), int(d["x"])
        sl = (slice(max(0, y0_ - r), y0_ + r), slice(max(0, x0_ - r), x0_ + r))
        g = np.exp(-((xx[sl] - d["x"]) ** 2 + (yy[sl] - d["y"]) ** 2) / (2 * pt(3.2) ** 2))
        dark[sl] = np.minimum(dark[sl], 1 - 0.55 * g)
    fg = fg * dark[..., None] * OPTS.get("baseGain", 1.0)
    base = np.concatenate([np.clip(fg, 0, 1), alpha[..., None]], -1)
    Image.fromarray(u8(base), "RGBA").save(OUT / f"{name}-base.png", optimize=True)
    P, G = save_aux(name, alpha, light.max(-1))
    h, w = alpha.shape
    info = {"name": name, "kind": kind, "width": w, "height": h, "shadowPad": P, "glowPad": G,
            "synthOff": synth, "diodes": nd, "families": nf, "sprites": sprites, **extra}
    preview(name, base, atlas_img, sprites)
    return info


def scaled(fg, alpha, light, s, size):
    pm = resize(np.concatenate([fg * alpha[..., None], alpha[..., None]], -1), size)
    a = np.clip(pm[..., 3], 0, 1)
    fgo = np.where(a[..., None] > 1e-3, pm[..., :3] / np.maximum(a[..., None], 1e-3), 0)
    return np.clip(fgo, 0, 1), a, np.clip(resize(light, size), 0, 1)


def process_strip(name, on_p, end=False):
    print(f"  {'конец' if end else 'участок'} {name} ← {on_p.name}")
    fg, alpha, light, synth = prepare(name, on_p)
    y0, y1 = thickness_rows(alpha)
    fg, alpha, light = fg[y0:y1], alpha[y0:y1], light[y0:y1]
    H, W = alpha.shape
    if end:
        cols = np.nonzero((alpha > 0.35).sum(0) > 4)[0]
        right_edge = cols.max() + 1
        fg, alpha, light = fg[:, :min(W, right_edge + 8)], alpha[:, :min(W, right_edge + 8)], light[:, :min(W, right_edge + 8)]
        H, W = alpha.shape
    s = H_OUT / H
    Wo = int(round(W * s))
    fg, a, light = scaled(fg, alpha, light, s, (Wo, H_OUT))
    xx = np.arange(Wo)[None, :]
    left = seam(a, int(0.04 * H_OUT), int(0.30 * H_OUT))
    keep = xx >= left[:, None]
    if not end:
        right = seam(a, Wo - int(0.30 * H_OUT), Wo - int(0.04 * H_OUT))
        keep &= xx <= right[:, None]
    soft = blur(keep.astype(float), 0.8)
    a = a * soft
    light = light * soft[..., None]
    print(f"    толщина в кадре {H}px ({H/1312*100:.0f}% высоты), масштаб {s:.3f}, деталь {Wo}×{H_OUT}")
    return finish(name, "end" if end else "strip", fg, a, light, synth, {"overlap": int(OPTS.get("overlap", 0.55) * H_OUT + 0.5)})   # 0.55 (было 0.4): концы участков сужаются, при 0.4 на стыке «дырка» (комментарий Олега 24.12)


def process_corner(name, on_p):
    """Угол (левый верхний): гирлянда согнута на 90°, руки вправо и вниз."""
    print(f"  угол {name} ← {on_p.name}")
    fg, alpha, light, synth = prepare(name, on_p)
    h, w = alpha.shape
    colx = int(w * 0.85)
    t_rows = np.nonzero(alpha[:, colx - 30:colx + 30].max(1) > 0.35)[0]
    top, thick = t_rows.min(), t_rows.max() - t_rows.min() + 1
    rowy = int(h * 0.85)
    t_cols = np.nonzero(alpha[rowy - 30:rowy + 30].max(0) > 0.35)[0]
    left = t_cols.min()
    s = H_OUT / thick
    side = min(w - left, h - top)
    fg, alpha, light = fg[top:top + side, left:left + side], alpha[top:top + side, left:left + side], light[top:top + side, left:left + side]
    So = int(round(side * s))
    fg, a, light = scaled(fg, alpha, light, s, (So, So))
    C = min(int(1.5 * H_OUT), So - int(0.35 * H_OUT))
    band = min(So, int(1.25 * H_OUT))
    keep = np.ones((So, So), bool)
    sx = seam(a[:band], C, C + int(0.3 * H_OUT))                 # верхняя рука: обрез по x
    keep[:band] &= np.arange(So)[None, :] <= sx[:, None]
    sy = seam(a.T[:band], C, C + int(0.3 * H_OUT))               # левая рука: обрез по y
    keep[:, :band] &= np.arange(So)[:, None] <= sy[None, :]
    keep[band:, band:] = False
    soft = blur(keep.astype(float), 0.8)
    a = a * soft
    light = light * soft[..., None]
    print(f"    толщина руки {thick}px, масштаб {s:.3f}, кадр {So}px, руки до {C}…{C + int(0.3 * H_OUT)}px")
    return finish(name, "corner", fg, a, light, synth, {"arm": C + int(0.15 * H_OUT)})


def preview(name, base, atlas_img, sprites):
    PREVIEW.mkdir(parents=True, exist_ok=True)
    h, w = base.shape[:2]
    pad = 40
    for nm, col in (("black", (0, 0, 0)), ("white", (255, 255, 255)), ("blue", (20, 90, 230))):
        c = np.ones((h + 2 * pad, w + 2 * pad, 3)) * np.array(col) / 255
        a = base[..., 3:4]
        c[pad:pad + h, pad:pad + w] = c[pad:pad + h, pad:pad + w] * (1 - a) + base[..., :3] * a
        for sp in sprites:
            for key in (("lcore",) if nm == "white" else ("ember", "core")):
                rx, ry, rw, rh = sp[key]
                spr = (atlas_img[1] if key == "lcore" else atlas_img[0])[ry:ry + rh, rx:rx + rw]
                off = sp.get(key + "Off", [0, 0])
                X0, Y0 = sp["origin"][0] + off[0] + pad, sp["origin"][1] + off[1] + pad
                cx0, cy0, cx1, cy1 = max(0, X0), max(0, Y0), min(w + 2 * pad, X0 + rw), min(h + 2 * pad, Y0 + rh)
                if cx1 <= cx0 or cy1 <= cy0:
                    continue
                s_ = spr[cy0 - Y0:cy1 - Y0, cx0 - X0:cx1 - X0]
                c[cy0:cy1, cx0:cx1] = c[cy0:cy1, cx0:cx1] * (1 - s_[..., 3:4]) + s_[..., :3]
        Image.fromarray(u8(c)).save(PREVIEW / f"{name}-{nm}.png")


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for old in [p for p in OUT.glob("*") if p.name != "AppIcon.icns" and not p.name.startswith(("thumb-", "sign"))]:
        old.unlink()
    meta = {"fRefPt": F_REF_PT, "hOut": H_OUT, "models": []}
    for mid, title, opts in MODELS:
        OPTS.clear(); OPTS.update(opts)
        print(f"модель {mid} — {title}")
        strips = [process_strip(f"{mid}-s{i}", p) for i, p in enumerate(sorted(SRC.glob(f"{mid}-[0-9]-on.png")))]
        end = process_strip(f"{mid}-end", SRC / f"{mid}-end-on.png", end=True) if (SRC / f"{mid}-end-on.png").exists() else None
        corner = process_corner(f"{mid}-corner", SRC / f"{mid}-corner-on.png") if (SRC / f"{mid}-corner-on.png").exists() else None
        meta["models"].append({"id": mid, "title": title, "strips": strips, "end": end, "corner": corner})
    # превью моделей для окна настроек — кадры с настоящего приложения (thumb-*.jpg), не перезаписываем
    (OUT / "assets.json").write_text(json.dumps(meta, ensure_ascii=False, indent=1))
    print("готово")


if __name__ == "__main__":
    main()
