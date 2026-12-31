import AppKit
import ApplicationServices

/// Serial ownership of AX handles. Never look a window up by title on click.
final class WindowService {
    private struct Handle {
        let row: WindowRow
        let element: AXUIElement
    }
    private let queue = DispatchQueue(label: "DockBlink.windows", qos: .userInitiated)
    private var handles = [Handle]()

    func clear() {
        queue.async { self.handles.removeAll() }
    }

    func forget(_ pid: pid_t) {
        queue.async { self.handles.removeAll { $0.row.owner.pid == pid } }
    }

    func windows(of process: ProcessKey, intent: Intent, completion: @escaping ([WindowRow]?) -> Void) {
        queue.async {
            guard intent.active else { return }
            let rows = self.scan(process, intent)
            DispatchQueue.main.async { if intent.active { completion(rows) } }
        }
    }

    private func scan(_ process: ProcessKey, _ intent: Intent) -> [WindowRow]? {
        guard let app = NSRunningApplication(processIdentifier: process.pid),
              app.processKey == process, !app.isTerminated, process.pid != getpid() else { return [] }
        let root = AX.app(process.pid)
        guard var list: [AXUIElement] = AX.read(root, kAXWindowsAttribute) else { return nil }
        for key in [kAXMainWindowAttribute, kAXFocusedWindowAttribute] {
            if let window = AX.element(root, key), !list.contains(where: { CFEqual($0, window) }) {
                list.append(window)
            }
        }
        let keys = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXPositionAttribute,
                    kAXSizeAttribute, kAXMinimizedAttribute]
        var next = [Handle]()
        for window in list {
            guard intent.active else { return nil }
            guard AX.owner(window) == process.pid, !next.contains(where: { CFEqual($0.element, window) }) else { continue }
            AXUIElementSetMessagingTimeout(window, 0.14)
            guard let data = AX.snapshot(window, keys) else { return nil }
            let role = data[kAXSubroleAttribute] as? String
            let rect = AX.frame(data)
            let minimized = data[kAXMinimizedAttribute] as? Bool ?? false
            guard data[kAXRoleAttribute] as? String == kAXWindowRole,
                  role == kAXStandardWindowSubrole || role == kAXDialogSubrole ||
                    ((role == nil || role == kAXUnknownSubrole) && data[kAXMinimizedAttribute] is Bool),
                  minimized || (rect.map { $0.width >= 48 && $0.height >= 32 } ?? true) else { continue }
            let previous = handles.first { $0.row.owner == process && CFEqual($0.element, window) }
            let row = WindowRow(id: previous?.row.id ?? UUID(), owner: process,
                                title: data[kAXTitleAttribute] as? String ?? "", frame: rect,
                                minimized: minimized, hidden: app.isHidden)
            next.append(Handle(row: row, element: window))
        }
        guard intent.active else { return nil }
        handles.removeAll { $0.row.owner.pid == process.pid }
        handles = next + handles.prefix(max(0, 96 - next.count))
        return next.map(\.row)
    }

    func select(_ row: WindowRow, mode: ActivationMode = .adaptive, intent: Intent,
                completion: @escaping (ActivationResult) -> Void) {
        queue.async {
            guard intent.active else { return }
            let result = self.activate(row, mode: mode, intent: intent)
            DispatchQueue.main.async { if intent.active { completion(result) } }
        }
    }

    private func activate(_ row: WindowRow, mode: ActivationMode, intent: Intent) -> ActivationResult {
        guard AXIsProcessTrusted(), let handle = handles.first(where: { $0.row == row }),
              let app = NSRunningApplication(processIdentifier: row.owner.pid),
              app.processKey == row.owner, !app.isTerminated else { return .stale }
        let root = AX.app(row.owner.pid), target = handle.element
        let initialFront = NSWorkspace.shared.frontmostApplication?.processIdentifier
        func shouldContinue() -> Bool {
            let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
            return intent.active && !app.isTerminated && (front == initialFront || front == row.owner.pid)
        }
        func valid() -> Bool {
            guard let all: [AXUIElement] = AX.read(root, kAXWindowsAttribute),
                  AX.owner(target) == row.owner.pid,
                  let role: String = AX.read(target, kAXRoleAttribute), role == kAXWindowRole else { return false }
            return all.contains { CFEqual($0, target) } ||
                [kAXMainWindowAttribute, kAXFocusedWindowAttribute].contains { key in
                    AX.element(root, key).map { CFEqual($0, target) } == true
                }
        }
        func focused() -> Bool {
            NSWorkspace.shared.frontmostApplication?.processIdentifier == row.owner.pid &&
                AX.element(root, kAXFocusedWindowAttribute).map { CFEqual($0, target) } == true
        }
        guard valid(), shouldContinue() else { return .stale }
        if app.isHidden {
            guard app.unhide() else { return .blocked }
            for _ in 0..<16 where app.isHidden && intent.active { Thread.sleep(forTimeInterval: 0.025) }
            guard !app.isHidden, shouldContinue(), valid() else { return .unresponsive }
        }
        if AX.read(target, kAXMinimizedAttribute) as Bool? == true {
            guard shouldContinue(), AX.writeBool(target, kAXMinimizedAttribute, false) else { return .blocked }
            for _ in 0..<20 {
                guard shouldContinue() else { return .interrupted }
                if AX.read(target, kAXMinimizedAttribute) as Bool? == false { break }
                Thread.sleep(forTimeInterval: 0.025)
            }
            guard valid(), AX.read(target, kAXMinimizedAttribute) as Bool? == false else { return .unresponsive }
        }
        guard shouldContinue() else { return .interrupted }
        if mode != .raise { AX.writeBool(target, kAXMainAttribute, true) }
        guard shouldContinue() else { return .interrupted }
        let raised = AXUIElementPerformAction(target, kAXRaiseAction as CFString)
        if raised == .invalidUIElement { return .stale }
        if focused() { return .focused }
        if mode == .adaptive && !app.isActive {
            // An application activation can raise a sibling. Only request it after the
            // selected object has become the app's main window.
            guard let main = AX.element(root, kAXMainWindowAttribute), CFEqual(main, target),
                  shouldContinue(), valid() else { return .unverified }
            guard app.activate(options: []) else { return .blocked }
        }
        for _ in 0..<8 {
            guard shouldContinue() else { return .interrupted }
            Thread.sleep(forTimeInterval: 0.02)
            if focused() { return .focused }
        }
        return .unverified
    }
}
