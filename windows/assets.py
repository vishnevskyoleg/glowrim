"""Extract two pieces from Glowrim at build time. No Python dependency at runtime."""
import json
from pathlib import Path
import struct
import sys

resources = Path(__file__).resolve().parents[1] / "Sources/Warmwire/Resources"
layers = ("base", "lights", "glow", "shadow")


def write_icon(path):
    # Keep the original PNG data from the Mac icon, including transparency.
    data = (resources / "AppIcon.icns").read_bytes()
    pos, png = 8, {}
    while pos < len(data):
        length = struct.unpack_from(">I", data, pos + 4)[0]
        if length < 8 or pos + length > len(data):
            raise ValueError("Invalid ICNS block")
        block = data[pos + 8:pos + length]
        pos += length
        if block.startswith(b"\x89PNG"):
            w, h = struct.unpack_from(">II", block, 16)
            if w == h and w <= 256:
                png[w] = block
    if not png:
        raise ValueError("No PNG icons")
    header = struct.pack("<HHH", 0, 1, len(png))
    offset = 6 + 16 * len(png)
    for size, block in png.items():
        header += struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32,
                              len(block), offset)
        offset += len(block)
    path.write_bytes(header + b"".join(png.values()))


def generate(out):
    models = json.loads((resources / "assets.json").read_text(encoding="utf8"))["models"]
    spruce = next(m for m in models if m["id"] == "spruce")
    corner, strip = spruce["corner"], spruce["strips"][0]
    header = ["#pragma once", '#include "scene.hpp"', "namespace scene {"]
    rc = ["#pragma code_page(65001)"]
    for name, piece, first_id in (("corner", corner, 101), ("strip", strip, 105)):
        w, h = piece["width"], piece["height"]
        for idx, suffix in enumerate(layers):
            path = resources / (piece["name"] + "-" + suffix + ".png")
            with path.open("rb") as f:
                data = f.read(24)
            if data[:8] != b"\x89PNG\r\n\x1a\n":
                raise ValueError(path)
            size = struct.unpack(">II", data[16:])
            if suffix == "base" and size != (w, h):
                raise ValueError(path)
            if suffix == "lights":
                aw, ah = size
            rc.append(f'{first_id + idx} RCDATA "{path.as_posix()}"')

        header.append(f"inline constexpr Bulb {name}Bulbs[] = {{")
        for sp in piece["sprites"]:
            for rect in (sp["ember"], sp["core"]):
                x, y, rw, rh = rect
                if min(x, y) < 0 or min(rw, rh) <= 0 or x + rw > aw or y + rh > ah:
                    raise ValueError(rect)
            fields = [*sp["origin"], *sp["coreOff"], sp["family"]]
            for rect in (sp["ember"], sp["core"]):
                fields.append("{" + ", ".join(map(str, rect)) + "}")
            header.append("    {" + ", ".join(map(str, fields)) + "},")
        header.append("};")
        left = 0 if name == "corner" else corner["arm"] - strip["overlap"]
        header.append(f'inline constexpr Piece {name}{{{first_id}, {left}, {w}, {h}, '
                      f'{piece["glowPad"]}, {piece["shadowPad"]}, {name}Bulbs}};')
    header.append("}")
    out.mkdir(exist_ok=True, parents=True)
    icon = out / "Glowrim.ico"
    write_icon(icon)
    rc.append(f'1 ICON "{icon.as_posix()}"')
    (out / "pieces.hpp").write_text("\n".join(header) + "\n", encoding="utf8")
    (out / "pieces.rc").write_text("\n".join(rc) + "\n", encoding="utf8")


if __name__ == "__main__":
    generate(Path(sys.argv[1]))
