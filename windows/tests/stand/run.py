#!/usr/bin/env python3
"""Приемка автотеста для Windows на Mac без окон, под PowerShell 7 с подставным нативным слоем. python3 -B run.py [готовый.zip]

PowerShell берется из PWSH или из PATH.

Без аргумента собирает пакет штатным build.py с пустышками вместо программ. С аргументом проверяет готовый архив.
"""
import concurrent.futures as cf, hashlib, json, os, re, shutil, subprocess, sys, tempfile, time, zipfile
from pathlib import Path
here = Path(__file__).resolve().parent
pwsh = os.environ.get("PWSH") or shutil.which("pwsh") or sys.exit("нужен PowerShell 7: PWSH=/путь/pwsh")
folder = tempfile.TemporaryDirectory(prefix="glowrim-stand-"); work = Path(folder.name).resolve()
bad = []
def check(ok, text):
    print(("прошло     " if ok else "НЕ ПРОШЛО  ") + text)
    if not ok: bad.append(text)
if len(sys.argv) > 1: pack = Path(sys.argv[1]).resolve()
else:
    pack = work / "package.zip"
    for n in ("Glowrim.exe", "Glowrim-Setup.exe"): (work / n).write_bytes(b"MZstub")
    subprocess.run([sys.executable, "-I", "-B", str(here.parents[1] / "package/build.py"), str(work / "Glowrim.exe"), str(work / "Glowrim-Setup.exe"), str(pack)], check=True, stdout=subprocess.DEVNULL)
print("пакет", pack.name, hashlib.sha256(pack.read_bytes()).hexdigest())

z = zipfile.ZipFile(pack); names = z.namelist()
check(len(names) == len(set(names)) and not [n for n in names if n.startswith("/") or ".." in n or "\\" in n], f"имена в архиве обычные, файлов {len(names)}")
check([n for n in names if n.lower().endswith((".cmd", ".bat"))] == ["Start-Test.cmd"], "один файл запуска")
sums = dict(reversed(l.split("  ", 1)) for l in z.read("SHA256SUMS.txt").decode().splitlines() if l)
check(set(sums) == set(names) - {"SHA256SUMS.txt"} and all(hashlib.sha256(z.read(n)).hexdigest() == h for n, h in sums.items()), "SHA-256 совпали у всех файлов")
cmd = z.read("Start-Test.cmd")
check(cmd.isascii() and cmd.count(b"\n") == cmd.count(b"\r\n"), "Start-Test.cmd в ASCII с CRLF")
check(all(z.read(n).startswith(b"\xef\xbb\xbf") for n in names if n.startswith("test/")), "у скриптов есть BOM для PowerShell 5.1")
private = re.compile(rb"/Users/\w+|@gmail|\.pdb\b")
hits = {n: sorted({m.group().decode("utf8", "replace") for m in private.finditer(z.read(n))}) for n in names}
check(not any(hits.values()), f"путей сборки и почты нет {({k: v for k, v in hits.items() if v}) or ''}")
check(not [n for n in names if not n.endswith(".exe") and re.search("[ёЁ]", z.read(n).decode("utf8"))], "в текстах нет буквы е с точками")

def play(case, selection="all"):
    root = work / case; zipfile.ZipFile(pack).extractall(root); home = root / "home"; (home / "Roaming").mkdir(parents=True)
    slow = here / "uninstall-slow.sh"
    env = {**os.environ, "STAND_CASE": case, "LOCALAPPDATA": str(home), "APPDATA": str(home / "Roaming"), "ProgramData": str(home), "STAND_UNINSTALL": str(slow), "POWERSHELL_TELEMETRY_OPTOUT": "1", **({"GLOWRIM_TEST_GUARD": "5"} if case == "hang" else {})}
    t = time.time()
    try: p = subprocess.run([pwsh, "-NoProfile", "-NonInteractive", "-File", str(here / "stand.ps1"), str(root), selection], env=env, capture_output=True, text=True, timeout=100); code = p.returncode; out = p.stdout + p.stderr
    except subprocess.TimeoutExpired as e: code = "таймаут"; out = str(e.stdout)
    if os.environ.get("STAND_LOGS"): Path(os.environ["STAND_LOGS"], f"{case}.txt").write_text(out)
    zips = sorted((root / "Result").glob("*.zip")); r = {"case": case, "code": code, "sec": time.time() - t, "zips": len(zips), "left": sorted(x.name for x in (root / "Result").iterdir())}
    r["trash"] = [str(x.relative_to(home)) for x in home.rglob("*") if x.is_file()]
    if zips:
        q = zipfile.ZipFile(zips[0]); r["names"] = q.namelist(); r["report"] = json.loads(q.read("report.json")); r["raw"] = "\n".join(q.read(n).decode("utf8", "replace") for n in q.namelist() if n.endswith((".json", ".txt", ".html")))
    return r

