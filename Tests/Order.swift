import AppKit
@main
struct Order {
    static func main() {
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first!.processIdentifier
        let refs = CommandLine.arguments.dropFirst().compactMap { Int32($0) }
        let ids = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0) as? [[String:Any]] ?? []
        var order: [String] = []
        for info in ids {
            guard info[kCGWindowLayer as String] as? Int == 0,
                  let owner = info[kCGWindowOwnerPID as String] as? Int32 else { continue }
            if let i = refs.firstIndex(of: owner) { order.append("R\(i+1)") }
            if owner == pid, let number = info[kCGWindowNumber as String] as? UInt32 {
                let title = info[kCGWindowName as String] as? String
                let fixture = title == "lab" || title?.hasPrefix("DockBlink-Test-") == true
                order.append("F\(number)" + (fixture ? "(fixture)" : ""))
            }
        }
        print("Finder front:",NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,order)
    }
}
