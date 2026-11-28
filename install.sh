#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' CCFDDLReminder/Info.plist)
PACKAGE="$(pwd)/.build-artifacts.noindex/CCFDDLReminder-$VERSION-macOS-AppleSilicon.zip"
if [ ! -f "$PACKAGE" ]; then bash scripts/make_app.sh; fi
STAGING=$(mktemp -d /private/tmp/ccfddl-install.XXXXXX)
trap 'rm -rf "$STAGING"' EXIT
ditto -x -k "$PACKAGE" "$STAGING"
codesign --verify --deep --strict "$STAGING/CCFDDLReminder.app"
TARGET="$HOME/Applications/CCFDDLReminder.app"
mkdir -p "$HOME/Applications" .history.noindex
if [ -d "$TARGET" ]; then
    BACKUP="$(pwd)/.history.noindex/before-$(date +%Y%m%d-%H%M%S).zip"
    ditto -c -k --sequesterRsrc --keepParent "$TARGET" "$BACKUP"
    /usr/bin/killall -TERM CCFDDLReminder 2>/dev/null || true
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$TARGET" || true
    rm -rf "$TARGET"
fi
ditto "$STAGING/CCFDDLReminder.app" "$TARGET"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$TARGET"
pluginkit -a "$TARGET/Contents/PlugIns/CCFDDLWidget.appex"
pluginkit -e use -i com.ccfddl.reminder.widget
if [ $# -gt 0 ]; then
    open "$TARGET" --args "$@"
else
    open "$TARGET"
fi
echo "已安装 ${VERSION}：${TARGET}"
