#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
destination="${1:-$PWD/build}"
target="${ARCH:-$(uname -m)}-apple-macos14.0"
mkdir -p "$destination"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pkg="$destination/团团光标.app"
mkdir -p "$pkg/Contents/MacOS" "$pkg/Contents/Resources" "$tmp/Tuantuan.iconset"
cp Info.plist "$pkg/Contents/"
cp ThirdPartyNotices.txt "$pkg/Contents/Resources/"
xcrun swiftc -O -whole-module-optimization Native/{Coat,Ear,Rig,Renderer,Trunk}.swift Tools/Icon.swift -o "$tmp/icon"
"$tmp/icon" "$tmp/Tuantuan.iconset"
iconutil -c icns "$tmp/Tuantuan.iconset" -o "$pkg/Contents/Resources/Tuantuan.icns"
xcrun swiftc -target "$target" -O -whole-module-optimization Native/*.swift -o "$tmp/Tuantuan"
cp "$tmp/Tuantuan" "$pkg/Contents/MacOS/Tuantuan"
codesign --force --sign - "$pkg"
codesign --verify --strict "$pkg"
echo "$pkg"
