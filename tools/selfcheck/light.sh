#!/bin/bash
# Свет без окон: раскадровки всех режимов и числовые эталоны в папку $1.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=.build/lightcheck; mkdir -p "$OUT" "$1"
swiftc -O -j2 -target "$(uname -m)-apple-macosx13.0" -module-name Warmwire $(ls Sources/Warmwire/*.swift | grep -v '/main.swift$') \
  tools/selfcheck/light/main.swift -o "$OUT/lightcheck"
cp Sources/Warmwire/Resources/* "$OUT/"
"$OUT/lightcheck" "$1" -testLang ru
