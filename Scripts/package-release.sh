#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "$*" >&2; exit 1; }

# Validate the tag and the Release type against the checked-out commit.
[[ $# == 2 ]] || fail "用法：Scripts/package-release.sh <标签> <是否预发行 true|false>"
plist=Resources/Info.plist
version="$(plutil -extract CFBundleShortVersionString raw -expect string "$plist")"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "应用版本格式错误。"
if plutil -type TapTaDaBeta "$plist" >/dev/null 2>&1; then
    beta="$(plutil -extract TapTaDaBeta raw -expect integer "$plist")"
    [[ "$beta" =~ ^[1-9][0-9]*$ && "$2" == true ]] || fail "beta 版本只能用于预发行版。"
    version="$version-beta.$beta"
else
    [[ "$2" == false ]] || fail "预发行版缺少 TapTaDaBeta。"
fi
[[ "${1#v}" == "$version" ]] || fail "标签与应用版本不符，预期为 v${version}。"

destination="$PWD/dist/release"
name="TapTaDa-$version.dmg"
mkdir -p "$destination" .build
[[ ! -e "$destination/$name" && ! -e "$destination/$name.sha256" ]] || fail "同名发布文件已存在。"
work="$(mktemp -d "$PWD/.build/release.XXXXXXXX")"
trap 'rm -r -- "$work"' EXIT
image="$work/image"
./Scripts/build.sh --distribution "$image"
app="$image/TapTaDa.app"
cmp "$plist" "$app/Contents/Info.plist"
lipo "$app/Contents/MacOS/TapTaDa" -verify_arch arm64 x86_64
for arch in arm64 x86_64; do
    signature="$(codesign -dv --arch "$arch" "$app" 2>&1)"
    grep -qx 'Signature=adhoc' <<< "$signature" || fail "$arch 缺少临时签名。"
done

ln -s /Applications "$image/Applications"
hdiutil create -quiet -volname TapTaDa -srcfolder "$image" -fs HFS+ -format UDZO "$work/$name"
hdiutil verify -quiet "$work/$name"
(
    cd "$work"
    shasum -a 256 "$name" > "$name.sha256"
    shasum -a 256 -c "$name.sha256"
    mv "$name" "$name.sha256" "$destination/"
)