cases = [("nocompiler", "all"), ("blocked", "all"), ("esc-start", "all"), ("esc-mode", "all"), ("crash", "all"), ("hang", "all"), ("esc-setup", "finish"), ("esc-setup-early", "finish"), ("rate", "all"), ("saver", "all")]
with cf.ThreadPoolExecutor(6) as pool: done = list(pool.map(lambda c: play(*c), cases))
for r in done:
    c = r["case"]
    if "report" not in r: check(False, f"{c}: ZIP нет, код {r['code']}"); continue
    s, rows = r["report"]["summary"], r["report"]["checks"]
    print(f"--- {c}: {r['sec']:.1f} с, код {r['code']}, прошло {s['pass']}, не прошло {s['fail']}, не проверено {s['none']}. {r['report']['stop'] or ''}")
    if c != "hang": check(r["zips"] == 1 and not [x for x in r["left"] if x.startswith(("files-", "tmp"))], f"{c}: один ZIP, временных папок не осталось")
    check({"report.html", "report.json", "journal.txt"} <= set(r["names"]), f"{c}: отчет, журнал и JSON внутри")
    leak = sorted(set(re.findall(r"(?i)anton[\w-]*|testov", r["raw"])))
    check(not leak, f"{c}: личных данных нет {leak or ''}")
    if c in ("rate", "saver"):
        for x in rows:
            if x["name"].startswith("Режим ") or x["name"] == "Питание от батареи": print(f"    {x['status']}: {x['name']}. {x['detail']}")
    if c == "esc-setup": check(r["sec"] < 10, f"{c}: зависший деинсталлятор не держит отчет, вышло {r['sec']:.1f} с")
    if c == "esc-setup-early": check(not r["trash"], f"{c}: после остановки посреди установки программа убрана {r['trash'] or ''}")
r = subprocess.run([pwsh, "-NoProfile", "-File", str(here / "protect.ps1"), str(work / "blocked/test/Test.ps1")], capture_output=True, text=True, env={**os.environ, "USERPROFILE": ""})
for l in (r.stdout + r.stderr).splitlines(): check(not l.startswith("УТЕЧКА"), l)
by = {r["case"]: r for r in done}
def rows(c): return by[c].get("report", {}).get("checks", [])
check("report" in by["hang"] and by["hang"]["sec"] < 12 and "оборвался после части" in by["hang"]["report"]["stop"] and any(x["status"] == "прошло" for x in rows("hang")), f"hang: сторож закрыл зависший тест за {by['hang']['sec']:.1f} с, архив с пройденным остался")
revived = [i for i, x in enumerate(rows("crash")) if x["name"] == "Повторный запуск после сбоя"]
check(len(revived) == 1 and len(rows("crash")) > revived[0] + 10, "crash: программа запущена снова один раз, проверки продолжились")
check(all(not [x for x in rows(c) if x["group"] == "Установка"] for c in ("rate", "saver", "crash")), "обычный прогон ничего не устанавливает")
check(len([x for x in rows("rate") if x["name"].startswith("Режим ") and x["status"] == "прошло"]) == 8, "rate: восемь режимов проходят на 15 к/с от подставной сети")
check(len([x for x in rows("saver") if x["name"].startswith("Режим ") and x["status"] == "не прошло"]) >= 6, "saver: 10 к/с в шести живых режимах тест ловит")
check(any("не проверено" == x["status"] for x in rows("esc-mode")) and any("прошло" == x["status"] for x in rows("esc-mode")), "esc-mode: частичный результат сохранен")
print(f"\nИтог: замечаний {len(bad)}"); [print(" -", b) for b in bad]
sys.exit(bool(bad))
