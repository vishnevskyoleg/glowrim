#!/bin/bash
# test: slow
# Свет без окон: раскадровки всех режимов и числовые эталоны в папку $1 (без нее: .build/test/frames/light).
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=.build/lightcheck; DIR="${1:-.build/test/frames/light}"; mkdir -p "$OUT" "$DIR"
swiftc -O -j2 -target "$(uname -m)-apple-macosx13.0" -module-name Warmwire $(ls Sources/Warmwire/*.swift | grep -v '/main.swift$') \
  tools/selfcheck/light/main.swift -o "$OUT/lightcheck"
cp Sources/Warmwire/Resources/* "$OUT/"
"$OUT/lightcheck" "$DIR" -testLang ru
# Здесь проверяется только, что раскадровки и эталоны созданы; сами режимы проверяет fast.sh (LightChecks).
[ "$(find "$DIR" -name '*.png' -size +10k | wc -l)" -ge 8 ] || { echo "СБОЙ  раскадровок меньше восьми"; exit 1; }
for j in "$DIR"/*.json; do python3 -m json.tool "$j" >/dev/null || { echo "СБОЙ  $j"; exit 1; }; done
echo "ИТОГ: ок"
