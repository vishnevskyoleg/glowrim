#!/bin/bash
# Нагрузка: WindowServer без приложения и с ним; CPU и память самого приложения.
WS=$(pgrep -x WindowServer)
pkill -x Glowrim; sleep 1.5
echo "без приложения:"; top -l 8 -s 2 -pid $WS -stats command,cpu | grep WindowServer | tail -6 | awk '{s+=$2} END {printf "  WindowServer %.1f%%\n", s/NR}'
for m in "$@"; do
  "$(dirname "$0")/../build/Glowrim.app/Contents/MacOS/Glowrim" -testNoSettings YES -backdropTest dark -testMode $m -testModel ${MODEL:-spruce} -testEnabled YES >/dev/null 2>&1 &
  P=$!; sleep 5
  echo "режим $m:"; top -l 8 -s 2 -pid $WS -pid $P -stats command,cpu,mem | grep -E "WindowServer|Glowrim" | tail -12 | awk '{c[$1]+=$2; n[$1]++; m[$1]=$3} END {for (k in c) printf "  %s %.1f%% mem %s\n", k, c[k]/n[k], m[k]}'
  ps -o rss= -p $P | awk '{printf "  RSS %.0f MB\n", $1/1024}'
  kill $P; wait $P 2>/dev/null; sleep 1.5
done
echo "без приложения (повтор):"; top -l 8 -s 2 -pid $WS -stats command,cpu | grep WindowServer | tail -6 | awk '{s+=$2} END {printf "  WindowServer %.1f%%\n", s/NR}'
