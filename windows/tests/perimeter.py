"""Independent picture of the whole garland, compared with the one from the app's own code.

python3 windows/tests/perimeter.py <frame.bgra> <scale> <model number> <output folder>
The frame comes from tests/unit/frame.cpp: steady light, the taskbar takes 48 points at the bottom.
The layout here is written from Layout.swift and Garland.swift a second time. It takes assets.json, the PNG
files and the table of dense needles core/cover.inc, which tests/assets.py checks. Needs numpy and Pillow. The limits are wide on purpose: they catch a
missing layer, a wrong place, order or turn, not the difference between two ways to resize.
"""
import json
import math
import re
import struct
import sys
from pathlib import Path
import numpy as np
from PIL import Image

RES = Path(__file__).resolve().parents[2] / "Sources/Warmwire/Resources"
MODELS = ("fir", "cedar", "spruce", "snowsilver", "whitesnow", "sprucecluster")
MASK = (1 << 64) - 1
BLOCK = 4            # pixels; both pictures are averaged first
MEAN, SHARE = 6.0, .5  # average difference of 255 levels, mostly the brightness; percent of blocks off by more than 32
ART = {}
COVER = {name: (int(w), int(h), "".join(f"{int(c, 16):04b}" for c in re.sub(r'[\s"]', "", bits)))
         for name, w, h, bits in re.findall(r'\{"([\w-]+)", (\d+), (\d+),([^}]+)\}',
                                            (Path(__file__).resolve().parents[1] / "core/cover.inc").read_text(encoding="utf8"))}


class SplitMix:
    def __init__(self, seed):
        self.state = seed & MASK

    def next(self):
        self.state = (self.state + 0x9E3779B97F4A7C15) & MASK
        z = self.state
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & MASK
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & MASK
        return ((z ^ (z >> 31)) >> 11) / (1 << 53)


def art(name, layer, turn):
    """Premultiplied picture, turned clockwise, with a transparent border for sampling outside."""
    key = name, layer, turn
    if key not in ART:
        file = "shadow" if layer in ("contact", "wide") else layer
        a = np.asarray(Image.open(RES / f"{name}-{file}.png").convert("RGBA")).copy()
        if layer == "base":
            a[..., :3] = (a[..., :3].astype(np.uint16) * a[..., 3:] + 127) // 255
        elif layer in ("contact", "wide"):
            alpha = a[..., 0 if layer == "contact" else 1].copy()
            a[...] = 0
            a[..., 3] = alpha
        ART[key] = np.rot90(a, -turn)
    return ART[key]


class Canvas:
    def __init__(self, w, h):
        self.a = np.zeros((h, w, 4), np.float32)

    def draw(self, image, x, y, w, h, strength=1.0, mask=None, clip=None):
        H, W = self.a.shape[:2]
        ih, iw = image.shape[:2]
        cx0, cy0, cx1, cy1 = clip or (0, 0, W, H)
        x0, y0 = max(0, cx0, math.floor(x)), max(0, cy0, math.floor(y))
        x1, y1 = min(W, cx1, math.ceil(x + w)), min(H, cy1, math.ceil(y + h))
        if x0 >= x1 or y0 >= y1:
            return
        # Only the visible part, plus a transparent border so that the box may start outside.
        kx, ky = iw / w, ih / h
        px, py = math.ceil(3 * kx) + 2, math.ceil(3 * ky) + 2
        sx0, sy0 = max(0, int((x0 - x) * kx) - px), max(0, int((y0 - y) * ky) - py)
        sx1, sy1 = min(iw, int((x1 - x) * kx) + px), min(ih, int((y1 - y) * ky) + py)
        part = np.pad(image[sy0:sy1, sx0:sx1], ((py, py), (px, px), (0, 0)))
        box = [(x0 - x) * kx - sx0 + px, (y0 - y) * ky - sy0 + py, (x1 - x) * kx - sx0 + px, (y1 - y) * ky - sy0 + py]
        box = [max(0, box[0]), max(0, box[1]), min(part.shape[1], box[2]), min(part.shape[0], box[3])]
        source = Image.frombytes("RGBa", (part.shape[1], part.shape[0]), part.tobytes())
        src = np.asarray(source.resize((x1 - x0, y1 - y0), Image.Resampling.BILINEAR, box=box), np.float32) / 255 * strength
        if mask is not None:
            src = src * mask[y0:y1, x0:x1, None]
        to = self.a[y0:y1, x0:x1]
        to[:] = src + to * (1 - src[..., 3:])


