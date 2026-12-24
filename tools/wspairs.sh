#!/bin/bash
# Парный замер в одном процессе: приложение само прячет/показывает гирлянду каждые 25 с (-testToggle 25),
# считаем процессорное время WindowServer в каждом окне (с 2-й по 24-ю секунду), разности по парам.
# wspairs.sh <путь к .app> <пар> [аргументы приложения, напр. -testModel edison -testEnabled YES]
APP="$1"; N=${2:-12}; shift 2 2>/dev/null
WS=$(pgrep -x WindowServer)
cpu(){ ps -o cputime= -p $WS | awk -F'[:.]' '{ if (NF==4) print ($1*3600+$2*60+$3+$4/100); else print ($1*60+$2+$3/100) }'; }
pkill -x Glowrim; sleep 1; rm -f /tmp/warmwire-toggle.log
"$APP/Contents/MacOS/Glowrim" -testNoSettings YES -testToggle 25 "$@" >/dev/null 2>&1 &
T0=$(date +%s)
on=(); off=()
for ((k=0; k<2*N; k++)); do
  start=$((T0 + 25*k + 2)); while [ $(date +%s) -lt $start ]; do sleep 0.2; done
  a=$(cpu); sleep 22; b=$(cpu)
  v=$(echo "($b-$a)/22*100" | bc -l)
  if (( k % 2 == 0 )); then on+=($v); else off+=($v); fi
done
pkill -x Glowrim
python3 - "${on[*]}" "${off[*]}" <<'PY'
import sys, statistics as s
on=[float(x) for x in sys.argv[1].split()]; off=[float(x) for x in sys.argv[2].split()]
d=[a-b for a,b in zip(on,off)]
print("показана:", " ".join(f"{x:.1f}" for x in on))
print("спрятана:", " ".join(f"{x:.1f}" for x in off))
print("разности:", " ".join(f"{x:+.1f}" for x in d))
print(f"медиана прироста {s.median(d):.1f}% одного ядра, среднее {s.mean(d):.1f}%, пар {len(d)}")
PY
