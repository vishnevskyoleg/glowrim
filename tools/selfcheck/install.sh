#!/bin/bash
# Установка и обновления без экрана (installcheck.swift): запросы к локальному серверу, образ диска,
# две живые копии без окон, настройки прежних версий. Bundle ID свой, настройки и запуск при входе не трогает.
#   OLD_REFS="0ef20e6 49ad9ce" tools/selfcheck/install.sh    коммиты прежних версий для проверки настроек; нет коммита — пропуск
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=.build/installcheck
# Отключает образ проверки, даже если том не подключился: ищет устройство по пути к своему образу.
eject() {
  local d; d="$(hdiutil info | awk -v p="$PWD/$OUT/check.dmg" '/^image-path/ { on = index($0, p) } on && /^\/dev\/disk[0-9]+[ \t]/ { print $1; exit }')"
  [ -z "$d" ] || hdiutil detach "$d" -force -quiet || true
}
eject      # образ мог остаться подключенным после прерванной проверки
rm -rf "$OUT"; mkdir -p "$OUT"
# свой у каждого запуска: копии из другой папки на том же Mac не считаются второй копией программы
ID="com.glowrim.installtest.$(pwd | cksum | cut -d" " -f1).$$"
MNT="$OUT/mnt"; SRV=""; PIDS=()
cleanup() {
  [ -n "$SRV" ] && kill "$SRV" 2>/dev/null || true
  for p in ${PIDS[@]+"${PIDS[@]}"}; do kill "$p" 2>/dev/null || true; done
  [ "${part:-}" != live ] || eject
  [ "${part:-}" != old_settings ] || { defaults delete "$ID.settings"; rm -f "$HOME/Library/Preferences/$ID.settings.plist"; } >/dev/null 2>&1 || true
}

