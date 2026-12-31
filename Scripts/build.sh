#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
stage="$(mktemp -d "$PWD/build/staging.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/DockBlink.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/"
if [[ -f Resources/AppIcon.icns ]]; then
    cp Resources/AppIcon.icns "$app/Contents/Resources/"
fi
sources=()
while IFS= read -r name; do sources+=("$name"); done < <(find DockBlink -name '*.swift' | LC_ALL=C sort)
xcrun swiftc -target "$(uname -m)-apple-macosx15.0" -swift-version 5 -parse-as-library -O -whole-module-optimization \
  -module-name DockBlink "${sources[@]}" -o "$app/Contents/MacOS/DockBlink"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
mkdir -p "build/$version"
target="$PWD/build/$version/DockBlink.app"
if [[ -e "$target" ]]; then
    [[ ! -L "$target" && "$(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist")" == local.dockblink.DockBlink ]] || exit 1
    mv "$target" "$stage/previous.app"
fi
mv "$app" "$target" || { mv "$stage/previous.app" "$target"; exit 1; }
printf 'Built %s\n' "$target"