def turned(turn, x, y, w, h, length_w, length_h):
    """Rectangle x, y, w, h inside a piece length_w x length_h after quarter turns clockwise."""
    return [(x, y, w, h), (length_h - y - h, x, h, w),
            (length_w - x - w, length_h - y - h, w, h), (y, length_w - x - w, h, w)][turn]


def covers(name, u, v):
    if not (0 <= u < 1 and 0 <= v < 1):
        return False
    w, h, bits = COVER[name]
    return bits[int(v * h) * w + int(u * w)] == "1"


def weave(model, first, last, k, F, lap, r):
    """Pieces of one side: [(piece, x, width, height)], the later one lies on top."""
    strips, end = model["strips"], model["end"]
    plain = len(strips)
    kinds = plain + (last - first > 3.2 * strips[0]["width"] * k)
    run, bag, previous, x = [], [], -1, first
    while True:
        if not bag:
            bag = list(range(kinds))
            for i in range(kinds - 1, 0, -1):
                n = int(r.next() * (i + 1))
                bag[i], bag[n] = bag[n], bag[i]
            if kinds > 1 and bag[-1] == previous:
                bag[0], bag[-1] = bag[-1], bag[0]
        i = bag.pop()
        if i >= plain and x + end["width"] * k >= last:
            i = 0
        if i == previous and plain > 1:
            i = (i + 1) % plain
        previous = i
        p = end if i >= plain else strips[i]
        w = p["width"] * k
        step = (w * .78 if i >= plain else w) - lap * (1 + r.next() * .9)
        run.append((p, w, step))
        if x + w >= last:
            break
        x += step
    total = sum(step for _, _, step in run[:-1])
    fit = min(1, max(0, last - first - run[-1][1]) / total) if total > 0 else 1
    out, x = [], first
    for p, w, step in run:
        out.append((p, x, w, F * (.96 + r.next() * .06)))
        x += step * fit
    return out


def layout(model, W, H, thickness, seed):
    """Pieces in drawing order, in points: piece, turn, x, y, w, h, clip, [(sprite, brightness)]."""
    strips, corner = model["strips"], model["corner"]
    F = math.floor(thickness + .5)
    k = F / 270
    arm, lap = corner["arm"] * k, strips[0]["overlap"] * k
    r, out = SplitMix(seed), []

    def place(p, turn, box, clip, gate, hidden):
        r.next()  # family
        lamps = []
        for s in p["sprites"]:
            if gate and r.next() < .08 or hidden(s["x"], s["y"]):
                continue
            r.next()
            lamps.append((s, .88 + r.next() * .12))
        out.append((p, turn, *box, clip, lamps))

    top, side, bottom = (math.floor(v * F + .5) for v in (.08, .04, .10))
    for turn in (0, 1, 3, 2):  # top, right, left, bottom, as the panels are built on Mac
        length = H if turn % 2 else W
        run = weave(model, arm - lap, length - arm + lap, k, F, lap, r)
        clip = (0, arm * .5, W, H - arm * .5) if turn % 2 else (arm * .5, 0, W - arm * .5, H)
        for n, (p, x, w, h) in enumerate(run):
            if x + w <= arm * .5 or x >= length - arm * .5:
                continue

            def hidden(sx, sy):
                at, down = x + sx * w / p["width"], sy * h / p["height"]
                return not arm - lap * .6 <= at <= length - arm + lap * .6 or any(
                    covers(q["name"], (at - qx) / qw, down / qh) for q, qx, qw, qh in run[n + 1:] if qx < x + w)

            box = [(x, -top, w, h), (W + side - h, x, h, w), (W - x - w, H + bottom - h, w, h), (-side, H - x - w, h, w)][turn]
            place(p, turn, box, clip, True, hidden)
    s = corner["width"] * k
    for turn, x, y in ((0, -side, -top), (1, W + side - s, -top), (2, W + side - s, H + bottom - s), (3, -side, H + bottom - s)):
        place(corner, turn, (x, y, s, s), None, False, lambda sx, sy: False)
    return out


