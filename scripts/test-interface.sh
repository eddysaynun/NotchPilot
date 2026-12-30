#!/bin/bash
# SwiftPM's debug build includes an importable app module. Reuse it without
# its launch entry point to keep these checks runnable with Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build --product NotchPilot
bin="$(swift build --show-bin-path)"
work="$(mktemp -d "${TMPDIR:-/tmp}/NotchPilot.Interface.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
grep -v '/main.swift.o$' "$bin/NotchPilot.product/Objects.LinkFileList" > "$work/objects"
swiftc -I "$bin/Modules" -F "$bin" -Xlinker -rpath -Xlinker "$bin" \
    -Xlinker -filelist -Xlinker "$work/objects" Tests/Interface/*.swift -o "$work/InterfaceChecks"
codesign --force --sign - --identifier local.NotchPilot.InterfaceChecks "$work/InterfaceChecks"
"$work/InterfaceChecks" "$@"
