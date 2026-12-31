import AppKit
import ApplicationServices

/// The context objects have app lifetime. No unretained references to a session
/// are passed through AX notifications.
private let dockChanged = Notification.Name("DockBlink.dockSelectionChanged")
private let windowsChanged = Notification.Name("DockBlink.windowsChanged")
private func changed(_ observer: AXObserver, _ element: AXUIElement,
                     _ name: CFString, _ context: UnsafeMutableRawPointer?) {
    NotificationCenter.default.post(name: context == nil ? dockChanged : windowsChanged, object: nil)
}

final class AXWatch {
    private var observer: AXObserver?
    private var source: CFRunLoopSource?
    private var watched: AXUIElement?
    private let queue = DispatchQueue(label: "DockBlink.observers", qos: .userInitiated)
    private var cancellation: Intent?
    private var token: NSObjectProtocol?
    private let isDock: Bool
    private let handler: () -> Void

    init(dock: Bool, onChange: @escaping () -> Void) {
        self.isDock = dock
        self.handler = onChange
        token = NotificationCenter.default.addObserver(
            forName: dock ? dockChanged : windowsChanged, object: nil, queue: .main
        ) { [weak self] _ in
            if self?.observer != nil { self?.handler() }
        }
    }

    func start(_ pid: pid_t) {
        stop()
        let job = Intent()
        cancellation = job
        queue.async { [weak self] in
            guard let self, job.active else { return }
            let app = AX.app(pid)
            var target = app
            let names: [String]
            if self.isDock {
                guard let list = DockProbe.list(app) else { return }
                target = list
                names = [kAXSelectedChildrenChangedNotification]
            } else {
                names = [kAXWindowCreatedNotification, kAXUIElementDestroyedNotification, kAXTitleChangedNotification,
                         kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification,
                         kAXWindowMovedNotification, kAXWindowResizedNotification,
                         kAXApplicationHiddenNotification, kAXApplicationShownNotification]
            }
            var raw: AXObserver?
            guard AXObserverCreate(pid, changed, &raw) == .success, let watcher = raw else { return }
            for name in names where job.active {
                AXObserverAddNotification(watcher, target, name as CFString,
                                          self.isDock ? nil : UnsafeMutableRawPointer(bitPattern: 1))
            }
            DispatchQueue.main.async {
                guard job.active else { return }
                self.observer = watcher
                self.watched = target
                let source = AXObserverGetRunLoopSource(watcher)
                self.source = source
                CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            }
        }
    }

    func stop() {
        cancellation?.cancel()
        cancellation = nil
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        source = nil; observer = nil; watched = nil
    }

    deinit {
        if let token { NotificationCenter.default.removeObserver(token) }
        stop()
    }
}

final class DockProbe {
    private let queue = DispatchQueue(label: "DockBlink.dock", qos: .userInteractive)
    private let system = AXUIElementCreateSystemWide()

    /// Browser background services can share the same bundle ID and executable
    /// as the browser. A prohibited process cannot own the selectable Dock app.
    static func resolveApplication(bundleID: String, url: URL? = nil) -> NSRunningApplication? {
        let path = url?.resolvingSymlinksInPath().standardizedFileURL.path
        let matches = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).filter {
            guard !$0.isTerminated, $0.processIdentifier != getpid(), $0.activationPolicy != .prohibited else {
                return false
            }
            guard let path else { return true }
            return $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL.path == path
        }
        let regular = matches.filter { $0.activationPolicy == .regular }
        if regular.count == 1 { return regular.first }
        return matches.count == 1 ? matches.first : nil
    }

    static func list(_ app: AXUIElement) -> AXUIElement? {
        let children: [AXUIElement] = AX.read(app, kAXChildrenAttribute) ?? []
        return children.first { AX.read($0, kAXRoleAttribute) as String? == kAXListRole }
    }

    func probe(pid: pid_t, point: CGPoint, primaryTop: CGFloat, screen: CGRect,
               completion: @escaping (Anchor?) -> Void) {
        queue.async {
            let match = self.find(pid, point, primaryTop, screen)
            DispatchQueue.main.async { completion(match) }
        }
    }

    private func find(_ pid: pid_t, _ point: CGPoint, _ top: CGFloat, _ screen: CGRect) -> Anchor? {
        guard AXIsProcessTrusted() else { return nil }
        let root = AX.app(pid)
        var hit: AXUIElement?
        let result = AXUIElementCopyElementAtPosition(system, Float(point.x), Float(top - point.y), &hit)
        if result == .success, let hit, AX.owner(hit) != pid { return nil }
        let list = Self.list(root)
        let dock = list.flatMap { AX.snapshot($0, [kAXPositionAttribute, kAXSizeAttribute]) }.flatMap(AX.frame)
            .map { Geometry.flip($0, primaryTop: top) }
        var items = [AXUIElement]()
        if var current = hit {
            for _ in 0..<3 {
                if AX.read(current, kAXRoleAttribute) as String? == kAXDockItemRole {
                    items.append(current)
                    break
                }
                guard let parent = AX.element(current, kAXParentAttribute) else { break }
                current = parent
            }
        }
        if items.isEmpty, let list {
            items = AX.read(list, kAXSelectedChildrenAttribute) ?? []
        }
        for item in items {
            guard AX.owner(item) == pid,
                  let info = AX.snapshot(item, [kAXSubroleAttribute, kAXURLAttribute, kAXPositionAttribute, kAXSizeAttribute]),
                  info[kAXSubroleAttribute] as? String == kAXApplicationDockItemSubrole,
                  let rect = AX.frame(info) else { continue }
            let icon = Geometry.flip(rect, primaryTop: top)
            guard icon.insetBy(dx: -1, dy: -1).contains(point) else { continue }
            let raw = info[kAXURLAttribute]
            let url = (raw as? URL) ?? (raw as? String).flatMap { URL(string: $0) }
            guard let url, url.isFileURL, let bundle = Bundle(url: url)?.bundleIdentifier else { continue }
            guard let app = Self.resolveApplication(bundleID: bundle, url: url) else { continue }
            return Anchor(process: app.processKey, frame: icon, edge: Geometry.edge(dock: dock, icon: icon, screen: screen))
        }
        return nil
    }
}
