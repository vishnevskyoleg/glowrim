#!/bin/bash
# Одна проверка несколько раз подряд, чтобы поймать случайный сбой: tools/ci/repeat.sh <имя> <сколько>
# Проходят все повторы, даже после сбоя. Любой сбой валит всю команду и печатает свой журнал целиком.
set -uo pipefail
cd "$(dirname "$0")/../.."
NAME="$1"; N="${2:-5}"; KEEP=".build/test/repeat"; mkdir -p "$KEEP"; BAD=0
for i in $(seq "$N"); do
  if OUTPUT="$(env -u GITHUB_STEP_SUMMARY -u GITHUB_ACTIONS tools/test.sh "$NAME" 2>&1)"; then R=ок; else R=СБОЙ; BAD=$((BAD + 1)); fi
  cp ".build/test/$NAME.log" "$KEEP/$NAME-$i.log" 2>/dev/null || true
  echo "$R  $NAME, повтор $i из $N"
  grep -E ', попытка [0-9]' "$KEEP/$NAME-$i.log" 2>/dev/null || true      # шаг прошел не с первого раза: это видно и в зеленом прогоне
  if [ "$R" = СБОЙ ]; then echo "$OUTPUT"; echo "--- журнал повтора $i"; cat "$KEEP/$NAME-$i.log"; echo "--- конец журнала"; fi
done
[ -z "${GITHUB_STEP_SUMMARY:-}" ] || echo "$NAME подряд: сбоев $BAD из $N" >>"$GITHUB_STEP_SUMMARY"
[ "$BAD" = 0 ] && echo "ИТОГ: ок, $N из $N" || { echo "ИТОГ: сбоев $BAD из $N"; exit 1; }
