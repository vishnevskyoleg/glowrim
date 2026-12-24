#!/bin/bash
# Сборка приложения (release).
#   ./build.sh            → build/Glowrim.app (обычная, ad-hoc подпись)
#   SANDBOX=1 ./build.sh  → build/Glowrim-Sandbox.app (App Sandbox, как для Mac App Store; отдельный Bundle ID)
# Название приложения и значок — в одном месте (ниже). Значок — один файл AppIcon.icns,
# заменить: python3 tools/set_icon.py <картинка 1024×1024.png>
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Glowrim"                        # в коде — AppName.value (бывший Warmwire)
BUNDLE_ID="com.glowrim.app"               # настройки из com.warmwire.prototype переносятся при первом запуске
VERSION="1.0"; BUILD="10"
ICON="Sources/Warmwire/Resources/AppIcon.icns"

if swift build -c release 2>/tmp/warmwire-spm.log; then
  BIN="$(swift build -c release --show-bin-path)/Warmwire"   # модуль/папка проекта остаются Warmwire
else
  # SwiftPM может не собрать манифест после частичного обновления Command Line Tools — собираем напрямую
  echo "swift build не прошёл (см. /tmp/warmwire-spm.log), собираю swiftc напрямую"
  mkdir -p .build/direct
  swiftc -O -target "$(uname -m)-apple-macosx13.0" -module-name Warmwire Sources/Warmwire/*.swift -o .build/direct/Warmwire
  BIN=".build/direct/Warmwire"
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
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>Glowrim</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSUIElement</key><false/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>$APP_NAME</string>
</dict>
</plist>
PLIST
if [ "${SANDBOX:-0}" = "1" ]; then
  codesign --force --sign - --entitlements Warmwire.entitlements "$APP" >/dev/null 2>&1
else
  codesign --force --sign - "$APP" >/dev/null 2>&1 || true
fi
echo "OK: $APP"
