#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="dist/NotchPilot.app"
swift build -c release --product NotchPilot
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/NotchPilot.iconset
cp Info.plist "$app/Contents/"
mkdir -p "$app/Contents/Resources/docs"
cp README.md "$app/Contents/Resources/"
cp docs/list.png docs/sessions.png "$app/Contents/Resources/docs/"
cp .build/release/NotchPilot "$app/Contents/MacOS/"
swift scripts/icon.swift .build/NotchPilot.iconset
iconutil -c icns .build/NotchPilot.iconset -o "$app/Contents/Resources/NotchPilot.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "$PWD/$app"
