#!/bin/bash
# Нагрузка уже запущенной гирлянды: CPU программы и WindowServer, память. Ничего не запускает и не закрывает.
#   tools/cpu.sh [секунд, сначала 20]
# Сравнить две версии кода без окон на экране: tools/selfcheck/perf.sh
set -euo pipefail
SEC="${1:-20}"
P=$(pgrep -x Glowrim | head -1) || { echo "Glowrim не запущен"; exit 1; }
WS=$(pgrep -x WindowServer | head -1)
top -l $((SEC / 2 + 1)) -s 2 -pid "$WS" -pid "$P" -stats pid,cpu | awk -v p="$P" -v w="$WS" '
  $1 == p || $1 == w { if (seen[$1]++) { c[$1] += $2; n[$1]++ } }      # первый замер top всегда неполный
  END { printf "Glowrim %.1f%% CPU\nWindowServer %.1f%% CPU (вместе со всеми окнами)\n", c[p] / n[p], c[w] / n[w] }'
footprint "$P" 2>/dev/null | grep -m1 -i "footprint:" || true
