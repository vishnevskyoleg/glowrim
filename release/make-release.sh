#!/bin/bash
# Сборка выпуска (имя приложения берется из build.sh, сейчас Glowrim): universal-приложение (arm64 + x86_64), ad-hoc подпись, DMG с фоном-инструкцией,
# zip для Homebrew, sha256, лента обновлений и каска. Ничего не публикует.
#
#   release/make-release.sh                 → release/dist/Glowrim.{dmg,zip} + .sha256 (версия — в теге v<версия>)
#   VERSION=1.0.0 release/make-release.sh   → своя версия (в Info.plist копии, исходники не трогаются)
#   REF=<коммит|ветка> ...                  → собрать не HEAD, а другой коммит
#   DMGBUILD=<путь к dmgbuild> ...          → окно DMG с раскладкой и фоном; без него простой DMG
#   FEED=<папка> ...                        → куда положить updates.json и appcast.xml (сначала рядом с DMG, в OUT)
#   SMOKE=1 ...                             → пробный запуск из DMG (показывает гирлянду на экране)
#   GH_OWNER=<логин> GH_REPO=<репо> ...     → адреса загрузки в каске и ленте обновлений
#   DEVELOPER_ID="Developer ID Application: Имя (TEAMID)" NOTARY_PROFILE=glowrim ...
#                                           → подпись Developer ID (hardened runtime) и нотаризация Apple
#                                             (заготовка; включается после вступления в
#                                             Apple Developer Program: xcrun notarytool store-credentials glowrim)
#
# Исходники берутся из git (git archive <REF>), а не из рабочей папки: незакоммиченные правки
# в Warmwire/ в выпуск не попадают, а сама папка Warmwire/ не меняется.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# Раскладка проекта: release/ рядом с Warmwire/. В публичном репо: release/ внутри исходников.
if [ -d "$HERE/../Warmwire" ]; then DEFAULT_SRC="$HERE/../Warmwire"; else DEFAULT_SRC="$HERE/.."; fi
SRC="${SRC:-$DEFAULT_SRC}"
REF="${REF:-HEAD}"
OUT="${OUT:-$HERE/dist}"
FEED="${FEED:-$OUT}"            # в исходники сборка ничего не пишет: ленту в репозиторий кладут вместе с выпуском
GH_OWNER="${GH_OWNER:-vishnevskyoleg}"
GH_REPO="${GH_REPO:-glowrim}"
SITE="${SITE:-https://github.com/$GH_OWNER/$GH_REPO}"
MIN_MACOS="13.0"
VENV="$HERE/.tools/venv"
DMGBUILD="${DMGBUILD:-$VENV/bin/dmgbuild}"

say() { printf '\n== %s\n' "$*"; }
die() { printf 'ОШИБКА: %s\n' "$*" >&2; exit 1; }

for tool in git swiftc lipo vtool otool codesign hdiutil ditto shasum tiffutil /usr/libexec/PlistBuddy; do
  command -v "$tool" >/dev/null 2>&1 || die "нет инструмента: $tool"
done

WORK="$(mktemp -d /tmp/glowrim-release.XXXXXX)"
MNT=""
cleanup() {
  if [ -n "$MNT" ] && [ -d "$MNT" ]; then hdiutil detach "$MNT" -quiet || hdiutil detach "$MNT" -force -quiet || true; fi
  rm -rf "$WORK"
}
trap cleanup EXIT

# ---------- 1. Исходники из git ----------
COMMIT="$(git -C "$SRC" rev-parse --short "$REF")"
say "Исходники: $(git -C "$SRC" log -1 --format='%h %s' "$REF")"
mkdir -p "$WORK/src"
git -C "$SRC" archive "$REF" | tar -x -C "$WORK/src"

