#!/bin/bash
# Приложение с настоящими окнами и виртуальными мониторами. Только на машине GitHub Actions: меняет мониторы и показывает окна.
#   tools/ci/displaycheck.sh <Glowrim.app> <папка отчета>
#   tools/ci/displaycheck.sh --build        → только собрать, ничего не запуская
set -euo pipefail
cd "$(dirname "$0")/../.."
if [ "${1:-}" != "--build" ] && { [ "${GITHUB_ACTIONS:-}" != "true" ] || [ "${RUNNER_ENVIRONMENT:-}" != "github-hosted" ]; }; then
  echo "Отказ: эта проверка запускается только на машине GitHub Actions."; exit 64
fi
OUT=.build/check-displays; mkdir -p "$OUT"
cp tools/ci/displaycheck.swift "$OUT/main.swift"
swiftc -O -target "$(uname -m)-apple-macosx13.0" -import-objc-header tools/ci/VirtualDisplay.h tools/ci/panelrules.swift "$OUT/main.swift" -o "$OUT/displaycheck" 2>"$OUT/displaycheck.log" || { cat "$OUT/displaycheck.log"; exit 1; }
source tools/ci/isolate.sh
mkdir -p "$OUT/switch"; cp tools/ci/switchcheck.swift "$OUT/switch/main.swift"
swiftc -O -target "$(uname -m)-apple-macosx13.0" -module-name Warmwire $(ls Sources/Warmwire/*.swift | grep -v '/main.swift$') \
  "$OUT/switch/main.swift" -o "$OUT/switch/switchcheck" "${ISOLATED[@]}"
if [ "${1:-}" = "--build" ]; then echo "ИТОГ: ок, собрано и не запускалось"; exit 0; fi
mkdir -p "$2"
CODE=0
# Машины GitHub включают «Уменьшить движение», и огни там стоят. Выключаем только здесь: выше есть отказ для любой другой машины.
defaults write com.apple.universalaccess reduceMotion -bool false || echo "«Уменьшить движение» выключить не дали"
echo "«Уменьшить движение»: $(defaults read com.apple.universalaccess reduceMotion 2>/dev/null || echo неизвестно)"
cp Sources/Warmwire/Resources/* "$OUT/switch/"
echo "Выключатель"
"$OUT/switch/switchcheck" -migratedFromWarmwire YES 2>&1 | tee "$2/выключатель.txt" || CODE=1
echo "Окна и мониторы"
"$OUT/displaycheck" "$1" "$2" "$PWD/$OUT/switch/switchcheck" || CODE=1
exit $CODE
