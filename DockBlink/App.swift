import AppKit
import SwiftUI

@main
struct DockBlink {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        if CommandLine.arguments.contains("--status") {
            print("accessibility=\(AXIsProcessTrusted()) screen=\(CGPreflightScreenCaptureAccess())")
            return
        }
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private let lab = FinderLab()
    private let prefs = Preferences()
    private let access = AccessState()
    private lazy var preview = PreviewController(prefs)
    private var settingsWindow: NSWindow?
    private var accessTimer: Timer?
    private var problem: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--check-chrome") || CommandLine.arguments.contains("--check-ego") {
            let id = CommandLine.arguments.contains("--check-ego") ? "com.citrolabs.ego.lite" : "com.google.Chrome"
            Regression().checkBrowser(prefs, id: id)
            return
        }
        if CommandLine.arguments.contains("--verify-lab") {
            Regression().run()
            return
        }
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.18)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        prefs.onChange = { [weak self] in self?.configure() }
        prefs.onLayoutChange = { [weak self] in self?.preview.updateLayout() }
        access.updated = { [weak self] in self?.configure() }
        preview.changed = { [weak self] in self?.access.check() }
        preview.activation = { [weak self] result in
            self?.problem = result == .focused ? nil : "未能确认焦点，请重新选择窗口"
            self?.statusItem.button?.toolTip = self?.problem ?? "DockBlink"
        }
        configure()
        if CommandLine.arguments.contains("--smoke") {
            lab.present()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [self] in
                print("menu=\(statusItem.button?.image != nil) panel=\(NSApp.windows.contains { $0 is PassivePanel && $0.isVisible && !$0.isKeyWindow }) trusted=\(access.ax)")
                lab.close()
                NSApp.terminate(nil)
            }
        } else if CommandLine.arguments.contains("--settings") || !access.ax ||
                    (!access.screen && prefs.thumbnails && !UserDefaults.standard.bool(forKey: "introduced")) {
            UserDefaults.standard.set(true, forKey: "introduced")
            settings()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        accessTimer?.invalidate()
        preview.stop()
        lab.close()
    }

    private func configure() {
        statusItem.button?.image = prefs.enabled
            ? StatusArtwork.active
            : NSImage(systemSymbolName: "pause.circle", accessibilityDescription: "DockBlink 已暂停")
        statusItem.button?.toolTip = "DockBlink"
        problem = nil
        preview.configure()
        if !access.ax || !prefs.enabled { lab.close() }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        access.check()
        menu.removeAllItems()
        let status = !prefs.enabled ? "已暂停" : !access.ax ? "需要辅助功能权限" :
            access.screen && prefs.thumbnails ? "窗口预览已开启" : "仅显示窗口标题"
        menu.addItem(withTitle: "DockBlink  ·  \(status)", action: nil, keyEquivalent: "")
        if let problem { menu.addItem(withTitle: problem, action: nil, keyEquivalent: "") }
        menu.addItem(.separator())
        let toggle = menu.addItem(withTitle: prefs.enabled ? "暂停预览" : "恢复预览", action: #selector(toggle), keyEquivalent: "")
        toggle.target = self
        let settings = menu.addItem(withTitle: "设置与权限…", action: #selector(self.settings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 DockBlink", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc private func toggle() { prefs.enabled.toggle() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings()
        return true
    }

    @objc private func settings() {
        access.check()
        if settingsWindow == nil {
            let content = NSHostingController(rootView: SettingsView(prefs: prefs, access: access))
            let window = NSWindow(contentViewController: content)
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.title = "DockBlink 设置"
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
        if accessTimer == nil {
            accessTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.access.check() }
            accessTimer?.tolerance = 0.5
        }
    }

    func windowWillClose(_ notification: Notification) {
        accessTimer?.invalidate()
        accessTimer = nil
    }
}
