#!/bin/bash
# Проверка правил для окон на числах. Окон и мониторов не создает.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=.build/check-rules; mkdir -p "$OUT"
cp tools/ci/rulescheck.swift "$OUT/main.swift"
swiftc -Onone tools/ci/panelrules.swift "$OUT/main.swift" -o "$OUT/rulescheck"
"$OUT/rulescheck"
