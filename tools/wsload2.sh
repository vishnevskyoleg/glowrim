#!/bin/bash
# Прирост нагрузки WindowServer: 3 чередования по 20 с «без гирлянды» / «с гирляндой»,
# по приращению процессорного времени WindowServer (ps cputime). wsload2.sh <путь к .app> [аргументы]
APP="$1"; shift
WS=$(pgrep -x WindowServer)
cpu(){ ps -o cputime= -p $WS | awk -F'[:.]' '{ if (NF==4) print ($1*3600+$2*60+$3+$4/100); else print ($1*60+$2+$3/100) }'; }
span(){ local a=$(cpu); sleep 20; local b=$(cpu); echo "($b-$a)/20*100" | bc -l; }
offs=(); ons=()
for i in 1 2 3; do
  pkill -x Glowrim; sleep 3; offs+=($(span))
  "$APP/Contents/MacOS/Glowrim" -testNoSettings YES "$@" >/dev/null 2>&1 & sleep 5; ons+=($(span))
done
printf 'без гирлянды: '; printf '%.1f%% ' "${offs[@]}"; echo
printf 'с гирляндой:  '; printf '%.1f%% ' "${ons[@]}"; echo
python3 -c "import statistics as s,sys; a=[float(x) for x in sys.argv[1].split()]; b=[float(x) for x in sys.argv[2].split()]; print(f'медиана без {s.median(a):.1f}%, с {s.median(b):.1f}%, прирост {s.median(b)-s.median(a):.1f}% одного ядра')" "${offs[*]}" "${ons[*]}"
