#!/bin/bash
# Быстрые проверки логики: все файлы приложения, кроме main.swift, и все файлы tools/selfcheck/checks. Окна не показываются.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=.build/fastcheck; mkdir -p "$OUT"
source tools/ci/isolate.sh
swiftc -Onone -j2 -target "$(uname -m)-apple-macosx13.0" -module-name Warmwire $(ls Sources/Warmwire/*.swift | grep -v '/main.swift$') \
  tools/selfcheck/checks/*.swift -o "$OUT/fastcheck" "${ISOLATED[@]}"
cp Sources/Warmwire/Resources/* "$OUT/"
CODE=0
"$OUT/fastcheck" -testLang ru -migratedFromWarmwire YES || CODE=1
# Окно настроек отдельно. На машинах GitHub с Intel нет видеокарты, и SwiftUI падает внутри Metal. Пропуск только там и только с этим
# сообщением; любое другое падение остается сбоем.
W=0; "$OUT/fastcheck" -window YES -testLang ru -migratedFromWarmwire YES >"$OUT/window.log" 2>&1 || W=$?
cat "$OUT/window.log"
if [ "$W" != 0 ]; then
  if [ "$W" = 134 ] && [ "${GITHUB_ACTIONS:-}" = true ] && grep -q "MTLLoader.*Target device architecture is nil" "$OUT/window.log"; then
    echo "  не проверено  окно настроек: у этой машины нет видеокарты, SwiftUI падает внутри Metal"
  else echo "  СБОЙ  окно настроек: код $W"; CODE=1; fi
fi
exit $CODE
