import AppKit
import SwiftUI

// Test the actual native host with synthetic data, without access to other windows.
@main
struct UIHarness {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        precondition(StatusArtwork.active.isTemplate && StatusArtwork.active.size == NSSize(width: 20, height: 18))
        let host = PanelHost()
        let screen = NSScreen.screens[0]
        let frame = CGRect(x: screen.frame.midX, y: screen.frame.minY + 5, width: 48, height: 48)
        let target = Anchor(process: NSRunningApplication.current.processKey, frame: frame, edge: .bottom)
        let rows = (0..<5).map { i in WindowRow(id: UUID(), owner: target.process, title: "DockBlink-Test-\(i+1)",
                            frame: CGRect(x: i*50, y: 50, width: 800, height: 600),
                            minimized: i == 2, hidden: false) }
        func show(_ count: Int, _ pictures: Bool) {
            host.present(target, app: .current, screen: screen, rows: Array(rows.prefix(count)), width: 220, pictures: pictures)
        }
        if CommandLine.arguments.contains("--stress") {
            for i in 1...1000 {
                autoreleasepool {
                    show(i % 5 + 1, i % 2 == 0)
                    precondition(host.frame != nil && host.model.rows.count == i % 5 + 1)
                    host.hide()
                    precondition(host.frame == nil && host.model.rows.isEmpty && host.model.images.isEmpty)
                }
                if i % 10 == 0 { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            }
            print("1000 synthetic panel cycles OK")
            return
        }
        func snapshot(_ view: NSView, _ name: String) {
            view.layoutSubtreeIfNeeded()
            let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: rep)
            try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/\(name).png"))
        }
        show(3, true)
        // Solid synthetic fixtures reveal whether each fitted image is clipped
        // individually, including the portrait and letterboxed cases.
        for (i,size) in [CGSize(width:420,height:240),CGSize(width:320,height:320),CGSize(width:320,height:400)].enumerated() {
            let context = CGContext(data:nil, width:Int(size.width), height:Int(size.height),
                                    bitsPerComponent:8, bytesPerRow:0, space:CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor([NSColor.systemBlue, .systemOrange, .systemGreen][i].cgColor)
            context.fill(CGRect(origin:.zero,size:size))
            host.model.images[rows[i].id] = context.makeImage()
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        let panel = app.windows.first { $0 is PassivePanel && $0.isVisible }!
        precondition(!panel.isKeyWindow && !panel.canBecomeKey)
        precondition((panel.contentView as? NSVisualEffectView)?.maskImage?.size == panel.frame.size)
        precondition(host.visibleCardCount == 3)
        snapshot(panel.contentView!, "demo")
        for r: CGFloat in [0, 8, 24, 14] {
            host.present(target, app: .current, screen: screen, rows: Array(rows.prefix(3)),
                         width: 220, pictures: true, radius: r)
            panel.contentView?.layoutSubtreeIfNeeded()
            let backdrop = panel.contentView as! NSVisualEffectView
            precondition(backdrop.layer?.cornerRadius == r && host.model.cornerRadius == r)
            precondition(r == 0 ? backdrop.maskImage == nil : backdrop.maskImage?.size == panel.frame.size)
            if r == 0 || r == 24 {
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                snapshot(backdrop, "radius-\(Int(r))")
            }
        }
        print("Radius and material-mask changes OK")
        show(5, false)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        precondition((panel.contentView as? NSVisualEffectView)?.maskImage?.size == panel.frame.size)
        precondition(host.visibleCardCount == 5)
        snapshot(panel.contentView!, "titles")
        host.hide()
        let settings = NSHostingView(rootView: SettingsView(prefs: Preferences(), access: AccessState()))
        let win = NSWindow(contentRect: CGRect(x: 30, y: 130, width: 500, height: 558), styleMask: [.titled], backing: .buffered, defer: false)
        win.contentView = settings
        win.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        snapshot(settings, "settings")
        print("Host verification OK")
    }
}
