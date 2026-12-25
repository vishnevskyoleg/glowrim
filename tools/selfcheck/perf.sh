#!/bin/bash
# test: skip рисует через Metal и грузит Mac, запускать вручную
# Замер скорости и памяти без окон (perfcheck.swift). Часы в копии исходников подменены, чтобы кадры повторялись.
#   perf.sh                 проверка: три одинаковых экрана делят картинки
#   perf.sh [--src папка исходников] [--screens 3] [--scale 2] [--model fir] [--modes 0,1] [--cycles 24] [--png папка]
set -euo pipefail
cd "$(dirname "$0")/../.."
SRC=Sources/Warmwire; TAG=now
if [ "${1:-}" = "--src" ]; then SRC="$2"; TAG="$(echo "$2" | cksum | cut -d' ' -f1)"; shift 2; fi
OUT=".build/perf-$TAG"
if [ "${PERF_REUSE:-0}" != 1 ] || [ ! -x "$OUT/perfcheck" ]; then
  rm -rf "$OUT"; mkdir -p "$OUT/src"
  for f in "$SRC"/*.swift; do case "$f" in */main.swift) ;; *) sed 's/CACurrentMediaTime/perfNow/g' "$f" > "$OUT/src/$(basename "$f")";; esac; done
  cp tools/selfcheck/perfcheck.swift "$OUT/src/main.swift"
  source tools/ci/isolate.sh
  swiftc -O -target "$(uname -m)-apple-macosx13.0" -module-name Warmwire "$OUT"/src/*.swift -o "$OUT/perfcheck" "${ISOLATED[@]}"
  cp "$SRC"/Resources/* "$OUT/"
fi
if [ $# -gt 0 ]; then "$OUT/perfcheck" "$@"; exit; fi
# без ключей: на трех одинаковых экранах должно быть столько же картинок, сколько на одном
"$OUT/perfcheck" --screens 1 --modes 3 --frames 30 | tee "$OUT/one.txt"
"$OUT/perfcheck" --screens 3 --modes 3 --frames 30 | tee "$OUT/three.txt"
images() { sed -n 's/.*в слоях \([0-9]*\) разных.*/\1/p' "$1"; }
one="$(images "$OUT/one.txt")"; three="$(images "$OUT/three.txt")"
if [ -n "$one" ] && [ "$one" = "$three" ]; then echo "  ок  картинок на одном и на трех экранах: ${one}"; echo "ИТОГ: ок"
else echo "  СБОЙ  картинок на одном экране ${one:-нет}, на трех ${three:-нет}"; echo "ИТОГ: сбоев 1"; exit 1; fi
