#!/bin/bash
# Only retain a ZIP, so macOS does not index build copies as installed applications.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
STAGING=$(mktemp -d /private/tmp/ccfddl-build.XXXXXX)
cleanup() {
    while IFS= read -r app; do
        /usr/bin/pluginkit -r "$app/Contents/PlugIns/CCFDDLWidget.appex" >/dev/null 2>&1 || true
        /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$app" >/dev/null 2>&1 || true
    done < <(find "$STAGING" -type d -name CCFDDLReminder.app -prune)
    rm -rf "$STAGING"
}
trap cleanup EXIT
mkdir -p "$ROOT/.build-artifacts.noindex"
xcodebuild -project "$ROOT/CCFDDLReminder.xcodeproj" -scheme CCFDDLReminder \
    -configuration Release -derivedDataPath "$STAGING/build" \
    CODE_SIGNING_ALLOWED=NO build > "$ROOT/xcodebuild.log" 2>&1 || {
    tail -60 "$ROOT/xcodebuild.log"; exit 1;
}
BUNDLE="$STAGING/CCFDDLReminder.app"
cp -R "$STAGING/build/Build/Products/Release/CCFDDLReminder.app" "$BUNDLE"
mkdir -p "$BUNDLE/Contents/Resources/scripts"
cp "$ROOT/scripts/fetcher.py" "$ROOT/scripts/storage.py" "$ROOT/scripts/daily_update.py" "$BUNDLE/Contents/Resources/scripts/"
cp "$ROOT/assets/AppIcon.icns" "$BUNDLE/Contents/Resources/AppIcon.icns"
codesign --force --sign - --entitlements "$ROOT/CCFDDLWidget/CCFDDLWidget.entitlements" "$BUNDLE/Contents/PlugIns/CCFDDLWidget.appex"
codesign --force --sign - "$BUNDLE"
codesign --verify --deep --strict "$BUNDLE"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$BUNDLE/Contents/Info.plist")
OUTPUT="$ROOT/.build-artifacts.noindex/CCFDDLReminder-$VERSION-macOS-AppleSilicon.zip"
ditto -c -k --sequesterRsrc --keepParent "$BUNDLE" "$OUTPUT"
echo "打包完成：$OUTPUT"
echo "运行 bash install.sh 安装；构建副本会自动清理。"
