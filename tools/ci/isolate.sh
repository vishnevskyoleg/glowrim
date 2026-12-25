# Подключается через source после OUT. Свой идентификатор у каждой проверки и папки: настройки установленного Glowrim не читаются
# и не меняются, а одновременные прогоны не мешают друг другу. Дает ISOLATED (ключи сборки) и CHECK_ID, после себя убирает.
CHECK_ID="com.glowrim.selfcheck.$(basename "$OUT").$(pwd | cksum | cut -d' ' -f1)"
cat >"$OUT/isolated.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>$CHECK_ID</string></dict></plist>
PLIST
ISOLATED=(-Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker "$OUT/isolated.plist")
forget_settings() { defaults delete "$CHECK_ID" >/dev/null 2>&1 || true; }
forget_settings
trap forget_settings EXIT
