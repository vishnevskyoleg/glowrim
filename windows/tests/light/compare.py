"""Runs both light programs built by mac.sh and compares every lamp and glow bucket in every frame.

Also writes tests/unit/light_mac.inc: a sample of the Mac frames for the test that runs on Windows.
With the reference json of the Mac light (tools/selfcheck/light.sh) compares with its numbers too, within 0.01.
"""
import json
import subprocess
import sys
from pathlib import Path
import numpy as np

out = Path(sys.argv[1])
MODES = {3: "twinkle", 0: "steady", 6: "candle", 1: "breathe", 4: "wave", 5: "sparks", 2: "chase", 8: "festive"}
LAMPS, BUCKETS = 240, 30


def run(name, runs):
    subprocess.run([out / name, out / f"{name}.bin"] + [",".join(map(str, r)) for r in runs], check=True)
    return np.fromfile(out / f"{name}.bin", np.float32)


# mode, speed, perimeter, frames a second, frames, lamps, light up in a wave, speed after a third, go out after two thirds
runs = []
for mode in MODES:
    for speed in range(3):
        for size in (2700, 5626, 6000, 7950, 12000):
            runs.append((mode, speed, size, 15, 2100, LAMPS, 1, -1, 0))
        runs.append((mode, speed, 8000, 15, 900, LAMPS, 0, (speed + 1) % 3, 1))
    runs.append((mode, 1, 6000, 10, 1000, LAMPS, 0, -1, 0))
runs.append((8, 1, 6000, 15, 9300, LAMPS, 0, -1, 0))  # past ten minutes, the depth is halved
mac, win = run("mac", runs), run("win", runs)
if mac.size != win.size:
    sys.exit(f"different size: {mac.size} and {win.size}")
at, worst = 0, {}
for r in runs:
    n = r[4] * (LAMPS + BUCKETS)
    a = mac[at:at + n].reshape(r[4], -1)
    d = np.abs(a - win[at:at + n].reshape(r[4], -1))
    at += n
    w = worst.setdefault(MODES[r[0]], [0, 0, 0, 0, 1, 0])
    # Values move in steps of 0.004. One step may land a frame earlier or later.
    # Windows moves the steady light five times a second, so it is up to 0.2 s behind.
    limit = .0125 if r[0] == 0 else .0045
    w[:] = [max(w[0], float(d.max())), w[1] + float(d.sum()), w[2] + n, w[3] + int((d > limit).sum()),
            min(w[4], float(a[90:300].min())), max(w[5], float(a[90:300].max()))]
print("mode      max diff  mean diff  values      over   range on the Mac")
for name, w in worst.items():
    print(f"{name:9} {w[0]:.1e}   {w[1] / w[2]:.1e}   {w[2]:>9}  {w[3]:>5}   {w[4]:.3f}..{w[5]:.3f}")
bad = sum(w[3] for w in worst.values())

if len(sys.argv) > 2:
    ref = json.loads(Path(sys.argv[2]).read_text())
    units, times, cases = ref["units"], ref["times"], ref["cases"]
    pace = {1.5: 0, 1: 1, .67: 2}
    names = {v: k for k, v in MODES.items()}
    lines = [f"{len(units)} {len(times)} {len(cases)}"] + [f"{u['along']!r} {u['family']} {u['j']!r} {u['ch']}" for u in units]
    lines += [" ".join(map(repr, times))]
    lines += [f"{names[c['mode']]} {pace[c['speed']]} {c['perimeter']}" for c in cases]
    (out / "reference.txt").write_text("\n".join(lines))
    subprocess.run([out / "win", out / "reference.bin", f"@{out / 'reference.txt'}"], check=True)
    mine = np.fromfile(out / "reference.bin", np.float32).reshape(len(cases), len(times), len(units))
    d = np.abs(mine - np.array([c["brightness"] for c in cases]))
    print(f"\nreference json: {len(cases)} cases, {d.size} values, largest difference by mode and speed")
    for name in names:
        row = [max(d[i].max() for i, c in enumerate(cases) if c["mode"] == name and c["speed"] == s) for s in pace]
        print(f"{name:9}" + "".join(f" {x:.5f}" for x in row))
    print("over 0.01:", int((d > .01).sum()))
    bad += int((d > .01).sum())

short = [(mode, speed, 5626, 15, 1480, 24, 1, -1, 0) for mode in MODES for speed in range(3)]
sample = run("mac", short).reshape(24, 1480, -1)[:, ::74]
rows = ["// Brightness x 10000 from the real Mac code. Written by tests/light/compare.py, do not edit.",
        "// 8 modes in the order of orderedModes, 3 speeds, 20 frames each (every 74th at 15 a second), 24 lamps and 3 buckets."]
rows += [",".join(str(int(round(v * 10000))) for v in frame) + "," for case in sample for frame in case]
(Path(__file__).parents[1] / "unit" / "light_mac.inc").write_text("\n".join(rows) + "\n")
sys.exit(1 if bad else 0)
