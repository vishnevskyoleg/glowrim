"""Packs the check for people: GlowrimCheck.exe and Glowrim.exe into one ZIP with one thing to start.

python3 -I -B build.py GlowrimCheck.exe Glowrim.exe out.zip    Never overwrites. The same input gives the same ZIP.
"""
import hashlib, pathlib, sys, zipfile
check, glowrim, out = map(pathlib.Path, sys.argv[1:4])
repo = pathlib.Path(__file__).resolve().parents[2]
for exe in (check, glowrim):
    if exe.read_bytes()[:2] != b"MZ":
        raise SystemExit(f"{exe.name} is not a Windows program")
program = glowrim.read_bytes()
readme = """Проверка Glowrim

1. Распакуйте архив целиком.
2. Запустите «Проверить Glowrim.exe».
3. Через полторы минуты откроется папка с выделенным файлом Glowrim-result. Перешлите его.

Esc останавливает проверку в любой момент, файл с результатом все равно сохранится.
Ничего не устанавливается, права администратора и интернет не нужны. Экран не записывается.
""".replace("\n", "\r\n")
files = {
    "Проверить Glowrim.exe": check.read_bytes(),
    "Сначала прочтите.txt": b"\xef\xbb\xbf" + readme.encode(),
    "Glowrim/Glowrim.exe": program,
    "Glowrim/SHA256.txt": f"{hashlib.sha256(program).hexdigest()}  Glowrim.exe\r\n".encode(),
}
for name in ("LICENSE", "COMMERCIAL.md", "NOTICE", "LICENSE-ART.md", "TRADEMARKS.md"):
    files[f"Glowrim/license/{name}"] = (repo / "windows/package/license" / name).read_bytes()
with zipfile.ZipFile(out, "x", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for name, data in files.items():
        info = zipfile.ZipInfo("Проверка Glowrim/" + name, (2026, 12, 28, 0, 0, 0))
        info.compress_type = zipfile.ZIP_DEFLATED
        info.create_system = 0  # Explorer keeps Unix rights out of it
        z.writestr(info, data)
print(out.name, out.stat().st_size, hashlib.sha256(out.read_bytes()).hexdigest())