# Имя, версия и Bundle ID — из build.sh этого коммита (единственный источник)
read_var() { sed -n "s/^[[:space:]]*$1=\"\\([^\"]*\\)\".*/\\1/p" "$WORK/src/build.sh" | head -1; }
APP_NAME="$(read_var APP_NAME)"
SRC_VERSION="$(sed -n 's/^VERSION="\([^"]*\)".*/\1/p' "$WORK/src/build.sh" | head -1)"
BUNDLE_ID="$(read_var BUNDLE_ID)"
[ -n "$APP_NAME" ] && [ -n "$SRC_VERSION" ] || die "не прочитал APP_NAME/VERSION из build.sh"
VERSION="${VERSION:-$SRC_VERSION}"
BASENAME="$APP_NAME"                      # файлы без версии (Glowrim.dmg): версия живет в теге релиза v$VERSION
echo "Приложение: $APP_NAME $VERSION ($BUNDLE_ID), коммит $COMMIT"

# ---------- 2. Сборка штатным build.sh: оба процессора, ресурсы, Info.plist, значок ----------
say "build.sh (arm64 + x86_64, macOS $MIN_MACOS+)"
( cd "$WORK/src" && ARCHS="arm64 x86_64" ./build.sh ) >"$WORK/build.log" 2>&1 || { tail -30 "$WORK/build.log"; die "build.sh не прошел"; }
APP="$WORK/src/build/$APP_NAME.app"
[ -d "$APP" ] || die "build.sh не создал $APP"
EXE="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Contents/Info.plist")"

# ---------- 3. Проверка сборки ----------
BIN="$APP/Contents/MacOS/$EXE"
ARCHS="$(lipo -archs "$BIN")"
case "$ARCHS" in *arm64*x86_64*|*x86_64*arm64*) echo "Архитектуры: $ARCHS" ;; *) die "не universal: $ARCHS" ;; esac
for arch in arm64 x86_64; do
  got="$(vtool -arch "$arch" -show-build "$BIN" | awk '$1=="minos"{print $2}')"
  [ "$got" = "$MIN_MACOS" ] || die "$arch: нужна macOS $got вместо $MIN_MACOS"
done
[ "$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$APP/Contents/Info.plist")" = "$MIN_MACOS" ] || die "LSMinimumSystemVersion не $MIN_MACOS"
if otool -L "$BIN" | awk 'NR>1 && /^\t/{print $1}' | grep -vE '^(/System/Library/Frameworks/|/usr/lib/)'; then die "программа зависит от чужих библиотек"; fi
# в открытый файл не должны попасть пути этого Mac; -a: ищем и в самой программе
if grep -raqE "/Users/|$WORK" "$APP"; then die "внутри приложения остались пути этого Mac"; fi
echo "macOS $MIN_MACOS+ для обоих процессоров, только системные библиотеки, путей этого Mac нет"