compile() { # <папка с исходниками> <куда> <main.swift>
  local t="$2.src"; mkdir -p "$t"
  # до 1.1.0 AppDelegate лежал в main.swift: берем все до строк запуска
  sed -e '/^\/\/ Защита от второго экземпляра/,$d' "$1/Sources/Warmwire/main.swift" > "$t/Head.swift"
  cp "$3" "$t/main.swift"
  swiftc -Onone -target "$(uname -m)-apple-macosx13.0" -module-name Warmwire $(ls "$1"/Sources/Warmwire/*.swift | grep -v '/main.swift$') \
    "$t/Head.swift" "$t/main.swift" -o "$2"
}
bundle() { # <приложение> <программа> <Bundle ID> <версия>
  mkdir -p "$1/Contents/MacOS"; cp "$2" "$1/Contents/MacOS/check"
  cat > "$1/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$3</string><key>CFBundleExecutable</key><string>check</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>$4</string>
<key>LSBackgroundOnly</key><true/>
</dict></plist>
PLIST
  codesign --force --sign - "$1" 2>/dev/null
}

compile . "$OUT/check" tools/selfcheck/installcheck.swift
bundle "$OUT/Rules.app" "$OUT/check" "$ID" 1.0.1

net() {
echo "== Запросы к локальному серверу"
rm -f "$OUT/port"
python3 tools/selfcheck/fake_github.py "$OUT/port" & SRV=$!; disown
# на загруженной машине Python поднимается десятки секунд; если сервер умер или не поднялся за минуту, это явный сбой
local t0=$SECONDS
while [ ! -s "$OUT/port" ]; do
  kill -0 "$SRV" 2>/dev/null || { echo "СБОЙ  сервер проверки завершился"; return 1; }
  [ $((SECONDS - t0)) -lt 60 ] || { echo "СБОЙ  сервер проверки не поднялся за 60 с"; return 1; }
  sleep 0.1
done
"$OUT/Rules.app/Contents/MacOS/check" net "http://127.0.0.1:$(cat "$OUT/port")/" -testLang en

}
start() { "$1/Contents/MacOS/check" copy "$PWD/$LOG" & PIDS+=($!); }
left() { local n=0; for p in "${PIDS[@]}"; do kill -0 "$p" 2>/dev/null && n=$((n+1)); done; echo $n; }
said() { grep -qE "^[^ ]+ $1 $2" "$LOG"; }
two() { # <название> <первая> <вторая> <одна за другой | сразу> <версия, которая должна остаться> <сколько раз «закрыта»>
  LOG="$OUT/log-$RANDOM"; : > "$LOG"; PIDS=()
  # Ждем события, а не время: копия сказала, осталась она или уступила. Срок нужен только зависшей проверке.
  local end=$((SECONDS + 40)) p n=2 last="" closed
  start "$2"; p=${PIDS[0]}
  if [ "$4" != сразу ]; then until said "$p" осталась || [ $SECONDS -ge $end ]; do sleep 0.05; done; fi
  start "$3"
  while [ $SECONDS -lt $end ]; do
    n="$(left)"; last=""
    for p in "${PIDS[@]}"; do if kill -0 "$p" 2>/dev/null && said "$p" осталась; then last="$(awk -v p="$p" '$2==p{print $1; exit}' "$LOG")"; fi; done
    [ "$n" = 0 ] && break
    [ "$n" = 1 ] && [ -n "$last" ] && break
    sleep 0.05
  done
  sleep 0.3; n="$(left)"; closed="$(grep -c закрыта "$LOG" || true)"      # оставшаяся не закрылась следом
  for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null || true; done; wait "${PIDS[@]}" 2>/dev/null || true
  if [ "$n" = 1 ] && [ "$last" = "$5" ] && [ "$closed" -le "$6" ]; then echo "  ок    $1: осталась ${last}"
  else echo "  СБОЙ  $1: живых ${n}, осталась «${last}», закрыто ${closed}"; cat "$LOG"; exit 1; fi
}
# Образ нужен только как место запуска. На машине GitHub hdiutil иногда не срабатывает: повторяем и показываем его ответ.
disk() {
  local n; for n in 1 2 3 4 5; do
    hdiutil "$@" >"$OUT/disk.txt" 2>&1 && return 0
    echo "  hdiutil $1, попытка $n: $(tail -1 "$OUT/disk.txt")"; eject; sleep 3
  done
  echo "  СБОЙ  hdiutil $1 не сработал 5 раз, до проверки копий дело не дошло"; return 1
}
live() {
echo "== Образ диска"
mkdir -p "$OUT/dmg" "$MNT"; bundle "$OUT/dmg/A.app" "$OUT/check" "$ID.copy" 1.1.0
disk create -volname GlowrimCheck -srcfolder "$OUT/dmg" -format UDZO -ov "$OUT/check.dmg"
disk attach "$OUT/check.dmg" -nobrowse -readonly -noautoopen -mountpoint "$MNT"
P="$("$OUT/Rules.app/Contents/MacOS/check" place "$PWD/$MNT/A.app")"
[ "$P" = diskImage ] && echo "  ок    настоящий образ опознан" || { echo "  СБОЙ  образ опознан как $P"; exit 1; }
P="$("$OUT/Rules.app/Contents/MacOS/check" place "$PWD/$OUT/Rules.app")"
[ "$P" = permanent ] && echo "  ок    обычная папка" || { echo "  СБОЙ  папка опознана как $P"; exit 1; }

echo "== Две живые копии, без окон"
bundle "$OUT/Old.app" "$OUT/check" "$ID.copy" 1.0.1
bundle "$OUT/New.app" "$OUT/check" "$ID.copy" 1.1.0
two "работает 1.0.1, открыли 1.1.0" "$OUT/Old.app" "$OUT/New.app" подряд 1.1.0 1
two "работает 1.1.0, открыли 1.0.1" "$OUT/New.app" "$OUT/Old.app" подряд 1.1.0 0
two "работает 1.1.0 из образа, открыли установленную" "$MNT/A.app" "$OUT/New.app" подряд 1.1.0 1
two "та же версия дважды" "$OUT/New.app" "$OUT/New.app" подряд 1.1.0 0
for i in $(seq 20); do two "две одновременно, раз $i" "$OUT/New.app" "$OUT/New.app" сразу 1.1.0 1; done
}
stuck() {
echo "== Проигравшая копия не исчезает"
# Родитель не забирает завершившуюся копию, и система считает ее живой. Победившая обязана остаться.
bundle "$OUT/Stuck.app" "$OUT/check" "$ID.stuck" 1.1.0
cat > "$OUT/stuck.py" <<'PY'
import subprocess, sys, time
exe, log = sys.argv[1:]
open(log, "w").close()
pair = [subprocess.Popen([exe, "copy", log]) for _ in range(2)]
def said(word): return open(log).read().count(word)
end = time.time() + 40
while time.time() < end and said("осталась") + said("уступила") < 2: time.sleep(.1)
time.sleep(.3)
gone = [p.poll() is not None for p in pair]
for p in pair: p.kill(); p.wait()
ok = gone.count(False) == 1 and said("осталась") >= 1
print("  ок    осталась одна" if ok else "  СБОЙ  живых %d\n%s" % (gone.count(False), open(log).read()))
sys.exit(not ok)
PY
python3 -I "$OUT/stuck.py" "$PWD/$OUT/Stuck.app/Contents/MacOS/check" "$PWD/$OUT/stuck.txt"
}
blind() {
echo "== Список программ macOS опаздывает"
# В копии исходников список всегда пуст: копии обязаны договориться через файл блокировки.
mkdir -p "$OUT/blind/Sources"; cp -R Sources/Warmwire "$OUT/blind/Sources/"
sed -i '' 's/guard let id = Bundle.main.bundleIdentifier else { return \[\] }/guard let id = Bundle.main.bundleIdentifier, id.isEmpty else { return [] }/' "$OUT/blind/Sources/Warmwire/Install.swift"
grep -q 'id.isEmpty' "$OUT/blind/Sources/Warmwire/Install.swift" || { echo "  СБОЙ  список не подменен"; exit 1; }
compile "$OUT/blind" "$OUT/blind/check" tools/selfcheck/installcheck.swift
bundle "$OUT/Blind.app" "$OUT/blind/check" "$ID.blind" 1.1.0
two "вторая копия не видит первую в списке" "$OUT/Blind.app" "$OUT/Blind.app" подряд 1.1.0 0
for i in $(seq 5); do two "без списка, одновременно, раз $i" "$OUT/Blind.app" "$OUT/Blind.app" сразу 1.1.0 1; done
}
old_settings() {
echo "== Настройки прежних версий"
cat > "$OUT/old.swift" <<'SWIFT'
import AppKit
MainActor.assumeIsolated {
    let s = Settings()
    s.model = "whitesnow"; s.mode = .chase; s.thickness = .lush; s.speed = .slow; s.brightness = 0.45; s.edges = .topSides
    s.enabled = false; s.autoHideFullScreen = false; s.hideOnCalls = false; s.menuBarIcon = false; s.dockIcon = true
    s.sign = .wire; s.calmWhileTyping = false; s.notchLights = true; s.firstLaunchDone = true
    UserDefaults.standard.synchronize()
}
SWIFT
bundle "$OUT/Now.app" "$OUT/check" "$ID.settings" 1.1.0
WANT="$("$OUT/Now.app/Contents/MacOS/check" settings write)"; defaults delete "$ID.settings"
C=()
for ref in ${OLD_REFS:-0ef20e6 49ad9ce}; do
  git rev-parse -q --verify "$ref^{commit}" >/dev/null || { echo "  пропуск $ref: нет в истории"; continue; }
  mkdir -p "$OUT/$ref"; git archive "$ref" Sources | tar -x -C "$OUT/$ref"
  compile "$OUT/$ref" "$OUT/$ref/bin" "$OUT/old.swift" & C+=($!)
done
for c in ${C[@]+"${C[@]}"}; do wait "$c"; done
for ref in ${OLD_REFS:-0ef20e6 49ad9ce}; do
  [ -x "$OUT/$ref/bin" ] || continue
  bundle "$OUT/$ref/Was.app" "$OUT/$ref/bin" "$ID.settings" "${ref#v}"
  "$OUT/$ref/Was.app/Contents/MacOS/check"
  GOT="$("$OUT/Now.app/Contents/MacOS/check" settings read)"; defaults delete "$ID.settings"
  [ "$GOT" = "$WANT" ] && echo "  ок    настройки $ref читаются целиком" || { echo "  СБОЙ  настройки $ref"; echo "  $WANT"; echo "  $GOT"; exit 1; }
done
}

# Части независимы и идут одновременно. Каждая в своем процессе и сама убирает за собой.
J=(); for part in net live stuck blind old_settings; do
  ( trap cleanup EXIT; set -e; $part ) >"$OUT/$part.log" 2>&1 & J+=($!)
done
bad=0; i=0
for part in net live stuck blind old_settings; do wait "${J[$i]}" || { bad=1; echo "СБОЙ части $part"; }; cat "$OUT/$part.log"; i=$((i+1)); done
[ $bad = 0 ] && echo "ИТОГ УСТАНОВКИ: ок" || { echo "ИТОГ УСТАНОВКИ: есть сбои"; exit 1; }
