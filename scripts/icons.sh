#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
iconset="$temp/AppIcon.iconset"
mkdir "$iconset"
swift scripts/generate_icon.swift assets/AppIcon-1024.png
for side in 16 32 128 256 512; do
    sips -z "$side" "$side" assets/AppIcon-1024.png --out "$iconset/icon_${side}x${side}.png" >/dev/null
    sips -z "$((side * 2))" "$((side * 2))" assets/AppIcon-1024.png --out "$iconset/icon_${side}x${side}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o assets/AppIcon.icns
cp "$iconset/icon_128x128@2x.png" assets/AppIcon-preview.png
cp "$iconset/icon_512x512.png" windows/assets/icon.png
