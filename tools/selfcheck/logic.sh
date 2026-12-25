#!/bin/bash
# Проверка логики без экрана (logiccheck.swift). Собираются все файлы приложения, кроме main.swift.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=.build/logiccheck; rm -rf "$OUT"; mkdir -p "$OUT"
source tools/ci/isolate.sh
cp tools/selfcheck/logiccheck.swift "$OUT/main.swift"
swiftc -Onone -target "$(uname -m)-apple-macosx13.0" -module-name Warmwire $(ls Sources/Warmwire/*.swift | grep -v '/main.swift$') \
  "$OUT/main.swift" -o "$OUT/logiccheck" "${ISOLATED[@]}"
cp Sources/Warmwire/Resources/* "$OUT/"
T0=$SECONDS
python3 tools/selfcheck/echo_headers.py "$OUT/port" 2>"$OUT/server.log" &
SRV=$!; trap 'kill $SRV 2>/dev/null || true; forget_settings' EXIT
# Python на медленной машине стартует дольше 5 с: ждем файл с портом до 60 с. Без сервера проверка запроса невозможна, это сбой.
while [ ! -s "$OUT/port" ]; do
  if ! kill -0 $SRV 2>/dev/null; then echo "СБОЙ  локальный сервер завершился, порта нет"; cat "$OUT/server.log"; exit 1; fi
  if [ $((SECONDS - T0)) -ge 60 ]; then echo "СБОЙ  локальный сервер не поднялся за 60 с"; cat "$OUT/server.log"; exit 1; fi
  sleep 0.1
done
echo "локальный сервер поднялся за $((SECONDS - T0)) с"
"$OUT/logiccheck" "http://127.0.0.1:$(cat "$OUT/port")/" -testLang ru -migratedFromWarmwire YES
