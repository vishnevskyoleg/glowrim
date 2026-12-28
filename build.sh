#!/bin/bash
# Сборка приложения (release).
#   ./build.sh            → build/Glowrim.app (обычная, ad-hoc подпись)
#   ARCHS="arm64 x86_64" ./build.sh → то же для обоих процессоров в одном файле, так собирается выпуск
#   SANDBOX=1 ./build.sh  → build/Glowrim-Sandbox.app (App Sandbox, как для Mac App Store; отдельный Bundle ID)
# Название приложения и значок — в одном месте (ниже). Значок — один файл AppIcon.icns,
# заменить: python3 tools/set_icon.py <картинка 1024×1024.png>
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Glowrim"                        # в коде — AppName.value (бывший Warmwire)
BUNDLE_ID="com.glowrim.app"               # настройки из com.warmwire.prototype переносятся при первом запуске
VERSION="1.1.0"; BUILD="12"
ICON="Sources/Warmwire/Resources/AppIcon.icns"

MIN_MACOS="13.0"

direct() { # <архитектура>: сборка одним swiftc, без SwiftPM
  mkdir -p .build/direct
  swiftc -O -target "$1-apple-macosx$MIN_MACOS" -module-name Warmwire Sources/Warmwire/*.swift -o ".build/direct/Warmwire-$1"
}
if [ -n "${ARCHS:-}" ]; then
  PIDS=(); SLICES=()
  for arch in $ARCHS; do direct "$arch" & PIDS+=($!); SLICES+=(".build/direct/Warmwire-$arch"); done
  for p in "${PIDS[@]}"; do wait "$p"; done
  BIN=".build/direct/Warmwire"
  lipo -create "${SLICES[@]}" -output "$BIN"
else
  SPM_LOG="$(mktemp -t glowrim-spm)"      # свой журнал у каждой сборки: параллельные не затирают друг друга
  if swift build -c release -j "${JOBS:-2}" 2>"$SPM_LOG"; then
    rm -f "$SPM_LOG"
    BIN="$(swift build -c release --show-bin-path)/Warmwire"   # модуль/папка проекта остаются Warmwire
  else
    # SwiftPM может не собрать манифест после частичного обновления Command Line Tools — собираем напрямую
    echo "swift build не прошел (см. $SPM_LOG), собираю swiftc напрямую"
    direct "$(uname -m)"
    BIN=".build/direct/Warmwire-$(uname -m)"
  fi
fi
OUT_NAME="$APP_NAME"
if [ "${SANDBOX:-0}" = "1" ]; then OUT_NAME="$APP_NAME-Sandbox"; BUNDLE_ID="$BUNDLE_ID.sandbox"; fi
APP="build/$OUT_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Glowrim"
strip -x "$APP/Contents/MacOS/Glowrim" 2>/dev/null || true     # без локальных символов: меньше бинарник
cp Sources/Warmwire/Resources/*.png Sources/Warmwire/Resources/*.jpg Sources/Warmwire/Resources/*.json "$APP/Contents/Resources/"
cp "$ICON" "$APP/Contents/Resources/AppIcon.icns"
# Условия внутри приложения: так они есть и в DMG, и в zip, и в копии, которой поделились
mkdir -p "$APP/Contents/Resources/Licenses"
cp LICENSE NOTICE LICENSE-ART.md COMMERCIAL.md TRADEMARKS.md "$APP/Contents/Resources/Licenses/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>ru</string><string>kk</string><string>de</string><string>es</string><string>fr</string><string>it</string><string>pl</string><string>pt-BR</string><string>ja</string><string>zh-Hans</string><string>zh-Hant</string></array>
  <key>CFBundleExecutable</key><string>Glowrim</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_MACOS</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSUIElement</key><false/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>© 2026 Oleg Vishnevsky</string>
</dict>
</plist>
PLIST
if [ "${SANDBOX:-0}" = "1" ]; then
  codesign --force --sign - --entitlements Warmwire.entitlements "$APP"
else
  codesign --force --sign - "$APP"
fi
echo "OK: $APP"
