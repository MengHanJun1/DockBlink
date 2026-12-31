#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
origin="$PWD/build/$version/DockBlink.app"
target="/Applications/DockBlink.app"
codesign --verify --strict "$origin"
[[ "$(plutil -extract CFBundleIdentifier raw "$origin/Contents/Info.plist")" == local.dockblink.DockBlink ]]
if [[ -e "$target" || -L "$target" ]]; then
    [[ ! -L "$target" && "$(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist")" == local.dockblink.DockBlink ]] || {
        echo "Unrecognized app at $target. No changes made." >&2
        exit 1
    }
    codesign --verify --strict "$target"
    if diff -qr "$origin" "$target" >/dev/null; then
        echo "Already installed, no signature or permission changes."
        exit 0
    fi
    if pgrep -x DockBlink >/dev/null; then
        echo 'Quit DockBlink before installing.' >&2
        exit 1
    fi
    backup="$(mktemp -d "$PWD/build/previous.XXXXXX")"
    # Preserve the signed bundle for rollback without keeping a competing
    # launchable .app with the same bundle ID registered on this Mac.
    ditto -c -k --keepParent --sequesterRsrc "$target" "$backup/DockBlink.app.zip"
    ditto -x -k "$backup/DockBlink.app.zip" "$backup/verify"
    codesign --verify --strict "$backup/verify/DockBlink.app"
    diff -qr "$target" "$backup/verify/DockBlink.app"
    rm -r "$backup/verify"
    mv "$target" "$backup/"
    echo "Previous version: $backup/DockBlink.app.zip"
fi
if ! ditto "$origin" "$target" || ! codesign --verify --strict "$target"; then
    if [[ -d "$target" ]]; then mv "$target" "$(mktemp -d "$PWD/build/incomplete.XXXXXX")/"; fi
    if [[ -n "${backup:-}" ]]; then mv "$backup/DockBlink.app" "$target"; fi
    exit 1
fi
if [[ -n "${backup:-}" ]]; then
    rm -r "$backup/DockBlink.app"
    echo "A new ad hoc signature may require new permission decisions. Check Scripts/lab.sh status."
fi
echo "Installed $target"
