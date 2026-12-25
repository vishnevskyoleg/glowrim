#!/bin/bash
# Проверка логики без экрана (logiccheck.swift). AppDelegate берется из main.swift без строк запуска приложения.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=.build/logiccheck; rm -rf "$OUT"; mkdir -p "$OUT"
sed -e '/^\/\/ Защита от второго экземпляра/,$d' -e 's/^final class AppDelegate/class AppDelegate/' Sources/Warmwire/main.swift > "$OUT/AppDelegate.swift"
cp tools/selfcheck/logiccheck.swift "$OUT/main.swift"
swiftc -Onone -target "$(uname -m)-apple-macosx13.0" -module-name Warmwire $(ls Sources/Warmwire/*.swift | grep -v '/main.swift$') \
  "$OUT/AppDelegate.swift" "$OUT/main.swift" -o "$OUT/logiccheck"
cp Sources/Warmwire/Resources/* "$OUT/"
python3 tools/selfcheck/echo_headers.py "$OUT/port" &
SRV=$!; trap 'kill $SRV 2>/dev/null || true' EXIT
for _ in $(seq 50); do [ -s "$OUT/port" ] && break; sleep 0.1; done
"$OUT/logiccheck" "http://127.0.0.1:$(cat "$OUT/port")/" -testLang ru
