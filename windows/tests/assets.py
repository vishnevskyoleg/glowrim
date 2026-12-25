"""Checks the artwork, the icon and the finished EXE. python3 windows/tests/assets.py <build folder> [Glowrim.exe]"""
from pathlib import Path
import re
import struct
import sys
from PIL import Image

LAYERS = ("base", "lights", "lightsL", "glow", "shadow")


def flags(data):
    """DllCharacteristics and DependentLoadFlags of a 64-bit EXE."""
    pe = struct.unpack_from("<I", data, 0x3C)[0]
    sections, optional = struct.unpack_from("<H", data, pe + 6)[0], pe + 24
    if data[pe:pe + 4] != b"PE\0\0" or struct.unpack_from("<H", data, optional)[0] != 0x20B:
        raise ValueError("Not a 64-bit EXE")
    table = optional + struct.unpack_from("<H", data, pe + 20)[0]
    config = struct.unpack_from("<I", data, optional + 112 + 10 * 8)[0]
    for i in range(sections):
        size, address, _, offset = struct.unpack_from("<IIII", data, table + i * 40 + 8)
        if config and address <= config < address + size:
            return struct.unpack_from("<H", data, optional + 70)[0], struct.unpack_from("<H", data, config - address + offset + 0x4E)[0]
    raise ValueError("The EXE has no load configuration")


def check(build, exe=None):
    rc = (build / "resources.rc").read_text(encoding="utf8")
    files = [Path(name) for name in re.findall(r'^\d+ RCDATA "([^"]+)"', rc, re.MULTILINE)]
    pieces = {f.name.removesuffix("-base.png") for f in files if f.name.endswith("-base.png") and not f.name.startswith("sign-")}
    want = {f"{p}-{layer}.png" for p in pieces for layer in LAYERS}
    want |= {f"sign-{s}-{layer}.png" for s in ("marquee-en", "neon-en", "wire-en", "wire-ru") for layer in ("base", "light")}
    if len(pieces) < 18 or {f.name for f in files if f.suffix == ".png"} != want or sum(f.suffix == ".jpg" for f in files) != 6:
        raise ValueError(f"Incomplete artwork: {len(pieces)} pieces, {len(files)} files")
    data = exe.read_bytes() if exe else None
    if data is not None:
        if data.count(b"PerMonitorV2</dpiAwareness>") != 1 or b'level="asInvoker"' not in data:
            raise ValueError("The EXE must carry exactly one manifest: per-monitor DPI, no administrator rights")
        dll, folder = flags(data)
        # High-entropy ASLR, ASLR, DEP and control flow guard; DLLs from System32 only.
        if dll & 0x4160 != 0x4160 or folder != 0x800:
            raise ValueError(f"Protection flags {dll:#x}, DLL search {folder:#x}")
    for path in files:
        if data is not None and path.read_bytes() not in data:
            raise ValueError(f"Not in the EXE: {path.name}")
        if path.suffix != ".png":
            continue
        with Image.open(path) as image:
            rgba = image.convert("RGBA")
        if path.stem.endswith(("-light", "-lights", "-lightsL", "-glow")):
            raw = rgba.tobytes()
            if any(max(raw[i:i + 3]) > raw[i + 3] for i in range(0, len(raw), 4) if raw[i:i + 4] != b"\0\0\0\0"):
                raise ValueError(f"Colour brighter than alpha: {path.name}")
        if path.stem.endswith("-base") and not path.stem.startswith("sign-") and rgba.getextrema()[3] != (0, 255):
            raise ValueError(f"Unexpected branch alpha: {path.name}")
    with Image.open(build / "Glowrim.ico") as ico:
        for side in (32, 64, 128, 256):
            if (side, side) not in ico.ico.sizes():
                raise ValueError(f"No {side}px icon")
            ico.ico.getimage((side, side)).load()
    print(f"OK: {len(pieces)} pieces in {len(files)} files, four icon sizes" + (", all inside the EXE, protection flags set" if data else ""))


if __name__ == "__main__":
    check(Path(sys.argv[1]), Path(sys.argv[2]) if len(sys.argv) > 2 else None)
