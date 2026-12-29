#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-local}"
if [[ "$mode" != local && "${GITHUB_ACTIONS:-}" != true ]]; then
    echo "Distribution DMGs are built in GitHub Actions. Use make dmg for local tests." >&2
    exit 1
fi
case "$mode" in
  local) suffix="-local" ;;
  --sparkle)
    [[ $(uname -m) == arm64 ]] || { echo "Release builds require Apple Silicon" >&2; exit 1; }
    suffix="" ;;
  --notarize)
    : "${APP_SIGN_IDENTITY:?Set APP_SIGN_IDENTITY to your Developer ID Application identity}"
    : "${NOTARY_PROFILE:?Set NOTARY_PROFILE to a notarytool keychain profile}"
    [[ "$APP_SIGN_IDENTITY" == "Developer ID Application: "* ]] || { echo "Developer ID Application required" >&2; exit 1; }
    [[ $(uname -m) == arm64 ]] || { echo "Release builds require Apple Silicon" >&2; exit 1; }
    export NOTCHPILOT_SIGN_IDENTITY="$APP_SIGN_IDENTITY"
    suffix="" ;;
  *) echo "Usage: $0 [--notarize|--sparkle]" >&2; exit 2 ;;
esac
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
build=$(plutil -extract CFBundleVersion raw Info.plist)
[[ "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ && "$build" =~ ^[1-9][0-9]*$ ]] || exit 1
arch=$(uname -m)
name="NotchPilot-$version-$arch$suffix"
mkdir -p dist
stage=$(mktemp -d "$PWD/dist/stage.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
./scripts/build.sh
ditto -x -k dist/NotchPilot.zip "$stage/image"
app="$stage/image/NotchPilot.app"
plist="$app/Contents/Info.plist"
[[ "$(plutil -extract CFBundleIdentifier raw "$plist")" == com.heyedwardchen.NotchPilot ]]
[[ "$(plutil -extract CFBundleShortVersionString raw "$plist")" == "$version" ]]
[[ "$(plutil -extract CFBundleVersion raw "$plist")" == "$build" ]]
lipo "$app/Contents/MacOS/NotchPilot" -verify_arch "$arch"
notarize() {
    xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$2"
    xcrun stapler validate "$2"
}
if [[ "$mode" == "--notarize" ]]; then
    ditto -c -k --keepParent "$app" "$stage/submission.zip"
    notarize "$stage/submission.zip" "$app"
    spctl --assess --type execute --verbose "$app"
fi
codesign --verify --deep --strict "$app"
ln -s /Applications "$stage/image/Applications"
cp scripts/dmg-layout.DS_Store "$stage/image/.DS_Store"
cat > "$stage/image/安装说明.txt" <<'TXT'
1. 将 NotchPilot.app 拖到本窗口的「应用程序」（Applications）文件夹。
2. 复制完成后，推出 NotchPilot 磁盘映像。
3. 从「应用程序」中打开 NotchPilot。
TXT
dmg="$stage/$name.dmg"
hdiutil create -quiet -volname "NotchPilot $version" -srcfolder "$stage/image" -fs HFS+ -format UDZO "$dmg"
if [[ "$mode" == "--notarize" ]]; then
    codesign --timestamp --sign "$APP_SIGN_IDENTITY" "$dmg"
    notarize "$dmg" "$dmg"
    spctl --assess --type open --context context:primary-signature --verbose "$dmg"
fi
hdiutil verify -quiet "$dmg"
mv "$dmg" dist/
cd dist
shasum -a 256 "$name.dmg" > "$name.dmg.sha256"
shasum -a 256 -c "$name.dmg.sha256"
echo "$PWD/$name.dmg"
