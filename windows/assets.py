"""Writes models.inc, resources.rc and Glowrim.ico from the Mac artwork at build time.

python3 windows/assets.py <build folder>
The app needs no Python. Resource ids: piece + layer, pieces start at 1000 with a step of 10,
layers are base, lights, lightsL, glow, shadow; model previews are 900 + model number,
signs are 800 + 10 * number, then base and light.
"""
import json
from pathlib import Path
import struct
import sys

resources = Path(__file__).resolve().parents[1] / "Sources/Warmwire/Resources"
layers = ("base", "lights", "lightsL", "glow", "shadow")
signs = ("marquee-en", "neon-en", "wire-en", "wire-ru")  # see signResource in core/sign.cpp
models = ("fir", "cedar", "spruce", "snowsilver", "whitesnow", "sprucecluster")  # order of enum Model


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
        header += struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(block), offset)
        offset += len(block)
    path.write_bytes(header + b"".join(png.values()))


def png_size(path):
    with path.open("rb") as f:
        data = f.read(24)
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(path)
    return struct.unpack(">II", data[16:])


def generate(out):
    source = json.loads((resources / "assets.json").read_text(encoding="utf8"))
    if source["hOut"] != 270:
        raise ValueError("hOut changed, update pieceHeight in core/models.hpp")
    known = {m["id"]: m for m in source["models"]}
    if set(known) != set(models):
        raise ValueError("The list of models changed, update enum Model")
    code = ["namespace glow::generated {"]
    rc = ["#pragma code_page(65001)"]
    table, next_id = [], 1000

    def rect(r):
        return "{" + ", ".join(map(str, r)) + "}"

    def piece(p):
        nonlocal next_id
        name, var, number = p["name"], p["name"].replace("-", "_"), next_id
        next_id += 10
        size = {}
        for i, layer in enumerate(layers):
            path = resources / f"{name}-{layer}.png"
            size[layer] = png_size(path)
            rc.append(f'{number + i} RCDATA "{path.as_posix()}"')
        if size["base"] != (p["width"], p["height"]):
            raise ValueError(name)
        code.append(f"inline constexpr Sprite {var}[] = {{")
        for s in p["sprites"]:
            for r, atlas in ((s["ember"], "lights"), (s["core"], "lights"), (s["lcore"], "lightsL")):
                x, y, w, h = r
                if min(x, y) < 0 or min(w, h) <= 0 or x + w > size[atlas][0] or y + h > size[atlas][1]:
                    raise ValueError((name, r))
            off, loff = s.get("coreOff") or [0, 0], s.get("lcoreOff") or [0, 0]
            code.append(f'    {{{s["x"]}, {s["y"]}, {s["origin"][0]}, {s["origin"][1]}, {rect(s["core"])}, {rect(s["ember"])}, '
                        f'{off[0]}, {off[1]}, {rect(s["lcore"])}, {loff[0]}, {loff[1]}, {s["family"]}}},')
        code.append("};")
        return (f'{{{number}, "{name}", {p["width"]}, {p["height"]}, {p["shadowPad"]}, {p["glowPad"]}, '
                f'{p.get("overlap") or 0}, {p.get("arm") or 0}, {var}}}')

    for index, key in enumerate(models):
        m = known[key]
        corner, end, strips = piece(m["corner"]), piece(m["end"]), [piece(s) for s in m["strips"]]
        code.append(f"inline constexpr PieceInfo {key}Strips[] = {{" + ",\n    ".join(strips) + "};")
        table.append(f'    {{Model({index}), "{key}", {corner}, {end}, {key}Strips}},')
        rc.append(f'{900 + index} RCDATA "{(resources / f"preview-{key}.jpg").as_posix()}"')
    sizes = json.loads((resources / "sign.json").read_text(encoding="utf8"))
    code.append("struct SignInfo { int id, width, height, pad, signWidth; };")
    code.append("inline constexpr SignInfo signs[] = {")
    for index, name in enumerate(signs):
        s, number = sizes[name], 800 + 10 * index
        for i, layer in enumerate(("base", "light")):
            path = resources / f"sign-{name}-{layer}.png"
            if png_size(path) != (s["width"], s["height"]):
                raise ValueError(name)
            rc.append(f'{number + i} RCDATA "{path.as_posix()}"')
        code.append(f'    {{{number}, {s["width"]}, {s["height"]}, {s["pad"]}, {s["signWidth"]}}},')
    code.append("};")
    code += ["inline constexpr ModelInfo models[] = {", *table, "};", "}"]
    out.mkdir(exist_ok=True, parents=True)
    icon = out / "Glowrim.ico"
    write_icon(icon)
    rc.append(f'1 ICON "{icon.as_posix()}"')
    (out / "models.inc").write_text("\n".join(code) + "\n", encoding="utf8")
    rc.append(f'980 RCDATA "{(resources / "flakes3.png").as_posix()}"')
    (out / "resources.rc").write_text("\n".join(rc) + "\n", encoding="utf8")


if __name__ == "__main__":
    generate(Path(sys.argv[1]))
