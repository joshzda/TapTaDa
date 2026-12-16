#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "$*" >&2; exit 1; }

# Keep signing credentials in the login keychain. Never guess between teams.
requested="${TAPTADA_SIGNING_IDENTITY:-auto}"
build_flags=(-c release)
distribution=""
if [[ $# -ne 0 ]]; then
    [[ $# == 2 && "$1" == --distribution && -n "$2" ]] || fail "用法：Scripts/build.sh [--distribution 输出目录]"
    distribution="$2"
    [[ ! -e "$distribution" && ! -L "$distribution" ]] || fail "发布暂存目录已存在。"
    requested="-"
    build_flags+=(--arch arm64 --arch x86_64)
fi

identity="-"
if [[ "$requested" != "-" ]]; then
    available="$(security find-identity -v -p codesigning |
        awk '/"Apple Development: / && length($2) == 40 { print toupper($2) }' | sort -u)"
    if [[ "$requested" == auto || "$requested" == development ]]; then
        if [[ -z "$available" ]]; then
            [[ "$requested" == auto ]] || fail "未找到有效的 Apple Development 证书及私钥。请在 Xcode 的 Accounts 中创建。"
        elif [[ "$available" == *$'\n'* ]]; then
            fail "找到多个 Apple Development 证书。请将 TAPTADA_SIGNING_IDENTITY 设为目标证书的 SHA-1 指纹。"
        else
            identity="$available"
        fi
    else
        identity="$(printf '%s' "$requested" | tr '[:lower:]' '[:upper:]')"
        if ! [[ "$identity" =~ ^[A-F0-9]{40}$ ]] || ! grep -Fxq "$identity" <<< "$available"; then
            fail "指定的 Apple Development 签名身份不可用。"
        fi
    fi
fi

swift build "${build_flags[@]}"
output="$(swift build "${build_flags[@]}" --show-bin-path)"
stage="${distribution:-$(mktemp -d .build/TapTaDa-package.XXXXXXXX)}"
icons=".build/TapTaDa.iconset"
bundle="$stage/TapTaDa.app"
mkdir -p "$icons" "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
swift Scripts/Icon.swift "$icons"
iconutil -c icns "$icons" -o "$bundle/Contents/Resources/TapTaDa.icns"
cp Resources/Info.plist "$bundle/Contents/Info.plist"
install -m 755 "$output/TapTaDa" "$bundle/Contents/MacOS/TapTaDa"
[[ "$(plutil -extract CFBundleIdentifier raw "$bundle/Contents/Info.plist")" == com.joshzda.taptada ]] ||
    fail "Bundle ID 不匹配，已保留原应用。"

if [[ "$identity" == "-" ]]; then
    echo "使用本地临时签名（Ad Hoc）。"
else
    echo "使用 Apple Development 签名。"
fi
codesign --force --sign "$identity" "$bundle"
codesign --verify --strict --all-architectures "$bundle"

# A release is staged separately. Never replace the developer's signed app.
if [[ -n "$distribution" ]]; then
    exit 0
fi

entry="dist/TapTaDa.app"
app="dist/macOS/TapTaDa.app"
if [[ -d "$entry" && ! -L "$entry" && ! -e "$app" ]]; then
    mkdir -p dist/macOS
    mv "$entry" "$app"
fi
if [[ -e "$entry" || -L "$entry" ]]; then
    [[ "$entry" -ef "$app" ]] || fail "检测到两个不同的应用入口，已保留原文件。请检查 $entry 和 $app。"
fi

# An expired or missing certificate must not silently downgrade an existing build.
if [[ -e "$app/Contents/MacOS/TapTaDa" && "$requested" == auto ]]; then
    oldTeam="$(codesign -dv "$app" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
    newTeam="$(codesign -dv "$bundle" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
    if [[ -n "$oldTeam" && "$oldTeam" != "not set" && "$oldTeam" != "$newTeam" ]]; then
        fail "签名团队变化或证书不可用，已保留原应用。请检查 Xcode 证书。"
    fi
fi

# Keep the directory bookmarked by the Dock. Publish only the verified contents.
mkdir -p "$app"
swift - "$bundle/Contents" "$app/Contents" <<'SWIFT'
import Foundation
let files = FileManager.default
let source = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let target = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
if files.fileExists(atPath: target.path) {
    _ = try files.replaceItemAt(target, withItemAt: source, options: .usingNewMetadataOnly)
} else {
    try files.moveItem(at: source, to: target)
}
SWIFT
rmdir "$bundle" "$stage"
if [[ ! -L "$entry" ]]; then
    ln -s macOS/TapTaDa.app "$entry"
fi
codesign --verify --strict "$app"
echo "$PWD/$app"
