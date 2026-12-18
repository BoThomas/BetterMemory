#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
source env.sh
app="outputs/BetterMemory.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/AppIcon.iconset
swiftc "${flags[@]}" -O -whole-module-optimization Sources/*.swift -o "$app/Contents/MacOS/BetterMemory"
swiftc Icon.swift -o .build/icon
.build/icon
iconutil -c icns .build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
cp Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto -c -k --sequesterRsrc --keepParent "$app" outputs/BetterMemory.zip
echo "$PWD/$app"
