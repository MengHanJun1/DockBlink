<p align="center">
  <img src="Docs/Images/Icon.png" width="112" height="112" alt="DockBlink">
</p>

<h1 align="center">DockBlink</h1>

<p align="center"><strong>Hover over a Dock icon. See every window. Pick the one you want.</strong></p>

<p align="center">
  macOS 15+ &nbsp; · &nbsp; Swift / AppKit / SwiftUI &nbsp; · &nbsp; <a href="LICENSE">MIT</a> &nbsp; · &nbsp; <a href="README.md">简体中文</a>
</p>

![DockBlink shows three document windows above the Studio icon in the Dock](Docs/Images/Preview.png)

<p align="center"><sub>Illustration using the actual preview panel and sample documents.</sub></p>

Five Finder windows open? Hover over Finder in the Dock and click the thumbnail you recognize. DockBlink tries to bring just that window forward.

DockBlink is a native macOS menu bar utility. Dock clicks, drag and drop, context menus and Command–Tab keep their usual behavior.

## Features

- **Window previews.** Each independent window gets a thumbnail and a title. The list updates when windows open or close. Browser tabs stay inside their window.
- **Hover without losing focus.** The panel follows the Dock along the bottom, left or right edge. Move into it to keep it open, or move away to dismiss it.
- **Target a specific window.** DockBlink uses the window’s Accessibility object and attempts to restore minimized windows on selection. If the window has closed, the action is cancelled.
- **On-demand screenshots.** DockBlink requests individual still images. You can still select windows by title if an image is unavailable.

## DockBlink in action

Hovering over Chrome in the Dock reveals four windows. The leftmost thumbnail shows DockBlink’s own release page.

![DockBlink displaying four Chrome window previews above the macOS Dock](Docs/Images/Chrome.jpg)

<p align="center"><sub>Some content and titles were redacted before publication. DockBlink does not automatically blur previews.</sub></p>

## Build and install

Use macOS 15 or later with Xcode Command Line Tools or full Xcode including a macOS 15 or newer SDK. The command-line build has been tested on Apple Silicon. There are no third-party runtime dependencies and no paid developer account is required.

1. If you need the command-line tools, run `xcode-select --install` and complete the system installer.
2. Clone or download the source. From the directory containing `DockBlink.xcodeproj`, run the following commands.

```sh
./Scripts/build.sh
./Scripts/install.sh
open /Applications/DockBlink.app
```

The build produces `build/<version>/DockBlink.app`. The installer needs write access to `/Applications`. Quit DockBlink before upgrading. The installer backs up the previous app to `build/previous.*/DockBlink.app.zip`. You can also copy the app to `~/Applications` and grant permissions from that location.

## First launch

Click the **cat in the menu bar** and choose **设置与权限** (Settings & Permissions). Opening the app again brings back the settings window. The app interface is currently in Simplified Chinese.

| Permission | Purpose | Without it |
| --- | --- | --- |
| Accessibility | Identify the Dock item, list windows and focus the selected window | Dock previews are paused |
| Screen Recording | Capture individual window thumbnails | Title-only selection still works with Accessibility |

Grant the permissions to your installed copy in **System Settings → Privacy & Security**. Quit and reopen the app if macOS asks you to.

Use the menu bar to pause or resume previews. Under **预览** (Preview), adjust the hover delay (200 ms), dismissal delay (180 ms), card width (240 pt) and corner radius (14 pt). These values are the defaults. You can disable images, skip apps with a single window or hide minimized windows. Under **排除应用** (Excluded Apps), choose apps that should retain only the standard Dock behavior.

## Privacy

Window images are cached briefly in memory and never written to disk. DockBlink does not continuously record the desktop, capture audio, upload window contents or collect telemetry. Preferences stay on your Mac. Input Monitoring, Full Disk Access and changes to system security settings are unnecessary.

## Troubleshooting

**Why is an enabled permission still reported as missing?**

Local builds use ad hoc signing by default. After a rebuild, macOS may associate an existing grant with the previous binary. Run `./Scripts/lab.sh status` to check the copy in `/Applications`. Quit DockBlink, remove the stale entry from the affected permission pane and add the installed copy again. Leave working permissions alone.

**Why do some windows show a placeholder?**

Fully overlapping windows with identical titles can be ambiguous. Minimized, hidden or protected windows may also lack a current image. DockBlink displays a previous preview or a placeholder when needed. Moving one overlapping window slightly may help.

**Will only the selected window come forward?**

DockBlink targets the selected window first. Unhiding an app can restore multiple windows. Full screen, Spaces, Stage Manager and the target app’s own behavior may affect focus and stacking. DockBlink never moves or minimizes sibling windows to force a particular result.

## Contributing

Run `./Scripts/test.sh` to check window matching, hover timing, geometry and caching. See the [development guide](Docs/Development.md) for Xcode builds, integration tests and bug reports. Redact private titles, URLs and filenames from reports.

## Acknowledgements and license

[DockDoor](https://github.com/ejbills/DockDoor), [AltTab](https://github.com/lwouis/alt-tab-macos) and [Rectangle](https://github.com/rxhanson/Rectangle) informed the technical research. DockBlink uses its own implementation built on public macOS APIs.

Released under the [MIT License](LICENSE).
