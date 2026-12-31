#!/bin/bash
# Рисует окно настроек, приветствие и меню вне экрана в папку $1. Дальше можно -testLang en.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=.build/selfcheck; mkdir -p "$OUT" "$1"
SRC=$(ls Sources/Warmwire/*.swift | grep -v '/main.swift$')
mkdir -p "$OUT/ui"; cp tools/selfcheck/render_ui.swift "$OUT/ui/main.swift"
swiftc -O -target "$(uname -m)-apple-macosx13.0" -module-name Warmwire $SRC "$OUT/ui/main.swift" -o "$OUT/render_ui"
cp Sources/Warmwire/Resources/* "$OUT/" 2>/dev/null || true
"$OUT/render_ui" "$1" "${@:2}"
for lang in ru en; do
  "$OUT/render_ui" --check-header -testLang "$lang"
done