def render(w, h, scale, model):
    work = h - int(48 * scale)
    pieces = layout(model, w / scale, work / scale, min(w, h) / scale * .095, 7919 + 17)
    c = Canvas(w, work)
    steady = .97 ** .8

    def layer(to, p, turn, x, y, pw, ph, clip, name, pad, dx, dy, strength):
        across, along = (p["height"], p["width"]) if turn % 2 else (p["width"], p["height"])
        px, py = p.get(pad, 0) * pw / across, p.get(pad, 0) * ph / along
        to.draw(art(p["name"], name, turn), (x - px + dx) * scale, (y - py + dy) * scale,
                (pw + 2 * px) * scale, (ph + 2 * py) * scale, strength,
                clip=clip and [round(v * scale) for v in clip])

    for p, turn, x, y, pw, ph, clip, _ in pieces:
        layer(c, p, turn, x, y, pw, ph, clip, "glow", "glowPad", 0, 0, .5 + .5 * steady * .94)
    # On Mac every side and every corner is a window of its own, the later one lies on top with its shadow.
    # Inside one window the lamps are above all branches.
    groups, still = [], []
    for piece in pieces:
        kind = piece[1], piece[0]["kind"] == "corner"
        if not groups or groups[-1][0] != kind:
            groups.append((kind, []))
        groups[-1][1].append(piece)
    for _, group in groups:
        one = Canvas(w, work)
        for name, dx, dy, strength in (("wide", 2.5, 7, .24), ("contact", 1, 2.5, .40)):
            for p, turn, x, y, pw, ph, clip, _ in group:
                layer(one, p, turn, x, y, pw, ph, clip, name, "shadowPad", dx, dy, strength)
        for p, turn, x, y, pw, ph, clip, _ in group:
            layer(one, p, turn, x, y, pw, ph, clip, "base", "", 0, 0, 1)
        still.append(one.a)
    open_, free = [], np.ones((work, w), np.float32)
    for (_, group), a in reversed(list(zip(groups, still))):
        open_ += [free] * len(group)
        free = free * (1 - a[..., 3])
    open_.reverse()
    for a in still:
        c.a = a + c.a * (1 - a[..., 3:])
    for core in (False, True):
        for (p, turn, x, y, pw, ph, _, lamps), mask in zip(pieces, open_):
            across, along = (p["height"], p["width"]) if turn % 2 else (p["width"], p["height"])
            kx, ky = pw / across, ph / along
            atlas = art(p["name"], "lights", 0)
            for s, g in lamps:
                sx, sy, sw, sh = s["core" if core else "ember"]
                dx, dy = (s.get("coreOff") or (0, 0)) if core else (0, 0)
                bx, by, bw, bh = turned(turn, s["origin"][0] + dx, s["origin"][1] + dy, sw, sh, p["width"], p["height"])
                c.draw(np.rot90(atlas[sy:sy + sh, sx:sx + sw], -turn), (x + bx * kx) * scale, (y + by * ky) * scale,
                       bw * kx * scale, bh * ky * scale, steady * g, mask)
    full = np.zeros((h, w, 4), np.float32)
    full[:work] = c.a
    return full


def blocks(a):
    h, w = a.shape[0] // BLOCK * BLOCK, a.shape[1] // BLOCK * BLOCK
    return a[:h, :w].reshape(h // BLOCK, BLOCK, w // BLOCK, BLOCK, 4).mean((1, 3))


def compare(got, want, out, name):
    diff = np.abs(blocks(got) - blocks(want)).max(2) * 255
    touched = blocks(np.maximum(got, want))[..., 3] > .02
    mean, share = float(diff[touched].mean()), float((diff[touched] > 32).mean() * 100)
    out.mkdir(parents=True, exist_ok=True)
    ground = np.array([30, 34, 48]) / 255
    for a, kind in ((got, "app"), (want, "expected")):
        rgb = a[..., :3] + ground * (1 - a[..., 3:])
        Image.fromarray(np.clip(rgb * 255, 0, 255).astype(np.uint8)).save(out / f"{name}-{kind}.png")
    Image.fromarray(np.clip(diff * 4, 0, 255).astype(np.uint8)).resize((diff.shape[1] * 2, diff.shape[0] * 2)).save(out / f"{name}-difference-x4.png")
    print(f"{name}: mean difference {mean:.2f} of 255, blocks off by more than 32: {share:.2f}%")
    return mean <= MEAN and share <= SHARE


if __name__ == "__main__":
    data = Path(sys.argv[1]).read_bytes()
    w, h = struct.unpack("<ii", data[:8])
    got = np.frombuffer(data, np.uint8, offset=8).reshape(h, w, 4)[..., [2, 1, 0, 3]].astype(np.float32) / 255
    scale, number = float(sys.argv[2]), int(sys.argv[3])
    source = {m["id"]: m for m in json.loads((RES / "assets.json").read_text(encoding="utf8"))["models"]}
    ok = compare(got, render(w, h, scale, source[MODELS[number]]), Path(sys.argv[4]), f"{MODELS[number]}-{w}x{h}-{scale:g}")
    sys.exit(0 if ok else "FAILED: the garland differs from the independent calculation")
