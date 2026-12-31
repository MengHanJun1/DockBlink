import AppKit

// Standalone, opt-in integration test. Only samples the two requested Dock
// icons. It never moves the system cursor, activates a window or saves pixels.
@main
struct BrowserPanel {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        DispatchQueue.main.async {
            Task { @MainActor in
                let result = await check()
                fflush(stdout)
                exit(result)
            }
        }
        app.run()
    }

    @MainActor static func check() async -> Int32 {
        guard AXIsProcessTrusted(), CGPreflightScreenCaptureAccess(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first,
              let list = DockProbe.list(AX.app(dock.processIdentifier)),
              let items: [AXUIElement] = AX.read(list, kAXChildrenAttribute),
              let primary = NSScreen.screens.first else { return 2 }
        let stored = Preferences(db: UserDefaults(suiteName: "local.dockblink.DockBlink")!)
        guard stored.enabled && stored.thumbnails else { return 2 }
        let domain = "local.dockblink.lab." + UUID().uuidString
        let db = UserDefaults(suiteName: domain)!
        defer { db.removePersistentDomain(forName: domain) }
        let prefs = Preferences(db: db)
        prefs.showSingle = true
        prefs.minimized = false
        let controller = PreviewController(prefs)
        defer { controller.stop() }
        var restarts = 0
        prefs.onChange = { restarts += 1; controller.configure() }
        prefs.onLayoutChange = { controller.updateLayout() }
        controller.configure()
        let host = controller.host, model = host.model
        let outside = CGPoint(x: primary.frame.midX, y: primary.frame.maxY - 26)
        func wait(_ test: () -> Bool) async -> Bool {
            for _ in 0..<140 {
                if test() { return true }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            return test()
        }
        for id in ["com.google.Chrome", "com.citrolabs.ego.lite"] {
            guard !stored.excluded.contains(id),
                  let owner = DockProbe.resolveApplication(bundleID: id), !owner.isHidden,
                  let item = items.first(where: { item in
                      (AX.read(item, kAXURLAttribute) as URL?).flatMap { Bundle(url: $0)?.bundleIdentifier } == id
                  }), let attrs = AX.snapshot(item, [kAXPositionAttribute, kAXSizeAttribute]),
                  let rect = AX.frame(attrs) else { print("Not available:",id); return 2 }
            let center = CGPoint(x: rect.midX, y: primary.frame.maxY - rect.midY)
            controller.fixtureAllowed = { $0.owner == owner.processKey }
            prefs.width = 200
            controller.sample(center)
            guard await wait({ host.frame != nil && !model.rows.isEmpty }) else {
                print("No panel:",id); return 1
            }
            let ids = Set(model.rows.map(\.id))
            for (width,radius): (Double, Double) in [(200,14),(160,0),(360,24),(240,10),(200,14)] {
                prefs.width = width
                prefs.cornerRadius = radius
                let ok = await wait {
                    host.frame != nil && model.width == width && model.cornerRadius == radius &&
                    Set(model.images.keys) == ids && Set(model.rows.map(\.id)) == ids &&
                    model.unavailable.isEmpty
                }
                print(id, "width", width, "radius", radius, "frames", model.images.count, "/", ids.count, "pass", ok)
                if !ok { return 1 }
            }
            controller.sample(outside)
            guard await wait({ host.frame == nil && model.images.isEmpty }) else { return 1 }
            controller.sample(center)
            guard await wait({ host.frame != nil && Set(model.images.keys) == ids }) else { return 1 }
            print(id, "reopen at 200 pt OK")
            controller.sample(outside)
            guard await wait({ host.frame == nil && model.images.isEmpty }) else { return 1 }
        }
        let saved = Preferences(db: db)
        print("monitor restarts:", restarts, "saved width:", saved.width, "saved radius:", saved.cornerRadius)
        return restarts == 0 && saved.width == 200 && saved.cornerRadius == 14 ? 0 : 1
    }
}
