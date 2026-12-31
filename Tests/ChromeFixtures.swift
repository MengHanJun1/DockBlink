import AppKit
import ScreenCaptureKit

/// Starts an ephemeral profile owned by this test, with three offline same-title pages.
/// Will not attach to an existing Chrome process or inspect an existing profile.
@main
struct ChromeFixtures {
    @MainActor static func main() async {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        guard AXIsProcessTrusted(), CGPreflightScreenCaptureAccess() else {
            print("Runner has no existing access")
            exit(2)
        }
        do { try await run() }
        catch { print("Fixture setup failed: \((error as NSError).code)"); exit(1) }
    }

    @MainActor static func run() async throws {
        let fm = FileManager.default
        let folder = URL(fileURLWithPath: fm.currentDirectoryPath)
            .appendingPathComponent("build/lab/chrome-" + UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let title = "DockBlink-" + UUID().uuidString.prefix(10)
        let service = WindowService()
        let intent = Intent()
        var processes = [Process]()
        let colors = ["red", "lime", "blue"]
        func wait(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
        for i in 0..<3 {
            let page = folder.appendingPathComponent("\(i).html")
            let document = "<!doctype html><title>\(title)</title><body style='background:\(colors[i])'></body>"
            try document.write(to: page, atomically: true, encoding: .utf8)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
            process.arguments = ["--user-data-dir=\(folder.path)/profile", "--no-first-run",
                                 "--no-default-browser-check", "--disable-extensions", "--disable-sync",
                                 "--disable-background-networking", "--disable-component-update",
                                 "--window-position=\(50+i*45),\(70+i*30)", "--window-size=780,530",
                                 "--new-window", page.absoluteString]
            if CommandLine.arguments.contains("--incognito") {
                process.arguments?.insert("--incognito", at: 1)
            }
            process.standardError = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            try process.run()
            processes.append(process)
            await wait(i == 0 ? 1950 : 550)
        }
        let pid = processes[0].processIdentifier
        guard processes[0].isRunning, let chrome = NSRunningApplication(processIdentifier: pid),
              chrome.bundleIdentifier == "com.google.Chrome" else {
            print("Isolated browser process not found")
            exit(2)
        }
        func rows() async -> [WindowRow] {
            await withCheckedContinuation { response in
                service.windows(of: chrome.processKey, intent: intent) {
                    response.resume(returning: ($0 ?? []).filter { $0.title.contains(title) })
                }
            }
        }
        var batch = await rows()
        for _ in 0..<20 where batch.count != 3 {
            await wait(125)
            batch = await rows()
        }
        let equal = Set(batch.map(\.title)).count == 1
        let ids = Set(batch.map(\.id))
        print("Chrome windows=\(batch.count) tokens=\(ids.count) same-title=\(equal)")
        var passed = false
        if equal && ids.count == 3 && batch.count == 3 {
            // Some launches put every new window at the initial browser's origin.
            // Control only the test process, before invoking the preview service.
            let root = AX.app(pid)
            let windows: [AXUIElement] = AX.read(root, kAXWindowsAttribute) ?? []
            let testWindows = windows.filter { (AX.read($0, kAXTitleAttribute) as String?)?.contains(title) == true }
            let model = CardModel()
            let capture = Capture(model)
            model.pictures = true
            var overlapSafe = false
            if testWindows.count == 3 {
                var same = CGPoint(x: 70, y: 80)
                if let point = AXValueCreate(.cgPoint, &same) {
                    for element in testWindows {
                        _ = AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, point)
                    }
                }
                await wait(350)
                let overlap = await rows()
                model.rows = overlap
                capture.show(overlap, scale: 2, initialCount: 3)
                for _ in 0..<70 where model.unavailable.count != 3 && model.images.isEmpty { await wait(15) }
                overlapSafe = overlap.count == 3 && overlap.allSatisfy { $0.frame != nil && $0.frame == overlap.first?.frame }
                    && model.images.isEmpty && model.unavailable.count == 3
                print("overlap fallback=\(overlapSafe) placeholders=\(model.unavailable.count)")
                capture.cancel(clearCache: true)
                for (index, element) in testWindows.enumerated() {
                    var origin = CGPoint(x: 70 + index * 54, y: 80 + index * 44)
                    if let point = AXValueCreate(.cgPoint, &origin) {
                        _ = AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, point)
                    }
                }
            }
            await wait(460)
            batch = await rows()
            if let testTitle = batch.first?.title, testTitle.contains(title) {
                print("AX test title",testTitle.replacingOccurrences(of:title, with:"<page>"))
            }
            model.rows = batch
            let start = ProcessInfo.processInfo.systemUptime
            capture.show(batch, scale: 2, initialCount: 3)
            for _ in 0..<200 where model.images.count < 3 { await wait(15) }
            let elapsed = Int((ProcessInfo.processInfo.systemUptime - start)*1000)
            if model.images.count != 3 {
                let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                for row in batch {
                    print("AX", row.frame ?? .zero, "title-equals-page=\(row.title == title)")
                }
                for w in content?.windows ?? [] where w.owningApplication?.processID == pid && w.windowLayer == 0 && w.title?.contains(title) == true {
                    print("SCK", w.frame, w.title!.replacingOccurrences(of:title, with:"<page>"))
                }
            }
            var seen = Set<Int>()
            var verified = 0
            var visual = 0
            for row in batch.reversed() {
                guard let image = model.images[row.id] else { continue }
                let bitmap = NSBitmapImageRep(cgImage: image)
                guard let color = bitmap.colorAt(x: image.width/2, y: image.height/2)?.usingColorSpace(.sRGB) else { continue }
                let rgb = [color.redComponent, color.greenComponent, color.blueComponent]
                guard let highest = rgb.max(), let channel = rgb.firstIndex(of: highest),
                      highest - (rgb.min() ?? 0) > 0.5 else { continue }
                seen.insert(channel)
                let result: ActivationResult = await withCheckedContinuation { response in
                    service.select(row, intent: intent) { response.resume(returning: $0) }
                }
                guard result == .focused else { print("activation \(result.rawValue)"); break }
                await wait(90)
                let root = AX.app(pid)
                guard let focused = AX.element(root, kAXFocusedWindowAttribute),
                      let data = AX.snapshot(focused, [kAXPositionAttribute, kAXSizeAttribute]),
                      let rect = AX.frame(data), let expected = row.frame, Matcher.aligned(rect, expected) else { break }
                let listing = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0) as? [[String: Any]] ?? []
                let top = listing.first { ($0[kCGWindowOwnerPID as String] as? Int32) == pid &&
                    ($0[kCGWindowLayer as String] as? Int) == 0 }
                guard let dictionary = top?[kCGWindowBounds as String] as? NSDictionary,
                      let bounds = CGRect(dictionaryRepresentation: dictionary), Matcher.aligned(bounds, expected) else { break }
                verified += 1
                // Independently select the frontmost test window by CG id, not the
                // matcher's result, and check its color against the clicked image.
                guard let number = top?[kCGWindowNumber as String] as? UInt32,
                      let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true),
                      let actual = content.windows.first(where: { $0.owningApplication?.processID == pid &&
                        $0.windowID == number && $0.title == title }) else { break }
                let config = SCStreamConfiguration()
                config.width = 320; config.height = 218
                config.ignoreShadowsSingleWindow = true
                config.showsCursor = false
                guard let image = try? await SCScreenshotManager.captureImage(
                        contentFilter: SCContentFilter(desktopIndependentWindow: actual), configuration: config),
                      let rgb = NSBitmapImageRep(cgImage: image).colorAt(x: image.width/2, y: image.height/2)?.usingColorSpace(.sRGB)
                else { break }
                let components = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
                if components[channel] > 0.7 && components[channel] == components.max() { visual += 1 }
            }
            print("frames=\(model.images.count)/3 colors=\(seen.count) focused-and-front=\(verified)/3 frame-time=\(elapsed)ms")
            print("selected image vs foreground content=\(visual)/3")
            passed = verified == 3 && seen.count == 3 && visual == 3 && overlapSafe
            // Closing one dedicated blank fixture must not send a stale click
            // to a sibling that has the same title.
            if passed, let stale = batch.first,
               let win = AX.element(root, kAXFocusedWindowAttribute),
               let name: String = AX.read(win, kAXTitleAttribute), name.contains(title),
               let rect = AX.snapshot(win, [kAXPositionAttribute, kAXSizeAttribute]).flatMap(AX.frame),
               let expected = stale.frame, Matcher.aligned(rect, expected),
               let close = AX.element(win, kAXCloseButtonAttribute),
               AXUIElementPerformAction(close, kAXPressAction as CFString) == .success {
                await wait(320)
                let result: ActivationResult = await withCheckedContinuation { response in
                    service.select(stale, intent: intent) { response.resume(returning: $0) }
                }
                let remaining = await rows()
                model.rows = remaining
                capture.show(remaining, scale: 2, initialCount: 2)
                await wait(350)
                let removed = remaining.count == 2 && Set(model.images.keys) == ids.subtracting([stale.id])
                print("closed-window click=\(result.rawValue) two remaining thumbnails=\(removed)")
                passed = removed && result == .stale
            } else {
                print("close test skipped")
                passed = false
            }
            capture.cancel(clearCache: true)
        }
        intent.cancel()
        service.clear()
        if processes[0].isRunning { chrome.terminate() }
        for _ in 0..<50 where processes[0].isRunning { await wait(100) }
        if !processes.contains(where: { $0.isRunning }) {
            try fm.removeItem(at: folder)
            print("temporary profile removed")
        } else {
            print("test profile still in use")
            passed = false
        }
        exit(passed ? 0 : 1)
    }
}
