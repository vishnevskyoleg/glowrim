#!/bin/bash
# test: skip замер без порогов, запускать вручную
# Замер скорости и памяти без окон (perfcheck.swift). Часы в копии исходников подменены, чтобы кадры повторялись.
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
"$OUT/perfcheck" "$@"
