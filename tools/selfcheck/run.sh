#!/bin/bash
# Самопроверка без экрана: собирает исходники приложения (без main.swift) с проверкой и запускает.
# Ресурсы берутся из Sources/Warmwire/Resources через Bundle.main = папка с бинарем.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=.build/selfcheck; mkdir -p "$OUT"
source tools/ci/isolate.sh
SRC=$(ls Sources/Warmwire/*.swift | grep -v '/main.swift$')
cp tools/selfcheck/glowcheck.swift "$OUT/main.swift"   # верхнеуровневый код разрешен только в main.swift
swiftc -O -target "$(uname -m)-apple-macosx13.0" -module-name Warmwire $SRC "$OUT/main.swift" -o "$OUT/glowcheck" "${ISOLATED[@]}"
cp Sources/Warmwire/Resources/* "$OUT/" 2>/dev/null || true
"$OUT/glowcheck" -migratedFromWarmwire YES
