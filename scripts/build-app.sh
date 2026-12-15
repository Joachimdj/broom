#!/bin/zsh
# Builds dist/Broom.app. Pass "debug" for a debug build.
set -euo pipefail
cd "${0:A:h}/.."
config=${1:-release}
swift build -c "$config" --product Broom
app=dist/Broom.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c "$config" --show-bin-path)/Broom" "$app/Contents/MacOS/Broom"
cp scripts/Info.plist "$app/Contents/Info.plist"
iconset=$(mktemp -d)/Broom.iconset
swift scripts/make-icon.swift "$iconset"
iconutil -c icns "$iconset" -o "$app/Contents/Resources/Broom.icns"
# A real certificate keeps the Full Disk Access permission valid after a rebuild.
identity=$(security find-identity -v -p codesigning | awk '/[0-9]+\)/ {print $2; exit}')
codesign --force --options runtime --sign "${identity:--}" "$app"
echo "Built $app"
