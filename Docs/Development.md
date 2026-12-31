# Developing DockBlink

## Local builds

The command-line path uses `xcrun swiftc`, AppKit, SwiftUI, Application Services, Core Graphics and ScreenCaptureKit. The app targets macOS 15 and compiles in Swift 5 language mode. The tested toolchain is Apple Swift 6.1.2 with the macOS 15.5 SDK on Apple Silicon.

```sh
./Scripts/build.sh
./Scripts/test.sh
```

The build script defaults to ad hoc signing. Set the environment variable `SIGN_IDENTITY` to use an existing local signing identity. The app is a menu bar agent with bundle identifier `local.dockblink.DockBlink`. Keep a single installed copy when checking permissions. System privacy decisions may differ between builds.

To work in Xcode, open [DockBlink.xcodeproj](../DockBlink.xcodeproj) and choose the shared DockBlink scheme. With full Xcode selected, the command-line equivalent is below.

```sh
xcodebuild -project DockBlink.xcodeproj -scheme DockBlink \
  -configuration Release -derivedDataPath build/Xcode build
```

## Code map

| Area | Starting point |
| --- | --- |
| App lifecycle, menu and permissions | [App.swift](../DockBlink/App.swift), [Settings.swift](../DockBlink/UI/Settings.swift) |
| Dock hit testing and notifications | [DockProbe.swift](../DockBlink/System/DockProbe.swift) |
| Hover state, placement and cancellation | [Hover.swift](../DockBlink/Core/Hover.swift), [PreviewController.swift](../DockBlink/PreviewController.swift) |
| AX window discovery and activation | [WindowService.swift](../DockBlink/System/WindowService.swift) |
| Matching, frame capture and caching | [Matching.swift](../DockBlink/Core/Matching.swift), [Capture.swift](../DockBlink/System/Capture.swift) |
| Nonactivating panel and cards | [Preview.swift](../DockBlink/UI/Preview.swift) |

Window identity and image identity are separate. A card holds an AX window token. ScreenCaptureKit supplies window IDs for images. A proposed match needs the correct process and geometry and must remain unambiguous. Keep this invariant when adding compatibility rules.

## Test safety

The default suite uses synthetic data. All commands below are optional. Run GUI tests in a local desktop session. Use disposable windows and stop typing during focus tests. The installed app and standalone test runners may have different permissions. None of the scripts reset privacy decisions.

| Command | Behavior |
| --- | --- |
| `./Scripts/test.sh --ui` | Runs the core tests, presents sample panels, checks 1,000 show/hide cycles and captures the test process’s own solid-color windows. Sample UI renders stay under `build/`. |
| `./Scripts/lab.sh status` | Checks the two permission flags of `/Applications/DockBlink.app` without prompting. |
| `./Scripts/lab.sh prepare` | Creates and opens five folders under `build/lab/`. They must appear as separate Finder windows. |
| `./Scripts/lab.sh check` | Checks the Finder Dock icon, fixture windows and single-frame capture through the installed app. |
| `./Scripts/lab.sh focus` | Repeatedly brings the five test windows forward and verifies focus, order and geometry. Stops on a failed selection. |
| `./Scripts/lab.sh frames` | Runs the standalone frame test against the prepared Finder windows. |
| `./Scripts/lab.sh panel` | Supplies test coordinates to the preview controller, minimizes and restores the third Finder fixture, and tests dismissal. |
| `./Scripts/lab.sh clean` | Attempts to close only Finder fixtures with verified names and matching folder URLs. Leaves the directories on disk. |
| `./Scripts/lab.sh chrome` or `chrome-private` | Creates a temporary Chrome profile and offline same-title pages. Checks ambiguous geometry, activation and stale handles, then removes the test profile. |
| `./Scripts/lab.sh chrome-live` or `ego-live` | Captures eligible windows of the running browser using the installed app. Reports counts and timing only. |
| `./Scripts/lab.sh browser-panel` | Exercises the panel with open Chrome and ego lite windows, using test coordinates and an isolated preferences domain. |

## Submitting changes

Keep changes focused. Include the macOS version, chip, Dock position, display setup, reproduction steps and expected versus observed behavior. A short example with test windows is best. Avoid sharing private window titles, screen contents, browsing data or signing credentials.

Run the core suite for every change. For interface changes, check light and dark appearances, a single window and a grid of windows. If you add Swift files, include them in the DockBlink Xcode target as well as the appropriate test runner.

## Artwork

The [peeking cat source](../Resources/Artwork/PeekingCat.png) was created with OpenAI image generation for this project. [Icon.swift](../Scripts/Icon.swift) fits it to the macOS icon canvas and produces the full icon set. The menu bar uses a separate [monochrome vector](../DockBlink/UI/StatusArtwork.swift). To regenerate the bundled icon, run these commands before building.

```sh
xcrun swift Scripts/Icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
```
