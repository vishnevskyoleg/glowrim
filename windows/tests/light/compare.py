"""Runs both light programs built by mac.sh and compares every lamp and glow bucket in every frame.

Also writes tests/unit/light_mac.inc: a sample of the Mac frames for the test that runs on Windows.
"""
import subprocess
import sys
from pathlib import Path
import numpy as np

out = Path(sys.argv[1])
MODES = {3: "twinkle", 0: "steady", 6: "candle", 1: "breathe", 4: "wave", 5: "sparks", 2: "chase", 8: "festive"}
LAMPS, BUCKETS = 240, 30


def run(name, runs):
    subprocess.run([out / name, out / f"{name}.bin"] + [",".join(map(str, r)) for r in runs], check=True)
    return np.minimum(np.fromfile(out / f"{name}.bin", np.float32), 1)  # Core Animation clamps the opacity as well


# mode, speed, perimeter, frames a second, frames, lamps, light up in a wave
runs = []
for mode in MODES:
    for speed in range(3):
        if mode == 8 and speed == 2:
            continue  # fewer sparks on Windows on purpose, see the flash limit in light.cpp
        # 1080p and 2160p at 100%. Other sizes too, except festive: there the Windows block length fits the perimeter.
        for size in (6000, 12000) if mode == 8 else (6000, 8000, 4551):
            runs.append((mode, speed, size, 15, 2000, LAMPS, 1))
    runs.append((mode, 1, 6000, 10, 1000, LAMPS, 0))
runs.append((8, 1, 6000, 15, 9300, LAMPS, 0))  # past ten minutes, the depth is halved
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
            min(w[4], float(a[90:].min())), max(w[5], float(a[90:].max()))]
print("mode      max diff  mean diff  values      over   range on the Mac")
for name, w in worst.items():
    print(f"{name:9} {w[0]:.1e}   {w[1] / w[2]:.1e}   {w[2]:>9}  {w[3]:>5}   {w[4]:.3f}..{w[5]:.3f}")

short = [(mode, 1, 6000, 15, 1480, 24, 1) for mode in MODES]
sample = run("mac", short).reshape(8, 1480, -1)[:, ::37]
rows = ["// Brightness x 10000 from the real Mac code. Written by tests/light/compare.py, do not edit.",
        "// 8 modes in the order of orderedModes, 40 frames each (every 37th at 15 a second), 24 lamps and 3 buckets."]
rows += [",".join(str(int(round(v * 10000))) for v in frame) + "," for mode in sample for frame in mode]
(Path(__file__).parents[1] / "unit" / "light_mac.inc").write_text("\n".join(rows) + "\n")
sys.exit(1 if any(w[3] for w in worst.values()) else 0)
