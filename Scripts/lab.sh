#!/bin/bash
# Only opt in to the focus test when the desktop is free for a few seconds.
set -euo pipefail
cd -P "$(dirname "$0")/.."
root="$PWD/build/lab"
app=/Applications/DockBlink.app
mkdir -p "$root"
compile_frames() {
    xcrun swiftc -swift-version 5 -O -parse-as-library DockBlink/Core/*.swift \
        DockBlink/System/*.swift DockBlink/UI/Preview.swift DockBlink/UI/FinderLab.swift \
        DockBlink/Regression.swift Tests/FinderFrames.swift -o "$root/frames"
}
run_lab() {
    local log
    log="$(mktemp "$root/probe.XXXXXX")"
    open -n -W -g --stdout "$log" --stderr "$log.err" \
        --env "DOCKBLINK_FIXTURE_ROOT=$root" "$app" --args "$@"
    cat "$log"
    mv "$log.err" "$root/diagnostic.err"
    mv "$log" "$root/result.log"
    # The GUI process exits normally even when an integration check was skipped.
    case "$*" in
        --status) grep -Eq '^accessibility=(true|false) screen=(true|false)$' "$root/result.log" ;;
        --check-chrome|--check-ego) grep -E '^single-frame received=[1-9][0-9]*/[1-9][0-9]* ' "$root/result.log" |
            awk -F'[=/ ]' '($3 == $4) { ok=1 } END {exit !ok}' ;;
        *--clean-fixtures*) grep -q '^closed test folders=5$' "$root/result.log" ;;
        --verify-lab*)
            if [[ "$*" == *--focus* ]]; then
                grep -q '^adaptive attempts=100 focus=100 z-verified=100 siblings-stable=100 frames-stable=100 ' "$root/result.log" || return 1
            fi
            grep -q '^dock: Finder center resolved=true$' "$root/result.log" || return 1
            grep -q '^single-frame received=5/5 ' "$root/result.log" ;;
    esac
}
case "${1:-check}" in
    status) run_lab --status ;;
    chrome-live) run_lab --check-chrome ;;
    ego-live) run_lab --check-ego ;;
    prepare)
        for i in {1..5}; do
            mkdir -p "$root/DockBlink-Test-$i"
            open -g "$root/DockBlink-Test-$i"
            sleep 0.4
        done
        ;;
    check) run_lab --verify-lab ;;
    focus) run_lab --verify-lab --focus ;;
    frames)
        compile_frames
        "$root/frames" | tee "$root/frames.log"
        grep -q '^dock: Finder center resolved=true$' "$root/frames.log"
        grep -q '^single-frame received=5/5 ' "$root/frames.log"
        ;;
    chrome|chrome-private)
        xcrun swiftc -swift-version 5 -O -parse-as-library DockBlink/Core/*.swift \
            DockBlink/System/*.swift DockBlink/UI/Preview.swift DockBlink/UI/FinderLab.swift \
            Tests/ChromeFixtures.swift -o "$root/chrome-check"
        if [[ "$1" == chrome-private ]]; then
            "$root/chrome-check" --incognito
        else
            "$root/chrome-check"
        fi
        ;;
    panel|browser-panel)
        harness="Tests/FinderPanel.swift"
        if [[ "$1" == browser-panel ]]; then harness="Tests/BrowserPanel.swift"; fi
        xcrun swiftc -swift-version 5 -O -D DOCKBLINK_LAB -parse-as-library \
            DockBlink/Core/*.swift DockBlink/System/*.swift DockBlink/UI/Preview.swift \
            DockBlink/UI/FinderLab.swift DockBlink/Preferences.swift DockBlink/PreviewController.swift \
            DockBlink/Regression.swift "$harness" -o "$root/$1"
        "$root/$1"
        ;;
    clean)
        compile_frames
        DOCKBLINK_FIXTURE_ROOT="$root" "$root/frames" --clean-fixtures | tee "$root/cleanup.log"
        grep -q '^closed test folders=5$' "$root/cleanup.log"
        ;;
    *) echo 'Usage: Scripts/lab.sh [status|prepare|check|focus|frames|panel|browser-panel|chrome|chrome-private|chrome-live|ego-live|clean]' >&2; exit 1 ;;
esac
