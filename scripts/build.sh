#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
    ""|--install) ;;
    *) echo "Usage: $0 [--install]" >&2; exit 2 ;;
esac

swift build -c release --product NotchPilot
stage="$(mktemp -d "${TMPDIR:-/tmp}/NotchPilot.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/NotchPilot.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/docs" .build/NotchPilot.iconset
cp Info.plist "$app/Contents/"
cp README.md "$app/Contents/Resources/"
cp docs/list.png docs/sessions.png "$app/Contents/Resources/docs/"
cp .build/release/NotchPilot "$app/Contents/MacOS/"
swift scripts/icon.swift .build/NotchPilot.iconset
iconutil -c icns .build/NotchPilot.iconset -o "$app/Contents/Resources/NotchPilot.icns"
cp LICENSE "$app/Contents/Resources/LICENSE.txt"
cp THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"
cp .build/artifacts/sparkle/Sparkle/LICENSE "$app/Contents/Resources/Sparkle-LICENSE.txt"
framework="$app/Contents/Frameworks/Sparkle.framework"
mkdir -p "$(dirname "$framework")"
ditto .build/release/Sparkle.framework "$framework"
sign_args=(--force --sign "${NOTCHPILOT_SIGN_IDENTITY:--}")
if [[ -n "${NOTCHPILOT_SIGN_IDENTITY:-}" ]]; then
    sign_args+=(--options runtime --timestamp)
fi
for tool in "$framework"/Versions/B/{Autoupdate,Updater.app,XPCServices/*.xpc}; do
    codesign "${sign_args[@]}" "$tool"
done
codesign "${sign_args[@]}" "$framework"
codesign "${sign_args[@]}" "$app"
codesign --verify --deep --strict "$app"

if [[ "${1:-}" != --install ]]; then
    mkdir -p dist
    ditto -c -k --keepParent "$app" "$stage/NotchPilot.zip"
    mv -f "$stage/NotchPilot.zip" dist/NotchPilot.zip
    echo "$PWD/dist/NotchPilot.zip"
    exit 0
fi

target="$HOME/Applications/NotchPilot.app"
mkdir -p "$HOME/Applications"
if [[ -e "$target" ]]; then
    id="$(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist")"
    [[ "$id" == com.heyedwardchen.NotchPilot && ! -L "$target" ]] || {
        echo "Unexpected install target: $target" >&2
        exit 1
    }
    for pid in $(pgrep -x NotchPilot || true); do
        if [[ "$(ps -p "$pid" -o comm=)" == "$target/Contents/MacOS/NotchPilot" ]]; then
            kill -TERM "$pid"
            for ((i=0; i<50; i++)); do
                kill -0 "$pid" 2>/dev/null || break
                sleep 0.1
            done
            if kill -0 "$pid" 2>/dev/null; then
                echo "NotchPilot is still running" >&2
                exit 1
            fi
        fi
    done
fi
# Replace the whole bundle so removed resources never survive an update.
swift - "$app" "$target" <<'SWIFT'
import Foundation
let source = URL(fileURLWithPath: CommandLine.arguments[1])
let target = URL(fileURLWithPath: CommandLine.arguments[2])
let files = FileManager.default
if files.fileExists(atPath: target.path) {
    _ = try files.replaceItemAt(target, withItemAt: source, options: .usingNewMetadataOnly)
} else {
    try files.moveItem(at: source, to: target)
}
SWIFT
codesign --verify --strict --deep "$target"
open "$target"
echo "$target"
