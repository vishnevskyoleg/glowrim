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

[ "${1:-}" != list ] || { for n in $(all_names); do printf '%-6s %s\n' "$(speed_of "$n")" "$n"; done; exit 0; }
NAMES=""
for want in "${@:-fast}"; do            # группы и имена можно смешивать, повторы убираются
  case "$want" in
    fast|slow|all) MORE="$(pick "$want")" ;;
    *) case " $(all_names | tr '\n' ' ') " in *" $want "*) MORE="$want" ;; *) echo "нет проверки «${want}», список: tools/test.sh list"; exit 64 ;; esac ;;
  esac
  for n in $MORE; do case " $NAMES " in *" $n "*) ;; *) NAMES="$NAMES $n" ;; esac; done
done

# Два запуска одной проверки в одной папке портят друг другу сборку, поэтому второй ждет первого.
take_lock() {
  local lock="$LOGS/$1.lock"
  until mkdir "$lock" 2>/dev/null; do
    # владельца уже нет — блокировка осталась от прерванного запуска
    if [ -s "$lock/pid" ] && ! kill -0 "$(cat "$lock/pid")" 2>/dev/null; then rm -f "$lock/pid"; rmdir "$lock" 2>/dev/null; fi
    sleep 0.3
  done
  echo $$ >"$lock/pid"
}
run_one() {
  take_lock "$1"
  local t0=$SECONDS code=0
  # shellcheck disable=SC2046
  $(command_of "$1") >"$LOGS/$1.log" 2>&1 || code=$?
  cp "$LOGS/$1.log" "$RUN/$1.log"          # свой журнал и итог: второй запуск их не перепишет
  echo "$code $((SECONDS - t0))" >"$RUN/$1.result"
  rm -f "$LOGS/$1.lock/pid"; rmdir "$LOGS/$1.lock" 2>/dev/null || true
}
RUN="$(mktemp -d "$LOGS/run.XXXXXX")"; trap 'rm -rf "$RUN"' EXIT
for n in $NAMES; do
  while [ "$(jobs -rp | wc -l)" -ge "$JOBS" ]; do sleep 0.2; done
  run_one "$n" &
done
wait

FAILED=0
for n in $NAMES; do
  read -r code sec <"$RUN/$n.result" 2>/dev/null || { code=255; sec=0; }
  # проверка обязана вернуть код ошибки; строка «СБОЙ» или «ЗАМЕЧАНИЯ» в журнале при коде 0 тоже провал
  if [ "$code" = 0 ] && grep -qE '^ *СБОЙ|ИТОГ: (сбоев|ЕСТЬ)' "$RUN/$n.log"; then code=1; fi
  # проверка, которая ничего не проверила (нет экрана, пустой список), успехом не считается
  if [ "$code" = 0 ] && ! grep -qE 'ИТОГ: ок|^ok |^ *ок ' "$RUN/$n.log"; then code=99; echo "ОШИБКА: проверка ничего не сообщила" >>"$RUN/$n.log"; fi
  if [ "$code" = 0 ]; then total="$(awk '/^Пройдено [0-9]+,/{t+=$2} END{if(t)print t}' "$RUN/$n.log")"
       printf 'ок    %-10s %3s с  проверок %s\n' "$n" "$sec" "${total:-$(grep -cE '^ *(ок|ok) ' "$RUN/$n.log")}"
       grep -E '^ *не проверено|, попытка [0-9]' "$RUN/$n.log" | sed 's/^ */      /'
  else FAILED=$((FAILED + 1)); printf 'СБОЙ  %-10s %3s с  код %s, журнал .build/test/%s.log\n' "$n" "$sec" "$code" "$n"
       grep -E '^ *СБОЙ|error:|ОШИБКА|ИТОГ' "$RUN/$n.log" | head -20 | sed 's/^/      /'
       if [ "${GITHUB_ACTIONS:-}" = true ]; then echo "::group::журнал $n"; tail -200 "$RUN/$n.log"; echo "::endgroup::"; fi
  fi
done
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  { echo "| Проверка | Код | Секунд |"; echo "|---|---|---|"; for n in $NAMES; do read -r c s <"$RUN/$n.result" && echo "| $n | $c | $s |"; done; echo; } >>"$GITHUB_STEP_SUMMARY"
fi
[ "$FAILED" = 0 ] && echo "ВСЕ ПРОШЛО" || { echo "НЕ ПРОШЛО: $FAILED"; exit 1; }
