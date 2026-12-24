#!/bin/bash
# Прирост WindowServer от гирлянды на живом экране: с гирляндой / без / снова с.
# wsload.sh <путь к .app> [аргументы]
APP="$1"; shift
WS=$(pgrep -x WindowServer)
m(){ top -l 10 -s 2 -pid $WS -stats command,cpu | grep WindowServer | tail -8 | awk '{s+=$2} END {printf "%.1f", s/NR}'; }
pgrep -x Glowrim >/dev/null || { "$APP/Contents/MacOS/Glowrim" "$@" >/dev/null 2>&1 & sleep 6; }
a=$(m); P=$(pgrep -x Glowrim); c1=$(top -l 4 -s 2 -pid $P -stats cpu | tail -3 | awk '{s+=$1} END {printf "%.1f", s/NR}')
pkill -x Glowrim; sleep 2; b=$(m)
"$APP/Contents/MacOS/Glowrim" "$@" >/dev/null 2>&1 & sleep 6; c=$(m)
echo "WindowServer: с гирляндой $a%, без $b%, снова с $c%; прирост ≈ $(echo "($a+$c)/2-$b" | bc -l | xargs printf '%.1f')%; Warmwire $c1%"
