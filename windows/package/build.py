"""Собирает архив автотеста: полная версия, установщик, тест и инструкции.

python3 windows/package/build.py <Glowrim.exe> <Glowrim-Setup.exe или -> <куда.zip>
"""
import hashlib
import re
import sys
import zipfile
from pathlib import Path

here = Path(__file__).resolve().parent
exe, setup, target = map(Path, sys.argv[1:4])
version = re.search(r"project\(Glowrim VERSION ([\d.]+)", (here.parent / "CMakeLists.txt").read_text(encoding="utf8"))[1]


def text(name, bom=True):
    data = (here / name).read_text(encoding="utf8").replace("{version}", version)
    if any(c in data for c in "\u0451\u0401"):
        raise ValueError(f"буква е с точками: {name}")
    if not bom:
        data.encode("ascii")  # cmd читается в любой кодировке
    # BOM нужен PowerShell 5.1 и его компилятору, иначе кириллица испортится.
    return (b"\xef\xbb\xbf" if bom else b"") + data.replace("\r\n", "\n").replace("\n", "\r\n").encode("utf8")


def check_ids():
    """Номера элементов окна в тесте обязаны совпадать с программой."""
    header = (here.parent / "core/form.hpp").read_text(encoding="utf8")
    want, number = {}, 0
    for item in re.search(r"namespace id \{\s*enum : int \{(.*?)\}", header, re.S)[1].split(","):
        name, _, value = (x.strip() for x in item.partition("="))
        number = int(value) if value else number + 1
        want[name] = number
    have = dict(re.findall(r"(\w+) = (\d+)", re.search(r"\$ids = @\{(.*?)\}", (here / "test/Checks.ps1").read_text(encoding="utf8"))[1]))
    wrong = [f"{n}: {v}, в программе {want.get(n)}" for n, v in have.items() if want.get(n) != int(v)]
    if wrong:
        raise ValueError("номера элементов разошлись: " + "; ".join(wrong))


check_ids()
files = {
    "README.html": text("README.html"),
    "AGENT.md": text("AGENT.md"),
    "CLAUDE.md": text("AGENT.md"),
    "Start-Test.cmd": text("Start-Test.cmd", bom=False),
    "Glowrim.exe": exe.read_bytes(),
    **({} if str(setup) == "-" else {"Glowrim-Setup.exe": setup.read_bytes()}),
    **{f"test/{n}": text(f"test/{n}") for n in ("Test.ps1", "Checks.ps1", "Harness.cs", "Pixels.cs", "Window.cs", "Video.cs")},
    **{f"license/{n}": text(f"license/{n}") for n in ("LICENSE", "NOTICE", "LICENSE-ART.md", "COMMERCIAL.md", "TRADEMARKS.md")},
}
files["SHA256SUMS.txt"] = "".join(f"{hashlib.sha256(d).hexdigest()}  {n}\r\n" for n, d in files.items()).encode()
target.parent.mkdir(parents=True, exist_ok=True)
with zipfile.ZipFile(target, "x", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for name, data in files.items():
        info = zipfile.ZipInfo(name, (2026, 12, 28, 9, 0, 0))
        info.compress_type = zipfile.ZIP_DEFLATED
        info.external_attr = 0o644 << 16
        z.writestr(info, data)
print(target.stat().st_size, hashlib.sha256(target.read_bytes()).hexdigest(), target)
