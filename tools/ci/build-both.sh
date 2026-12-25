#!/bin/bash
# Сборка исходников под arm64 и x86_64 для macOS 13 и проверка двоичного файла. Ничего не запускает.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=.build/check-build; mkdir -p "$OUT"
PIDS=()
for arch in arm64 x86_64; do
  rm -f "$OUT/Glowrim-$arch"
  swiftc -O -target "$arch-apple-macosx13.0" -module-name Warmwire Sources/Warmwire/*.swift -o "$OUT/Glowrim-$arch" 2>"$OUT/$arch.log" &
  PIDS+=($!)
done
for pid in "${PIDS[@]}"; do wait "$pid" || true; done          # итог виден по файлу ниже
for arch in arm64 x86_64; do
  [ -x "$OUT/Glowrim-$arch" ] || { cat "$OUT/$arch.log"; echo "  СБОЙ  сборка $arch"; exit 1; }
  [ "$(lipo -archs "$OUT/Glowrim-$arch")" = "$arch" ] || { echo "  СБОЙ  архитектура $arch"; exit 1; }
  MIN="$(otool -l "$OUT/Glowrim-$arch" | awk '/LC_BUILD_VERSION/{f=1} f&&/minos/&&!d{print $2; d=1}')"
  [ "$MIN" = 13.0 ] || { echo "  СБОЙ  $arch: наименьшая macOS $MIN, нужна 13.0"; exit 1; }
  if grep -qa 'CG[V]irtualDisplay' "$OUT/Glowrim-$arch"; then echo "  СБОЙ  $arch: в программе закрытый API"; exit 1; fi
  echo "  ок    $arch, macOS $MIN и новее, предупреждений $(grep -c 'warning:' "$OUT/$arch.log" || true)"
done
grep -hE 'warning:' "$OUT"/*.log | sort -u | head -20 || true
echo "ИТОГ: ок"
