#!/bin/bash
# Быстрые проверки логики: все файлы приложения, кроме main.swift, и все файлы tools/selfcheck/checks. Окна не показываются.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=.build/fastcheck; mkdir -p "$OUT"
source tools/ci/isolate.sh
swiftc -Onone -j2 -target "$(uname -m)-apple-macosx13.0" -module-name Warmwire $(ls Sources/Warmwire/*.swift | grep -v '/main.swift$') \
  tools/selfcheck/checks/*.swift -o "$OUT/fastcheck" "${ISOLATED[@]}"
cp Sources/Warmwire/Resources/* "$OUT/"
"$OUT/fastcheck" -testLang ru -migratedFromWarmwire YES
