import AppKit

// A normal window owned by a separate test process. No interaction with user apps.
@main
struct Reference {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let offset: CGFloat = CommandLine.arguments.last == "2" ? 210 : 0
        let area = NSScreen.screens[0].visibleFrame
        let frame = CGRect(x: area.maxX - 310, y: area.minY + 80 + offset, width: 255, height: 136)
        let win = NSWindow(contentRect: frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        win.title = "DockBlink · R" + (CommandLine.arguments.last ?? "")
        let label = NSTextField(labelWithString: "层级测试参照窗")
        label.frame = CGRect(x: 40, y: 50, width: 180, height: 25)
        win.contentView?.addSubview(label)
        win.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 480) { app.terminate(nil) }
        withExtendedLifetime(win) { app.run() }
    }
}
