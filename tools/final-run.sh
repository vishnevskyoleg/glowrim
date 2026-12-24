#!/bin/bash
# Итоговый прогон проверки (этапы 6–7) — ТОЛЬКО по согласованию с Олегом: около 7 минут на экране тестовые копии гирлянды.
# 6 моделей (07 «Мех света» и 08 «Пихта и мех света» убраны 24.12). Снимки в /tmp/ww/final;
# кадры для README и пресс-кита — в ../release (repo/docs/images/models, press-kit/screenshots);
# в конце возвращается одна обычная Glowrim.app с настройками Олега.
set -u
OUT=/tmp/ww/final; rm -rf $OUT; mkdir -p $OUT /tmp/ww
cd "$(dirname "$0")/.."
MODELS="fir cedar spruce snowsilver whitesnow sprucecluster"
T0=$(date +%s)

# 0. Сборка из текущего main (без экрана) и копия в ~/Claude/Projects/Гирлянда/Glowrim.app
git rev-parse --short HEAD > $OUT/commit.txt
./build.sh > $OUT/build.log 2>&1 || { echo "сборка не прошла, см. $OUT/build.log"; exit 1; }
rm -rf ../Glowrim.app && cp -R build/Glowrim.app ../Glowrim.app

# Только Glowrim из текущего main: имя, Bundle ID, только arm64 (иначе macOS показывает алерт «Support Ending for Intel-Based Apps»)
PL=build/Glowrim.app/Contents/Info.plist
[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleName' $PL)" = Glowrim ] && [ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' $PL)" = com.glowrim.app ] \
  && [ "$(lipo -archs build/Glowrim.app/Contents/MacOS/Glowrim)" = arm64 ] || { echo "сборка не та: имя, Bundle ID или архитектура"; exit 1; }
pkill -x Warmwire; pkill -x Glowrim; sleep 0.5      # на кадрах не должно быть старой Warmwire.app

# Без уведомлений: «Не беспокоить» из терминала включить нельзя (нет команды и нет быстрой команды Focus у Олега),
# поэтому перед каждым снимком скрипты закрывают баннеры и алерты (QUIET=1 → killall NotificationCenter).
# Режим фокуса не меняется, возвращать нечего.
export QUIET=1

# 1. Модели на темной подложке без полупрозрачности под указателем (кадры для отчета, README и пресс-кита)
for m in $MODELS; do
  tools/shot.sh $OUT/model-$m.png 5 -backdropTest dark -testMode 0 -testModel $m -testSign 0 -testEnabled YES -testNoHover YES
done

# 2. Окна и вырез
tools/shot.sh $OUT/notch.png 5 -backdropTest dark -testMode 0 -testModel spruce -testSign 0 -testEnabled YES -testNotch YES -testNoHover YES
tools/shot.sh $OUT/welcome-ru.png 5 -backdropTest dark -testModel spruce -testSign 0 -testEnabled YES -testWelcome YES -testLang ru
tools/shot.sh $OUT/welcome-en.png 5 -backdropTest dark -testModel spruce -testSign 0 -testEnabled YES -testWelcome YES -testLang en
tools/shot.sh $OUT/settings-ru.png 5 -backdropTest dark -testModel spruce -testSign 0 -testEnabled YES -testSettingsWindow YES -testLang ru
tools/shot.sh $OUT/settings-en.png 5 -backdropTest dark -testModel spruce -testSign 0 -testEnabled YES -testSettingsWindow YES -testLang en
tools/shot.sh $OUT/menu-status.png 5 -backdropTest dark -testModel fir -testSign 0 -testEnabled YES -testStatusMenu YES -testLang ru

# 3. Самопроверка
tools/shot.sh $OUT/selfcheck.png 6 -testModel spruce -testSign 0 -testEnabled YES -testSelfCheck YES
cp /tmp/ww/app.log $OUT/selfcheck.log 2>/dev/null

# 4. Мигание по 6 моделям
for m in $MODELS; do
  MODEL=$m WAIT=3 tools/blinkcheck.sh 2 $OUT/blink-$m >/dev/null 2>&1
  echo "$m $(python3 tools/blinkstats.py $OUT/blink-$m 2>/dev/null | grep средний)" >> $OUT/blink.txt
done

# 5. WindowServer: 4 пары «гирлянда есть / нет», самая тяжелая из оставшихся моделей
tools/wspairs.sh build/Glowrim.app 4 -testModel spruce -testMode 8 -testEnabled YES -testSign 0 > $OUT/wspairs.txt 2>&1

# 6. Вернуть Олегу одну обычную Glowrim.app (первый настоящий запуск: перенос настроек из com.warmwire.prototype)
pkill -x Glowrim; pkill -x Warmwire; sleep 0.5; open -g ../Glowrim.app
sleep 3
defaults read com.glowrim.app > $OUT/glowrim-defaults.txt 2>&1

# 7. Кадры для README и пресс-кита — отдельно, после просмотра кадров (нет уведомлений и имени Warmwire):
#    GLOWRIM_SHOTS=/tmp/ww/final python3 ../release/tools/make_images.py "$PWD" Glowrim

echo "готово за $(( $(date +%s) - T0 )) с"
