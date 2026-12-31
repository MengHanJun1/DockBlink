import AppKit
import ApplicationServices

enum Permissions {
    static func requestAX() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(opts) { settings("Accessibility") }
    }

    static func settings(_ pane: String) {
        let address = "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)"
        if !NSWorkspace.shared.open(URL(string: address)!) {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
        }
    }
}
