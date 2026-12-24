"""Собирает архив автотеста. python3 windows/package/build.py <Glowrim.exe> <куда.zip>"""
import hashlib
import sys
import zipfile
from pathlib import Path

here = Path(__file__).resolve().parent
exe, target = Path(sys.argv[1]), Path(sys.argv[2])


def text(name, bom=True):
    data = (here / name).read_text(encoding="utf8")
    if any(c in data for c in "\u0451\u0401"):
        raise ValueError(f"буква е с точками: {name}")
    if not bom:
        data.encode("ascii")  # cmd читается в любой кодировке
    # BOM нужен PowerShell 5.1 и его компилятору, иначе кириллица испортится.
    return (b"\xef\xbb\xbf" if bom else b"") + data.replace("\r\n", "\n").replace("\n", "\r\n").encode("utf8")


files = {
    "README.html": text("README.html"),
    "CLAUDE.md": text("AGENT.md"),
    "AGENTS.md": text("AGENT.md"),
    "Start-Test.cmd": text("Start-Test.cmd", bom=False),
    "Glowrim.exe": exe.read_bytes(),
    "test/Test.ps1": text("test/Test.ps1"),
    "test/Harness.cs": text("test/Harness.cs"),
    "test/Pixels.cs": text("test/Pixels.cs"),
    "manual/input.html": text("manual/input.html"),
    **{f"license/{n}": text(f"license/{n}") for n in ("LICENSE", "NOTICE", "LICENSE-ART.md", "COMMERCIAL.md", "TRADEMARKS.md")},
}
files["SHA256SUMS.txt"] = "".join(f"{hashlib.sha256(d).hexdigest()}  {n}\r\n" for n, d in files.items()).encode()
target.parent.mkdir(parents=True, exist_ok=True)
with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for name, data in files.items():
        info = zipfile.ZipInfo(name, (2026, 12, 25, 12, 0, 0))
        info.compress_type = zipfile.ZIP_DEFLATED
        info.external_attr = 0o644 << 16
        z.writestr(info, data)
print(target.stat().st_size, hashlib.sha256(target.read_bytes()).hexdigest(), target)
