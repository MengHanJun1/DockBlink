import AppKit
import ScreenCaptureKit

/// Opt-in integration check. No global input events, no window titles or images in output.
/// The Finder test uses five named fixtures. The read-only browser check returns
/// counts and timing only. Both are explicit diagnostics, never run at startup.
final class Regression {
    private let service = WindowService()
    private let job = Intent()
    private var targets = [WindowRow]()
    private var duration = [Int]()
    private var focused = 0
    private var stable = 0
    private var geometry = 0
    private var selected = 0
    private var numberByID = [UUID: UInt32]()
    private var probe = DockProbe()
    private var model = CardModel()
    private lazy var pictures = Capture(model)
    private var time: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var finder: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
    }

    func checkBrowser(_ prefs: Preferences, id: String) {
        guard prefs.enabled, prefs.thumbnails, !prefs.excluded.contains(id),
              AXIsProcessTrusted(), CGPreflightScreenCaptureAccess() else {
            end("Browser check unavailable")
            return
        }
        guard let owner = DockProbe.resolveApplication(bundleID: id), !owner.isHidden else {
            end("Browser process missing, hidden or ambiguous")
            return
        }
        model.width = prefs.width
        service.windows(of: owner.processKey, intent: job) { rows in
            self.targets = (rows ?? []).filter { !$0.minimized }
            guard !self.targets.isEmpty else { self.end("No eligible windows"); return }
            self.testPictures()
        }
    }

    func run() {
        guard AXIsProcessTrusted(), let finder else { end("AX unavailable"); return }
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first,
              let list = DockProbe.list(AX.app(dock.processIdentifier)),
              let items: [AXUIElement] = AX.read(list, kAXChildrenAttribute),
              let item = items.first(where: { (AX.read($0, kAXURLAttribute) as URL?)?.lastPathComponent == "Finder.app" }),
              let attributes = AX.snapshot(item, [kAXPositionAttribute, kAXSizeAttribute]),
              let rect = AX.frame(attributes), let top = NSScreen.screens.first?.frame.maxY else {
            print("dock: Finder item unavailable")
            prepare(finder)
            return
        }
        let p = CGPoint(x: rect.midX, y: top - rect.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(p) } ?? NSScreen.screens[0]
        probe.probe(pid: dock.processIdentifier, point: p, primaryTop: top, screen: screen.frame) { match in
            print("dock: Finder center resolved=\(match?.process == finder.processKey)")
            self.prepare(finder)
        }
    }

    private func prepare(_ finder: NSRunningApplication) {
        service.windows(of: finder.processKey, intent: job) { rows in
            self.targets = (rows ?? []).filter { row in (1...5).contains { row.title == "DockBlink-Test-\($0)" } }
                .sorted { $0.title < $1.title }
            guard self.targets.count == 5, Set(self.targets.map(\.title)).count == 5,
                  self.targets.allSatisfy({ !$0.hidden && !$0.minimized }) else {
                self.end("fixtures=\(self.targets.count) expected=5")
                return
            }
            let snapshot = self.order()
            self.numberByID = Matcher.pair(self.targets, snapshot)
            print("fixtures=5 distinguishable-by-frame=\(self.numberByID.count) screen=\(CGPreflightScreenCaptureAccess())")
            if CommandLine.arguments.contains("--clean-fixtures") { self.cleanup(); return }
            if CommandLine.arguments.contains("--focus") { self.step() }
            else { self.testPictures() }
        }
    }

    private func order() -> [Surface] {
        let entries = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0) as? [[String: Any]] ?? []
        return entries.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? Int32, pid != getpid(),
                  let n = info[kCGWindowNumber as String] as? UInt32,
                  let raw = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: raw),
                  bounds.width > 50, bounds.height > 50 else { return nil }
            return Surface(id: n, pid: pid, bounds: bounds, title: nil)
        }
    }

    private func step() {
        let index = duration.count
        if index == 100 {
            let sorted = duration.sorted()
            print("adaptive attempts=100 focus=\(focused) z-verified=\(selected) siblings-stable=\(stable) frames-stable=\(geometry) p50=\(sorted[49])ms p95=\(sorted[94])ms")
            testPictures()
            return
        }
        let row = targets[[1,4,2,0,3][index % 5]]
        let before = order(), start = time
        service.select(row, intent: job) { result in
            self.duration.append(Int((self.time - start) * 1000))
            guard result == .focused else { self.end("stopped at \(index+1): \(result.rawValue)"); return }
            self.focused += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                let after = self.order()
                if let n = self.numberByID[row.id], let firstFinder = after.first(where: { $0.pid == row.owner.pid }) {
                    guard firstFinder.id == n else { self.end("inconsistent selection at \(index+1)"); return }
                    self.selected += 1
                    let ids = Set(before.map(\.id)).intersection(after.map(\.id)).subtracting([n])
                    let a = before.filter { ids.contains($0.id) }
                    let b = after.filter { ids.contains($0.id) }
                    if a.map(\.id) == b.map(\.id) { self.stable += 1 }
                    if before.filter({ $0.pid == row.owner.pid }).allSatisfy({ after.contains($0) }) { self.geometry += 1 }
                }
                self.step()
            }
        }
    }

    private func testPictures() {
        guard CGPreflightScreenCaptureAccess() else { end("screen unavailable"); return }
        // This headless test skips PanelHost.present. Match the real panel's
        // thumbnail layout before Capture calculates the requested pixel size.
        model.pictures = true
        model.rows = targets
        let start = time
        var first: Int?
        pictures.show(targets, scale: 2, initialCount: targets.count)
        func check() {
            let valid = targets.filter {
                guard let image = model.images[$0.id] else { return false }
                return image.width >= 4 && image.height >= 4
            }.count
            let elapsed = Int((time - start) * 1000)
            if first == nil && valid > 0 { first = elapsed }
            if valid == targets.count || elapsed >= 3000 {
                self.end("single-frame received=\(valid)/\(targets.count) elapsed=\(elapsed)ms first-observed=\(first ?? -1)ms")
            } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: check) }
        }
        check()
    }

    // Some Finder windows advertise AXDocument but return no value. Accept
    // only an exact URL from the window itself or its path bar's last item.
    static func verifiedFixture(_ win: AXUIElement, root: String) -> Bool {
        guard let name: String = AX.read(win, kAXTitleAttribute),
              (1...5).contains(where: { name == "DockBlink-Test-\($0)" }),
              let parts: [AXUIElement] = AX.read(win, kAXChildrenAttribute) else { return false }
        let expected = root + "/" + name
        let tabs = parts.filter { AX.read($0, kAXRoleAttribute) as String? == kAXTabGroupRole }
        guard tabs.allSatisfy({ group in
            guard let children: [AXUIElement] = AX.read(group, kAXChildrenAttribute) else { return false }
            return children.filter { AX.read($0, kAXRoleAttribute) as String? == kAXRadioButtonRole }.count == 1
        }) else { return false }
        if let doc: String = AX.read(win, kAXDocumentAttribute), let url = URL(string: doc), url.isFileURL {
            return url.standardizedFileURL.path == expected
        }
        for group in parts where AX.read(group, kAXRoleAttribute) as String? == "AXSplitGroup" {
            let children: [AXUIElement] = AX.read(group, kAXChildrenAttribute) ?? []
            for bar in children where AX.read(bar, kAXRoleAttribute) as String? == kAXListRole {
                guard let path: [AXUIElement] = AX.read(bar, kAXChildrenAttribute),
                      let last = path.last, let url: URL = AX.read(last, kAXURLAttribute) else { continue }
                if url.isFileURL && url.standardizedFileURL.path == expected { return true }
            }
        }
        return false
    }

    private func cleanup() {
        // A checkout can have any directory name, including DockBlink-main.
        guard let finder, let path = ProcessInfo.processInfo.environment["DOCKBLINK_FIXTURE_ROOT"],
              path.hasPrefix("/"), path.hasSuffix("/build/lab"),
              URL(fileURLWithPath: path).standardizedFileURL.path == path,
              let windows: [AXUIElement] = AX.read(AX.app(finder.processIdentifier), kAXWindowsAttribute) else {
            end("cleanup skipped"); return
        }
        var count = 0
        for win in windows {
            guard let name: String = AX.read(win, kAXTitleAttribute), targets.contains(where: { $0.title == name }),
                  Self.verifiedFixture(win, root: path),
                  let button = AX.element(win, kAXCloseButtonAttribute) else { continue }
            if AXUIElementPerformAction(button, kAXPressAction as CFString) == .success { count += 1 }
        }
        end("closed test folders=\(count)")
    }

    private func end(_ message: String) {
        print(message)
        fflush(stdout)
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }
}
