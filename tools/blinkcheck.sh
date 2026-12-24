#!/bin/bash
# Самопроверка мигания: для режима снимает 12 кадров верхнего края с шагом 0,2 с.
# blinkcheck.sh <mode-int> <outdir>
MODE=$1; OUT=$2; mkdir -p "$OUT"
pkill -x Glowrim; sleep 0.3
"$(dirname "$0")/../build/Glowrim.app/Contents/MacOS/Glowrim" -testNoSettings YES -backdropTest dark -testMode $MODE -testModel ${MODEL:-spruce} -testSign 0 -testEnabled YES >/dev/null 2>&1 &
PID=$!
sleep ${WAIT:-4.5}
[ -n "${QUIET:-}" ] && { killall NotificationCenter 2>/dev/null; sleep 0.6; }
for i in $(seq -w 0 11); do
  screencapture -x "$OUT/full-m${MODE}-f$i.png" &
  sleep 0.2
done
wait %2 2>/dev/null; sleep 0.5
kill $PID 2>/dev/null; wait $PID 2>/dev/null
# обрезка до верхней полосы (0,34)–(1728,144) pt → px ×2
python3 -c "
import glob
from PIL import Image
for f in glob.glob('$OUT/full-m${MODE}-f*.png'):
    Image.open(f).crop((0,68,3456,288)).save(f.replace('full-',''))
" && rm -f "$OUT"/full-m${MODE}-f*.png
exit 0