if [ "$VERSION" != "$SRC_VERSION" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi

# ---------- 4. Подпись последним шагом: Developer ID + нотаризация, если заданы, иначе ad-hoc ----------
xattr -cr "$APP"
if [ -n "${DEVELOPER_ID:-}" ]; then
  say "Подпись Developer ID (hardened runtime)"
  codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$APP"
  codesign --verify --deep --strict "$APP" || die "подпись не проходит проверку"
  if [ -n "${NOTARY_PROFILE:-}" ]; then
    say "Нотаризация приложения (ждет ответа Apple)"
    ditto -c -k --keepParent "$APP" "$WORK/notary-app.zip"
    xcrun notarytool submit "$WORK/notary-app.zip" --keychain-profile "$NOTARY_PROFILE" --wait || die "нотаризация приложения не прошла"
    xcrun stapler staple "$APP" || die "stapler: приложение"
  fi
else
  say "Ad-hoc подпись"
  codesign --force --deep --sign - --timestamp=none "$APP"
  codesign --verify --deep --strict "$APP" || die "подпись не проходит проверку"
fi
codesign -dv "$APP" 2>&1 | grep -E '^(Identifier|Format|Signature|Authority|TeamIdentifier)' || true

# ---------- 5. DMG с ярлыком «Программы» и фоном-инструкцией ----------
say "DMG"
mkdir -p "$OUT"
DMG="$OUT/$BASENAME.dmg"
ZIP="$OUT/$BASENAME.zip"
rm -f "$DMG" "$ZIP"
BG_PNG="$HERE/assets/dmg-background.png"
BG_TIFF="$WORK/background.tiff"
[ -f "$BG_PNG" ] || die "нет фона $BG_PNG (python3 release/tools/make_images.py)"
tiffutil -cathidpicheck "$BG_PNG" "$HERE/assets/dmg-background@2x.png" -out "$BG_TIFF" >/dev/null 2>&1

if [ -x "$DMGBUILD" ]; then
  # dmgbuild пишет .DS_Store сам, без Finder и AppleScript: окна не открываются
  cat >"$WORK/dmg-settings.py" <<PY
import os.path
app = defines["app"]
files = [app]
symlinks = {"Applications": "/Applications"}
icon_locations = {os.path.basename(app): (170, 200), "Applications": (490, 200)}
background = defines["background"]
# фон 660×440 = видимая область; окно на высоту заголовка (28 pt) больше, иначе низ фона уходит под край
window_rect = ((200, 140), (660, 468))
default_view = "icon-view"
icon_size = 112
text_size = 13
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
format = "UDZO"
filesystem = "HFS+"
hide_extension = [os.path.basename(app)]
PY
  "$DMGBUILD" -s "$WORK/dmg-settings.py" -D app="$APP" -D background="$BG_TIFF" \
    "$APP_NAME" "$DMG" >"$WORK/dmg.log" 2>&1 || { tail -30 "$WORK/dmg.log"; die "dmgbuild не собрал DMG"; }
else
  echo "dmgbuild нет ($DMGBUILD), простой DMG без раскладки значков. Поставить:"
  echo "  python3 -m venv $VENV && $VENV/bin/pip install dmgbuild"
  mkdir -p "$WORK/dmg/.background"
  ditto "$APP" "$WORK/dmg/$APP_NAME.app"
  ln -s /Applications "$WORK/dmg/Applications"
  cp "$BG_TIFF" "$WORK/dmg/.background/background.tiff"
  hdiutil create -volname "$APP_NAME" -srcfolder "$WORK/dmg" -ov -format UDZO "$DMG" >/dev/null
fi

if [ -n "${DEVELOPER_ID:-}" ]; then
  codesign --force --timestamp --sign "$DEVELOPER_ID" "$DMG"
  if [ -n "${NOTARY_PROFILE:-}" ]; then
    say "Нотаризация DMG"
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait || die "нотаризация DMG не прошла"
    xcrun stapler staple "$DMG" || die "stapler: DMG"
    spctl -a -t open --context context:primary-signature -v "$DMG" || true
  fi
fi

# ---------- 6. Zip (ditto сохраняет подпись) и sha256 ----------
say "Zip и контрольные суммы"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
( cd "$OUT" && for f in "$BASENAME.dmg" "$BASENAME.zip"; do shasum -a 256 "$f" >"$f.sha256"; done
  cat "$BASENAME.dmg.sha256" "$BASENAME.zip.sha256" >SHA256SUMS.txt )
DMG_SHA="$(cut -d' ' -f1 <"$DMG.sha256")"
ZIP_SHA="$(cut -d' ' -f1 <"$ZIP.sha256")"
DMG_SIZE="$(stat -f %z "$DMG")"
cat "$OUT/SHA256SUMS.txt"

# ---------- 7. Проверка DMG: монтируется, подпись цела, приложение запускается ----------
say "Проверка DMG"
hdiutil verify "$DMG" >/dev/null 2>&1 || die "hdiutil verify: DMG поврежден"
echo "hdiutil verify: ок"
MNT="$WORK/mnt"
mkdir -p "$MNT"
hdiutil attach "$DMG" -nobrowse -readonly -noautoopen -mountpoint "$MNT" -quiet
[ -d "$MNT/$APP_NAME.app" ] || die "в DMG нет $APP_NAME.app"
[ -L "$MNT/Applications" ] && [ "$(readlink "$MNT/Applications")" = "/Applications" ] || die "в DMG нет ярлыка Applications"
[ -f "$MNT/.DS_Store" ] && echo "раскладка окна (.DS_Store): есть"
codesign --verify --deep --strict "$MNT/$APP_NAME.app" || die "подпись в DMG не проходит проверку"
echo "подпись в DMG: ок"
for f in LICENSE NOTICE LICENSE-ART.md COMMERCIAL.md TRADEMARKS.md; do
  cmp -s "$WORK/src/$f" "$MNT/$APP_NAME.app/Contents/Resources/Licenses/$f" || die "в DMG нет $f"
  unzip -p "$ZIP" "$APP_NAME.app/Contents/Resources/Licenses/$f" | cmp -s - "$WORK/src/$f" || die "в zip нет $f"
done
echo "лицензии в DMG и zip: ок"
diff -r "$APP" "$MNT/$APP_NAME.app" >/dev/null || die "приложение в DMG отличается от собранного"
mkdir "$WORK/unzip" && ditto -x -k "$ZIP" "$WORK/unzip" && diff -r "$APP" "$WORK/unzip/$APP_NAME.app" >/dev/null || die "приложение в zip отличается от собранного"
codesign --verify --deep --strict "$WORK/unzip/$APP_NAME.app" || die "подпись в zip не проходит проверку"
echo "приложение в DMG и zip то же: ок"
if spctl -a -t exec "$MNT/$APP_NAME.app" 2>/dev/null; then echo "Gatekeeper: пропускает"; else echo "Gatekeeper: без нотаризации не пропускает, нужен первый запуск по инструкции"; fi
echo "архитектуры в DMG: $(lipo -archs "$MNT/$APP_NAME.app/Contents/MacOS/$EXE")"

if [ "${SMOKE:-0}" = "1" ]; then
  # Второй экземпляр с тем же Bundle ID просит запущенный показать настройки и выходит,
  # поэтому ждем, пока другой Warmwire закроется (до 5 минут), и не мешаем ему.
  for _ in $(seq 1 60); do pgrep -x "$EXE" >/dev/null || break; sleep 5; done
  if pgrep -x "$EXE" >/dev/null; then
    echo "ПРОПУСК пробного запуска: уже запущен другой $EXE (pid $(pgrep -x "$EXE" | tr '\n' ' '))"
    SMOKE="пропущен"
  else
    LOG="$WORK/smoke.log"
    # -testSelfCheck: через 3 с приложение пишет самопроверку в stderr и закрывается само
    open -g -n -W --stderr "$LOG" "$MNT/$APP_NAME.app" --args -testNoSettings YES -testSelfCheck YES &
    OPEN_PID=$!
    STARTED=""
    for _ in $(seq 1 20); do
      if pgrep -f "$MNT/$APP_NAME.app/Contents/MacOS/$EXE" >/dev/null; then STARTED=1; break; fi
      sleep 0.5
    done
    for _ in $(seq 1 30); do kill -0 "$OPEN_PID" 2>/dev/null || break; sleep 0.5; done
    if kill -0 "$OPEN_PID" 2>/dev/null; then pkill -f "$MNT/$APP_NAME.app/Contents/MacOS/$EXE" || true; fi
    wait "$OPEN_PID" 2>/dev/null || true
    [ -n "$STARTED" ] || die "приложение из DMG не запустилось"
    if grep -q "окна гирлянды" "$LOG"; then
      echo "пробный запуск из DMG: запустилось, самопроверка:"; sed 's/^/  /' "$LOG"
      SMOKE="ок"
    else
      echo "пробный запуск: процесс был, самопроверки в логе нет"; cat "$LOG" || true
      SMOKE="без самопроверки"
    fi
    pgrep -f "$MNT/$APP_NAME.app" >/dev/null && die "приложение из DMG не закрылось"
  fi
else
  SMOKE="не запускался (SMOKE=1 включает)"
fi
hdiutil detach "$MNT" -quiet && MNT=""

# ---------- 8. Каска и лента обновлений ----------
say "Каска и лента обновлений"
DL="https://github.com/$GH_OWNER/$GH_REPO/releases/download/v$VERSION"
CASK="$HERE/homebrew-tap/Casks/$(echo "$APP_NAME" | tr '[:upper:]' '[:lower:]').rb"
if [ -f "$CASK" ]; then
  sed -i '' -e "s/^  version \".*\"/  version \"$VERSION\"/" -e "s/^  sha256 \".*\"/  sha256 \"$ZIP_SHA\"/" \
    -e "s|^  zap trash: \".*\"|  zap trash: \"~/Library/Preferences/$BUNDLE_ID.plist\"|" "$CASK"
  echo "обновлена $CASK"
fi
PUBDATE="$(LC_ALL=C date '+%a, %d %b %Y %H:%M:%S %z')"   # местное время: дата совпадает с CHANGELOG
BUILD_NUM="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")"
cat >"$FEED/updates.json" <<JSON
{
  "app": "$APP_NAME",
  "bundleId": "$BUNDLE_ID",
  "latest": {
    "version": "$VERSION",
    "build": "$BUILD_NUM",
    "date": "$(date '+%Y-%m-%d')",
    "minimumSystemVersion": "$MIN_MACOS",
    "dmg": { "url": "$DL/$BASENAME.dmg", "size": $DMG_SIZE, "sha256": "$DMG_SHA" },
    "zip": { "url": "$DL/$BASENAME.zip", "sha256": "$ZIP_SHA" },
    "notes": "https://github.com/$GH_OWNER/$GH_REPO/releases/tag/v$VERSION",
    "page": "$SITE"
  }
}
JSON
cat >"$FEED/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>$APP_NAME</title>
    <link>$SITE</link>
    <description>$APP_NAME updates</description>
    <language>en</language>
    <item>
      <title>$APP_NAME $VERSION</title>
      <pubDate>$PUBDATE</pubDate>
      <sparkle:version>$BUILD_NUM</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MIN_MACOS</sparkle:minimumSystemVersion>
      <sparkle:releaseNotesLink>https://github.com/$GH_OWNER/$GH_REPO/releases/tag/v$VERSION</sparkle:releaseNotesLink>
      <enclosure url="$DL/$BASENAME.dmg" length="$DMG_SIZE" type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML
python3 -m json.tool "$FEED/updates.json" >/dev/null || die "битый JSON: $FEED/updates.json"
xmllint --noout "$FEED/appcast.xml"
echo "$FEED: updates.json, appcast.xml — версия $VERSION"

say "Готово: $APP_NAME $VERSION → тег релиза v$VERSION"
ls -l "$OUT"
echo "Коммит: $COMMIT · $ARCHS · пробный запуск: $SMOKE"
