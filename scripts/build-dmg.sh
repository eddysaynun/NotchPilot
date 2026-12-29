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
cat > "$stage/image/安装说明.txt" <<'TXT'
安装前请先退出 NotchPilot。首次安装请将 NotchPilot.app 拖至个人应用程序目录 ~/Applications。
升级时请替换原位置的应用，以保持 Claude Code 状态栏和审批命令的路径不变。
请勿从磁盘映像直接启动应用。安装后推出磁盘映像。
TXT
if [[ "$mode" == "--sparkle" ]]; then
    echo "此版本未经 Developer ID 签名和 Apple 公证。后续可在「偏好设置 → 关于」开启自动更新。" >> "$stage/image/安装说明.txt"
elif [[ -n "$suffix" ]]; then
    echo "此构建仅供本机测试，未经 Apple 公证。" >> "$stage/image/安装说明.txt"
fi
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
