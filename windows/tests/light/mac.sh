#!/bin/bash
# Compares the light of the Windows code with the real Mac code, frame by frame. Needs a Mac with Xcode tools, numpy.
# bash windows/tests/light/mac.sh <repository with the Mac code> [reference json] [folder for the frames]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
src="$1/Sources/Warmwire"
out="${3:-$(mktemp -d)}"; mkdir -p "$out"
{ echo 'import Foundation'; echo 'import QuartzCore'
  sed -n -e '/^struct LightUnit /,/^}/p' -e '/^struct SplitMix /,/^}/p' "$src/Garland.swift"
  sed -n -e '/^enum BlinkMode/,/^}/p' -e '/^enum Speed/,/^}/p' "$src/Settings.swift"; } > "$out/types.swift"
swiftc -O -module-name LightMac "$src/Blink.swift" "$src/LightDriver.swift" "$out/types.swift" "$here/mac.swift" -o "$out/mac"
python3 "$here/../../assets.py" "$out" > /dev/null
c++ -std=c++20 -O2 -Wall -Wextra -Werror -I"$here/../.." -I"$out" "$here"/../../core/*.cpp "$here/../unit/light_frames.cpp" -o "$out/win"
python3 "$here/compare.py" "$out" ${2:+"$2"}
