import AppKit

/// Inject coordinates at the controller boundary, never move the system mouse.
/// The hit test, AX windows, screen content, NSPanel, timers and refreshes are real.
@main
struct FinderPanel {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        DispatchQueue.main.async {
            Task { @MainActor in
                let status = await run()
                fflush(stdout)
                exit(status)
            }
        }
        app.run()
    }

    @MainActor static func run() async -> Int32 {
        guard AXIsProcessTrusted(), CGPreflightScreenCaptureAccess(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first,
              let list = DockProbe.list(AX.app(dock.processIdentifier)),
              let items: [AXUIElement] = AX.read(list, kAXChildrenAttribute),
              let finder = items.first(where: { (AX.read($0, kAXURLAttribute) as URL?)?.lastPathComponent == "Finder.app" }),
              let info = AX.snapshot(finder, [kAXPositionAttribute, kAXSizeAttribute]),
              let bounds = AX.frame(info), let primary = NSScreen.screens.first else {
            print("Missing permissions or Finder Dock item")
            return 2
        }
        let center = CGPoint(x: bounds.midX, y: primary.frame.maxY - bounds.midY)
        let outside = CGPoint(x: primary.frame.midX, y: primary.frame.maxY - 30)
        let prefs = Preferences()
        prefs.enabled = true
        prefs.thumbnails = true
        prefs.showSingle = true
        prefs.delay = 200
        prefs.dismissal = 180
        let controller = PreviewController(prefs)
        let allowed = Set((1...5).map { "DockBlink-Test-\($0)" })
        controller.fixtureAllowed = { $0.owner.bundleID == "com.apple.finder" && allowed.contains($0.title) }
        controller.configure()
        defer { controller.stop() }
        let host = controller.host, model = host.model
        let original = NSWorkspace.shared.frontmostApplication?.processIdentifier
        func pause(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
        func now() -> Double { ProcessInfo.processInfo.systemUptime }
        func wait(_ interval: Double, _ test: () -> Bool) async -> Bool {
            let deadline = now() + interval
            while !test(), now() < deadline { await pause(10) }
            return test()
        }
        var failed = 0
        func verify(_ passed: Bool, _ name: String) {
            print(passed ? "PASS" : "FAIL", name)
            if !passed { failed += 1 }
        }
        controller.sample(center)
        await pause(75)
        controller.sample(outside)
        await pause(300)
        verify(host.frame == nil && model.rows.isEmpty, "cancel dwell")
        let start = now()
        controller.sample(center)
        guard await wait(2.5, { host.frame != nil }), let frame = host.frame else {
            print("FAIL panel did not appear")
            return 1
        }
        let latency = Int((now() - start) * 1000)
        verify(latency >= 190, "panel after dwell; observed \(latency)ms including 200ms dwell")
        verify(Set(model.rows.map(\.title)) == allowed && model.rows.count == 5, "five independent fixture cards")
        verify(await wait(3, { model.images.count == 5 }), "five real images in panel")
        print("observed all frames including dwell=\(Int((now() - start) * 1000))ms")
        let ids = Set(model.rows.map(\.id))
        verify(ids.count == 5 && Set(model.images.keys) == ids, "each card owns one frame")
        verify(original == NSWorkspace.shared.frontmostApplication?.processIdentifier &&
               NSApp.windows.contains(where: { $0 is PassivePanel && $0.isVisible && !$0.isKeyWindow }),
               "passive panel preserves foreground app")
        let inside = CGPoint(x: frame.midX, y: frame.midY)
        controller.sample(inside)
        await pause(460)
        verify(host.frame != nil, "panel retained across close deadline")
        controller.sample(outside)
        await pause(110)
        controller.sample(inside)
        await pause(340)
        verify(host.frame != nil, "return during grace period")
        controller.sample(outside)
        verify(await wait(1, { host.frame == nil && model.rows.isEmpty && model.images.isEmpty }), "dismiss and clear")
        let warm = now()
        controller.sample(center)
        verify(await wait(2, { model.images.count == 5 }), "reopen with images")
        print("observed reopen including dwell=\(Int((now() - warm) * 1000))ms")
        verify(ids == Set(model.rows.map(\.id)), "retained identities")
        controller.sample(inside)
        await pause(150)
        let root = FileManager.default.currentDirectoryPath + "/build/lab"
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first,
              let windows: [AXUIElement] = AX.read(AX.app(app.processIdentifier), kAXWindowsAttribute),
              let third = windows.first(where: {
                  AX.read($0, kAXTitleAttribute) as String? == "DockBlink-Test-3" &&
                  Regression.verifiedFixture($0, root: root)
              }), AX.read(third, kAXMinimizedAttribute) as Bool? == false else {
            print("Cannot safely identify test folder for minimize check.")
            return 1
        }
        defer {
            if AX.read(third, kAXMinimizedAttribute) as Bool? == true {
                AX.writeBool(third, kAXMinimizedAttribute, false)
            }
        }
        let thirdID = model.rows.first { $0.title == "DockBlink-Test-3" }?.id
        verify(AX.writeBool(third, kAXMinimizedAttribute, true), "minimize dedicated test window")
        verify(await wait(2, { model.rows.contains { $0.id == thirdID && $0.minimized } }),
               "minimized row observed")
        if let thirdID {
            verify(model.previous.contains(thirdID) || model.unavailable.contains(thirdID),
                   "minimized card shows cached preview or placeholder")
        }
        await pause(350)
        var result: ActivationResult?
        controller.activation = { result = $0 }
        if let target = model.rows.first(where: { $0.title == "DockBlink-Test-3" }) { model.choose?(target) }
        verify(await wait(1.5, { result != nil }) && result == .focused && host.frame == nil, "selection callback and focus")
        verify(AX.read(third, kAXMinimizedAttribute) as Bool? == false, "restored clicked window")
        controller.sample(outside)
        await pause(150)
        controller.fixtureAllowed = { $0.owner.bundleID == "com.apple.finder" && $0.title == "DockBlink-Test-3" }
        prefs.showSingle = false
        controller.sample(center)
        await pause(540)
        verify(host.frame == nil, "single hidden")
        prefs.showSingle = true
        verify(await wait(2.3, { host.frame != nil && model.rows.count == 1 }), "single allowed")
        controller.fixtureAllowed = { _ in false }
        verify(await wait(2, { host.frame == nil && model.rows.isEmpty }), "empty list dismissed")
        return failed == 0 ? 0 : 1
    }
}
