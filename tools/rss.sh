#!/bin/bash
# Память и CPU по моделям: rss.sh <app> [модели...] → «модель RSS_МБ footprint_МБ CPU%»
APP="$1"; shift
for m in "$@"; do
  pkill -x Glowrim; sleep 0.5
  "$APP/Contents/MacOS/Glowrim" -testNoSettings YES -backdropTest dark -testMode 8 -testModel $m -testSign 0 -testEnabled YES >/dev/null 2>&1 &
  P=$!; sleep 7
  R=$(ps -o rss= -p $P | awk '{printf "%.0f", $1/1024}')
  F=$(footprint $P 2>/dev/null | awk "/Footprint:/ {print \$(NF-5)}")
  C=$(top -l 4 -s 2 -pid $P -stats cpu | tail -3 | awk '{s+=$1} END {printf "%.1f", s/NR}')
  echo "$m $R $F $C"
  kill $P; wait $P 2>/dev/null
done
