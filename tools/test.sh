#!/bin/bash
# Все проверки одной командой. Окон на экране не показывает, приложение не запускает.
#   tools/test.sh            → быстрые: файлы, правила окон, логика
#   tools/test.sh slow       → долгие: сборка под обе архитектуры, свет, кадры интерфейса
#   tools/test.sh all        → все подряд
#   tools/test.sh list       → список
#   tools/test.sh <имя>...   → выбранные
# Новая проверка: файл tools/selfcheck/<имя>.sh, код выхода 0 при успехе. Она подхватится сама;
# строка «# test: slow» в файле относит ее к долгим, «# test: skip <причина>» убирает из общего запуска.
# Журналы: .build/test/<имя>.log. Кадры: .build/test/frames.
set -uo pipefail
cd "$(dirname "$0")/.."
LOGS="$PWD/.build/test"; mkdir -p "$LOGS/frames"
JOBS="${JOBS:-2}"                       # сколько проверок сразу

speed_of() {                            # fast | slow | skip
  case "$1" in
    files|rules) echo fast ;;
    build|displays|frames) echo slow ;;
    logic|fast) echo fast ;;
    run|render) echo slow ;;
    *) local s; s="$(sed -n 's/^# test: \(slow\|skip\).*/\1/p; s/^# test: slow.*/slow/p; s/^# test: skip.*/skip/p' "tools/selfcheck/$1.sh" 2>/dev/null | head -1)"; echo "${s:-fast}" ;;
  esac
}
all_names() { printf 'files\nrules\nbuild\ndisplays\nframes\n'; for f in tools/selfcheck/*.sh; do basename "$f" .sh; done; }
command_of() {
  case "$1" in
    files) echo "tools/ci/files.sh" ;;
    rules) echo "tools/ci/rules.sh" ;;
    build) echo "tools/ci/build-both.sh" ;;
    displays) echo "tools/ci/displaycheck.sh --build" ;;       # только собирается, запуск есть лишь на GitHub
    frames) echo "tools/ci/frames.sh $LOGS/frames/garland" ;;
    render) echo "tools/selfcheck/render.sh $LOGS/frames/interface" ;;
    *) echo "tools/selfcheck/$1.sh" ;;
  esac
}
pick() { local n; for n in $(all_names); do if [ "$1" = all ]; then [ "$(speed_of "$n")" = skip ] || echo "$n"; elif [ "$(speed_of "$n")" = "$1" ]; then echo "$n"; fi; done; }

case "${1:-fast}" in
  list) for n in $(all_names); do printf '%-6s %s\n' "$(speed_of "$n")" "$n"; done; exit 0 ;;
  fast|slow|all) NAMES="$(pick "${1:-fast}")" ;;
  *) NAMES="$*"
     for n in $NAMES; do all_names | grep -x "$n" >/dev/null || { echo "нет проверки «${n}», список: tools/test.sh list"; exit 64; }; done ;;
esac

run_one() {
  local t0=$SECONDS code=0
  # shellcheck disable=SC2046
  $(command_of "$1") >"$LOGS/$1.log" 2>&1 || code=$?
  echo "$code $((SECONDS - t0))" >"$LOGS/$1.result"
}
for n in $NAMES; do
  rm -f "$LOGS/$n.result"
  while [ "$(jobs -rp | wc -l)" -ge "$JOBS" ]; do sleep 0.2; done
  run_one "$n" &
done
wait

FAILED=0
for n in $NAMES; do
  read -r code sec <"$LOGS/$n.result" 2>/dev/null || { code=255; sec=0; }
  # проверка обязана вернуть код ошибки; строка «СБОЙ» или «ЗАМЕЧАНИЯ» в журнале при коде 0 тоже провал
  if [ "$code" = 0 ] && grep -qE '^ *СБОЙ|ИТОГ: (сбоев|ЕСТЬ)' "$LOGS/$n.log"; then code=1; fi
  # проверка, которая ничего не проверила (нет экрана, пустой список), успехом не считается
  if [ "$code" = 0 ] && ! grep -qE 'ИТОГ: ок|^ok |^ *ок ' "$LOGS/$n.log"; then code=99; echo "ОШИБКА: проверка ничего не сообщила" >>"$LOGS/$n.log"; fi
  if [ "$code" = 0 ]; then total="$(sed -n 's/^Пройдено \([0-9]*\),.*/\1/p' "$LOGS/$n.log")"
       printf 'ок    %-10s %3s с  проверок %s\n' "$n" "$sec" "${total:-$(grep -cE '^ *(ок|ok) ' "$LOGS/$n.log")}"
  else FAILED=$((FAILED + 1)); printf 'СБОЙ  %-10s %3s с  код %s, журнал .build/test/%s.log\n' "$n" "$sec" "$code" "$n"
       grep -E '^ *СБОЙ|error:|ОШИБКА|ИТОГ' "$LOGS/$n.log" | head -20 | sed 's/^/      /'
       if [ "${GITHUB_ACTIONS:-}" = true ]; then echo "::group::журнал $n"; tail -200 "$LOGS/$n.log"; echo "::endgroup::"; fi
  fi
done
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  { echo "| Проверка | Код | Секунд |"; echo "|---|---|---|"; for n in $NAMES; do read -r c s <"$LOGS/$n.result" && echo "| $n | $c | $s |"; done; echo; } >>"$GITHUB_STEP_SUMMARY"
fi
[ "$FAILED" = 0 ] && echo "ВСЕ ПРОШЛО" || { echo "НЕ ПРОШЛО: $FAILED"; exit 1; }
