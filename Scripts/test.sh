#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
xcrun swiftc -swift-version 5 -parse-as-library DockBlink/Core/*.swift Tests/CoreTests.swift -o build/core-tests
build/core-tests
if [[ "${1:-}" == --ui ]]; then
    xcrun swiftc -swift-version 5 -parse-as-library DockBlink/*/*.swift DockBlink/Preferences.swift Tests/UIHarness.swift -o build/ui
    build/ui
    build/ui --stress
    xcrun swiftc -swift-version 5 -O -parse-as-library DockBlink/Core/*.swift DockBlink/System/AX.swift Tests/OwnWindows.swift -o build/check-own
    build/check-own
fi
