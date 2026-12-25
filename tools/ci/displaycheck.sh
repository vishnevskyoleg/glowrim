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
swiftc -O -target "$(uname -m)-apple-macosx13.0" -import-objc-header tools/ci/VirtualDisplay.h tools/ci/panelrules.swift "$OUT/main.swift" -o "$OUT/displaycheck"
if [ "${1:-}" = "--build" ]; then echo "ИТОГ: ок, собрано и не запускалось"; exit 0; fi
mkdir -p "$2"
"$OUT/displaycheck" "$1" "$2"
