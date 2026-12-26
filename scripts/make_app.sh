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
BUNDLE="$STAGING/CCFDDLReminder.app"
WIDGET="$BUNDLE/Contents/PlugIns/CCFDDLWidget.appex"
WIDGET_BIN="$WIDGET/Contents/MacOS/CCFDDLWidget"
if [[ "$(xcode-select -p)" == */Contents/Developer ]]; then
    xcodebuild -project "$ROOT/CCFDDLReminder.xcodeproj" -scheme CCFDDLReminder \
        -configuration Release -derivedDataPath "$STAGING/build" \
        CODE_SIGNING_ALLOWED=NO build > "$ROOT/xcodebuild.log" 2>&1 || {
        tail -60 "$ROOT/xcodebuild.log"; exit 1;
    }
    cp -R "$STAGING/build/Build/Products/Release/CCFDDLReminder.app" "$BUNDLE"
else
    # Command Line Tools 的部分 SDK 缺少 SwiftUI 宏插件，可用 SDKROOT 指定完整 SDK。
    SDK="${SDKROOT:-$(xcrun --show-sdk-path)}"
    # 部分新 SDK 将 @State 改为外部宏。仅当默认工具链无法编译时尝试同机兼容 SDK。
    check_swiftui_sdk() {
        printf 'import SwiftUI\nstruct Probe { @State var count = 0 }\n' |
            swiftc -sdk "$1" -swift-version 5 -typecheck - >/dev/null 2>&1
    }
    if [[ -z "${SDKROOT:-}" ]] && ! check_swiftui_sdk "$SDK"; then
        for candidate in "$(dirname "$SDK")"/MacOSX[0-9]*.sdk; do
            if check_swiftui_sdk "$candidate"; then
                SDK="$candidate"
                break
            fi
        done
    fi
    echo "Swift SDK $SDK"
    FLAGS=(-sdk "$SDK" -target arm64-apple-macosx14.0 -swift-version 5 -O -whole-module-optimization)
    mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources" "$WIDGET/Contents/MacOS"
    cp CCFDDLReminder/Info.plist "$BUNDLE/Contents/"
    mkdir -p "$WIDGET/Contents/Resources"
    cp -R windows/assets/Landscapes "$BUNDLE/Contents/Resources/"
    cp -R windows/assets/Landscapes "$WIDGET/Contents/Resources/"
    cp windows/assets/baseline.json windows/assets/journals.json windows/assets/domestic-journals.json windows/assets/Summit.png "$BUNDLE/Contents/Resources/"
    PLIST="$WIDGET/Contents/Info.plist"
    cp CCFDDLWidget/Info.plist "$PLIST"
    plutil -replace CFBundleExecutable -string CCFDDLWidget "$PLIST"
    plutil -replace CFBundleIdentifier -string com.ccfddl.reminder.widget "$PLIST"
    plutil -replace CFBundleName -string CCFDDLWidget "$PLIST"
    plutil -replace CFBundlePackageType -string 'XPC!' "$PLIST"
    plutil -insert LSMinimumSystemVersion -string 14.0 "$PLIST"

    # WidgetKit 必须由 NSExtensionMain 初始化扩展上下文，再进入 Swift @main。
    swiftc "${FLAGS[@]}" -parse-as-library -application-extension \
        -Xlinker -e -Xlinker _NSExtensionMain \
        Shared/SharedModels.swift Shared/ConferenceScenery.swift CCFDDLWidget/CCFDDLWidget.swift -o "$WIDGET_BIN"
    swiftc "${FLAGS[@]}" Shared/*.swift CCFDDLReminder/*.swift -o "$BUNDLE/Contents/MacOS/CCFDDLReminder"
fi

cmp windows/assets/domestic-journals.json "$BUNDLE/Contents/Resources/domestic-journals.json"
cmp windows/assets/journals.json "$BUNDLE/Contents/Resources/journals.json"
cmp windows/assets/baseline.json "$BUNDLE/Contents/Resources/baseline.json"
for asset in windows/assets/Landscapes/*.jpg; do
    for target in "$BUNDLE" "$WIDGET"; do
        cmp "$asset" "$target/Contents/Resources/Landscapes/${asset##*/}"
    done
done
# 错误入口的二进制也能通过签名和 pluginkit 注册，必须另验。
if ! nm -arch arm64 -u "$WIDGET_BIN" | grep -E '(^|[[:space:]])_NSExtensionMain$' >/dev/null; then
    echo "构建失败：小组件缺少 NSExtensionMain 入口。" >&2
    exit 1
fi
mkdir -p "$BUNDLE/Contents/Resources"
cp "$ROOT/assets/AppIcon.icns" "$BUNDLE/Contents/Resources/AppIcon.icns"
codesign --force --sign - --entitlements "$ROOT/CCFDDLWidget/CCFDDLWidget.entitlements" "$BUNDLE/Contents/PlugIns/CCFDDLWidget.appex"
codesign --force --sign - "$BUNDLE"
codesign --verify --deep --strict "$BUNDLE"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$BUNDLE/Contents/Info.plist")
OUTPUT="$ROOT/.build-artifacts.noindex/CCFDDLReminder-$VERSION-macOS-AppleSilicon.zip"
ditto -c -k --sequesterRsrc --keepParent "$BUNDLE" "$OUTPUT"
echo "打包完成：$OUTPUT"
echo "运行 bash install.sh 安装；构建副本会自动清理。"
