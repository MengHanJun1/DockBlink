import AppKit
import ScreenCaptureKit

/// Source is restricted to this test's own temporary solid-colour windows.
/// No permission prompt, captured pixel buffer or title is persisted.
@main
struct OwnWindows {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let fixture = Batch()
        DispatchQueue.main.async { fixture.start() }
        withExtendedLifetime(fixture) { app.run() }
    }
}

final class Batch {
    var windows = [NSWindow]()
    var counts = [1,5,15]
    var failures = 0
    let screen = NSScreen.screens[0]

    func start() {
        guard !counts.isEmpty else { exit(failures > 0 ? 1 : 0) }
        let count = counts.removeFirst()
        for i in 0..<count {
            let area = screen.visibleFrame
            let frame = CGRect(x: area.minX + 60 + CGFloat(10*i), y: area.minY + 40 + CGFloat(10*i), width: 300, height: 200)
            let w = NSWindow(contentRect: frame,styleMask: [.titled,.closable],backing: .buffered,defer: false)
            w.title = "DockBlink Test"
            w.isReleasedWhenClosed = false
            w.backgroundColor = i % 2 == 0 ? .blue : .red
            w.animationBehavior = .none
            w.orderBack(nil)
            w.display()
            windows.append(w)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            Task { @MainActor in
                do { try await self.run() }
                catch {
                    print("SCK failed: \((error as NSError).domain) \((error as NSError).code)")
                    self.failures += 1
                }
                self.windows.forEach { $0.close() }
                self.windows.removeAll()
                self.start()
            }
        }
    }

    @MainActor
    func run() async throws {
        let start = ProcessInfo.processInfo.systemUptime
        let content = try await SCShareableContent.currentProcess
        let ids = Set(windows.map { CGWindowID($0.windowNumber) })
        let own = content.windows.filter { ids.contains($0.windowID) }
        let items = windows.map { win in
            WindowRow(id: UUID(), owner: NSRunningApplication.current.processKey, title: win.title,
                      frame: Geometry.flip(win.frame, primaryTop: screen.frame.maxY), minimized: false, hidden: false)
        }
        let surfaces = own.map { Surface(id: $0.windowID,pid: getpid(),bounds: $0.frame,title: $0.title) }
        let matches = Matcher.pair(items,surfaces)
        var correct = 0
        var first: Int?
        for (i, row) in items.enumerated() {
            guard let id = matches[row.id], id == windows[i].windowNumber,
                  let candidate = own.first(where: { $0.windowID == id }) else { continue }
            let filter = SCContentFilter(desktopIndependentWindow: candidate)
            let config = SCStreamConfiguration()
            config.width = 300; config.height = 222
            config.preservesAspectRatio = true
            config.ignoreShadowsSingleWindow = true
            config.showsCursor = false
            config.capturesAudio = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            if first == nil { first = Int((ProcessInfo.processInfo.systemUptime - start)*1000) }
            let pix = NSBitmapImageRep(cgImage: image)
            if let rgb = pix.colorAt(x: image.width/2, y: image.height/2)?.usingColorSpace(.sRGB),
               (i%2 == 0 ? rgb.blueComponent - rgb.redComponent : rgb.redComponent - rgb.blueComponent) > 0.45 {
                correct += 1
            }
        }
        let total = Int((ProcessInfo.processInfo.systemUptime - start)*1000)
        print("own=\(windows.count) SCK=\(own.count) mapped=\(matches.count) correctPixels=\(correct) first=\(first ?? -1)ms serialTotal=\(total)ms")
        if correct != windows.count { failures += 1 }
    }
}
