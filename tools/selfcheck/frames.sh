#!/bin/bash
# Кадры гирлянды без экрана: $1 папка, $2 фильтр через запятую (модель, экран, dark/light), $3 толщина 0…2.
set -euo pipefail
OUTDIR="$(mkdir -p "$1" && cd "$1" && pwd)"
cd "$(dirname "$0")/../.."
OUT=.build/frames; mkdir -p "$OUT"
SRC=$(ls Sources/Warmwire/*.swift | grep -v '/main.swift$')
cp tools/selfcheck/frames.swift "$OUT/main.swift"
swiftc -O -target "$(uname -m)-apple-macosx13.0" -module-name Warmwire $SRC "$OUT/main.swift" -o "$OUT/frames"
cp Sources/Warmwire/Resources/* "$OUT/"
"$OUT/frames" "$OUTDIR" "${2:-}" "${3:-1}" -testRun   # -testRun: настройки пользователя не записываются
