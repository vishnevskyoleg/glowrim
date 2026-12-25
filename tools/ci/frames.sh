#!/bin/bash
# Кадры гирлянды в папку $1 и проверка на числах. Окон на экране не показывает.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=.build/check-frames; mkdir -p "$OUT" "$1"
source tools/ci/isolate.sh
cp tools/ci/framecheck.swift "$OUT/main.swift"
swiftc -O -target "$(uname -m)-apple-macosx13.0" -module-name Warmwire $(ls Sources/Warmwire/*.swift | grep -v '/main.swift$') \
  tools/selfcheck/checks/Support.swift "$OUT/main.swift" -o "$OUT/framecheck" "${ISOLATED[@]}"
cp Sources/Warmwire/Resources/* "$OUT/"
"$OUT/framecheck" "$1" -testLang ru -migratedFromWarmwire YES
