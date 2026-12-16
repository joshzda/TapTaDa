#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
output="$(swift build -c release --show-bin-path)"
icons=".build/TapTaDa.iconset"
# Some long-running clients still cache the pre-rename bundle ID at the
# old URL. Keep that entry, but build and sign a single, stable real bundle.
entry="dist/TapTaDa.app"
app="dist/macOS/TapTaDa.app"
mkdir -p dist/macOS
if [[ -d "$entry" && ! -L "$entry" && ! -e "$app" ]]; then
    mv "$entry" "$app"
fi
mkdir -p "$app"
if [[ ! -e "$entry" && ! -L "$entry" ]]; then
    ln -s macOS/TapTaDa.app "$entry"
fi
if [[ ! "$entry" -ef "$app" ]]; then
    echo "检测到两个不同的 TapTaDa 应用包，已保留原文件。请检查 $entry 和 $app。" >&2
    exit 1
fi
mkdir -p "$icons" "$app/Contents/MacOS" "$app/Contents/Resources"
swift Scripts/Icon.swift "$icons"
iconutil -c icns "$icons" -o "$app/Contents/Resources/TapTaDa.icns"
cp Resources/Info.plist "$app/Contents/Info.plist"
install -m 755 "$output/TapTaDa" "$app/Contents/MacOS/TapTaDa"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
[[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.taptada.launcher ]]
echo "$PWD/$app"
