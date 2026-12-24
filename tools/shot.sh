#!/bin/bash
# Короткий тестовый запуск: запустить, снять экран, сразу закрыть.
# shot.sh <out.png> <wait-sec> [аргументы приложения...]
OUT="$1"; WAIT="$2"; shift 2
pkill -x Glowrim; sleep 0.3
"$(dirname "$0")/../build/Glowrim.app/Contents/MacOS/Glowrim" -testNoSettings YES "$@" >/tmp/ww/app.log 2>&1 &
PID=$!
sleep "$WAIT"
# QUIET=1: закрыть баннеры и алерты уведомлений перед снимком (NotificationCenter сразу перезапускается)
[ -n "${QUIET:-}" ] && { killall NotificationCenter 2>/dev/null; sleep 0.6; }
screencapture -x "$OUT"
kill $PID 2>/dev/null; wait $PID 2>/dev/null
exit 0
