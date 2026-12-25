#!/bin/bash
# Файлы репозитория: картинки моделей на месте, версии согласованы, личных путей и закрытых API нет.
set -uo pipefail
cd "$(dirname "$0")/../.."
BAD=0
ok() { echo "  ок    $1"; }
no() { echo "  СБОЙ  $1"; BAD=$((BAD + 1)); }
R=Sources/Warmwire/Resources

python3 - "$R" <<'PY' && ok "картинки моделей: все на месте, размеры совпадают с assets.json" || no "картинки моделей"
import json, struct, sys
from pathlib import Path
root = Path(sys.argv[1]); d = json.loads((root / "assets.json").read_text()); bad = []; n = 0
def size(p):
    b = p.read_bytes()[:24]
    return struct.unpack(">II", b[16:24]) if b[:8] == b"\x89PNG\r\n\x1a\n" else None
for m in d["models"]:
    for piece in m["strips"] + [x for x in (m.get("end"), m.get("corner")) if x]:
        name = piece["name"]
        for part in ("base", "glow", "shadow", "lights", "lightsL"):
            p = root / f"{name}-{part}.png"
            if not p.exists():
                if part != "lightsL": bad.append(f"нет {p.name}")     # без lightsL программа берет обычные ядра
                continue
            n += 1; s = size(p)
            if not s: bad.append(f"не PNG: {p.name}"); continue
            if part == "base" and s != (piece["width"], piece["height"]): bad.append(f"{p.name}: {s}, в assets.json {piece['width']}x{piece['height']}")
            rects = {"lights": ("core", "ember"), "lightsL": ("lcore",)}.get(part, ())
            for i, sp in enumerate(piece["sprites"]):
                for k in rects:
                    x, y, w, h = sp[k]
                    if x < 0 or y < 0 or w < 1 or h < 1 or x + w > s[0] or y + h > s[1]: bad.append(f"{p.name}: огонь {i} {k} вне атласа")
    ids = [x["id"] for x in d["models"]]
print(f"  моделей {len(d['models'])}, картинок {n}")
if len(set(ids)) != len(ids) or not ids: bad.append("модели повторяются или пусты")
for b in bad[:20]: print("  ", b)
sys.exit(1 if bad or n == 0 else 0)
PY

for f in updates.json $R/assets.json $R/sign.json; do python3 -m json.tool "$f" >/dev/null && ok "$f читается" || no "$f не читается"; done
bash -n build.sh && bash -n release/make-release.sh && ok "скрипты сборки без синтаксических ошибок" || no "скрипты сборки"

V="$(sed -n 's/^VERSION="\([^"]*\)".*/\1/p' build.sh | head -1)"
grep -qF "## [$V]" CHANGELOG.md && ok "версия $V есть в CHANGELOG" || no "версии $V нет в CHANGELOG"

if git rev-parse --git-dir >/dev/null 2>&1; then
  # сам образец в поиск не попадает: буквы в скобках
  HITS="$(git grep -nIE '/[U]sers/[a-z]|[g]mail\.com' -- . || true)"
  [ -z "$HITS" ] && ok "личных путей и почт нет" || { echo "$HITS" | head; no "личные пути или почта"; }
fi
# Ключи словаря открытой CGSessionCopyCurrentDictionary: не вызов. Второй Apple не описывает; без него блокировка просто не заметна.
HITS="$(grep -rnE 'CG[V]irtualDisplay|dlsym\(|NSClassFromString|CGS[A-Z][a-z]+[A-Z]|_AX' Sources --include='*.swift' | grep -vE 'd\["kCGSSessionOnConsoleKey"\].*d\["CGSSessionScreenIsLocked"\]' || true)"
[ -z "$HITS" ] && ok "закрытых API в программе нет" || { echo "$HITS"; no "закрытые API в программе"; }
[ "$BAD" = 0 ] && echo "ИТОГ: ок" || { echo "ИТОГ: сбоев $BAD"; exit 1; }
