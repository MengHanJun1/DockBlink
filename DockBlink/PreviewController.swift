import AppKit

final class PreviewController {
    private let prefs: Preferences
    let host = PanelHost()
    private lazy var capture = Capture(host.model)
    private let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
    private let windows = WindowService()
    private let probe = DockProbe()
    private lazy var dockWatch = AXWatch(dock: true) { [weak self] in self?.movement() }
    private lazy var appWatch = AXWatch(dock: false) { [weak self] in self?.requestRefresh() }
    private var monitors = [Any]()
    private var observing = [NSObjectProtocol]()
    private var dockPID: pid_t?
    private var hover = Hover()
    private var tick: DispatchWorkItem?
    private var intent = Intent()
    private var selection: Intent?
    private var hitInFlight = false
    private var scanning = false
    private var refreshing: DispatchWorkItem?
    private var edgeUntil = 0.0
    private var lastGood = 0.0
    private var nextScan = 0.0
    private var screenSuspended = false
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var running: Bool { !monitors.isEmpty }
    var changed: (() -> Void)?
    var activation: ((ActivationResult) -> Void)?
    private var pictures: Bool { prefs.thumbnails && CGPreflightScreenCaptureAccess() }
    #if DOCKBLINK_LAB
    // Only the separate integration-test runner supplies pointer samples.
    // It must also explicitly opt windows into its view, before any capture.
    private var pointer = CGPoint(x: -100000, y: -100000)
    var fixtureAllowed: (WindowRow) -> Bool = { _ in false }
    func sample(_ point: CGPoint) {
        pointer = point
        movement()
    }
    #else
    private var pointer: CGPoint { NSEvent.mouseLocation }
    #endif

    init(_ settings: Preferences) {
        prefs = settings
        capture.revoked = { [weak self] in self?.configure(); self?.changed?() }
        capture.requestRefresh = { [weak self] in self?.requestRefresh() }
        pressure.setEventHandler { [weak self] in self?.configure() }
        pressure.resume()
        host.model.choose = { [weak self] row in self?.choose(row) }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidResignActiveNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            observing.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                self?.workspace(note)
            })
        }
        observing.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.configure() })
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            observing.append(DistributedNotificationCenter.default().addObserver(
                forName: .init(name), object: nil, queue: .main
            ) { [weak self] _ in
                self?.screenSuspended = name.hasSuffix("Locked")
                self?.configure()
            })
        }
    }

    private func workspace(_ note: Notification) {
        if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
            if app.bundleIdentifier == "com.apple.dock" { configure(); return }
            if note.name == NSWorkspace.didTerminateApplicationNotification {
                if hover.anchor?.process.pid == app.processIdentifier { reset() }
                windows.forget(app.processIdentifier)
                capture.forget(pid: app.processIdentifier)
            }
            return
        }
        switch note.name {
        case NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification:
            screenSuspended = true
        case NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification:
            screenSuspended = false
        default: reset(); return
        }
        configure()
    }

    func configure() {
        stop()
        guard prefs.enabled, AXIsProcessTrusted(), !screenSuspended else { return }
        dockPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier
        if let dockPID { dockWatch.start(dockPID) }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown,
                                            .leftMouseDragged, .rightMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            if event.type == .mouseMoved { self?.movement() }
            else { self?.cancelClick() }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            if event.type == .mouseMoved { self?.movement() }
            else if !(event.window is PassivePanel) { self?.cancelClick() }
            return event
        }) { monitors.append(local) }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        dockWatch.stop()
        tick?.cancel(); tick = nil
        selection?.cancel(); selection = nil
        reset()
        capture.cancel(clearCache: true)
        windows.clear()
    }

    private func cancelClick() {
        selection?.cancel()
        if hover.anchor != nil { reset(suppress: true) }
    }

    private func movement() {
        if hover.anchor == nil && hover.suppressed == nil {
            let point = pointer
            guard NSScreen.screens.contains(where: { Geometry.nearEdge(point, screen: $0.frame) }) else { return }
        }
        edgeUntil = now + 0.32
        schedule()
    }

    private func schedule(_ delay: TimeInterval = 0.01) {
        guard running, tick == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.tick = nil
            self?.track()
        }
        tick = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func track() {
        guard running else { return }
        let point = pointer
        if let panel = host.frame, panel.contains(point) {
            hover.keep()
            schedule(0.08)
            return
        }
        guard NSEvent.pressedMouseButtons == 0 else { cancelClick(); return }
        if let anchor = hover.anchor, let panel = host.frame,
           Geometry.bridge(point, icon: anchor.frame, edge: anchor.edge, panel: panel) {
            hover.keep()
            schedule(0.035)
            return
        }
        guard let screen = NSScreen.screens.first(where: { Geometry.nearEdge(point, screen: $0.frame) }),
              let top = NSScreen.screens.first?.frame.maxY else { leave(); return }
        guard AXIsProcessTrusted() else { stop(); changed?(); return }
        if dockPID == nil, let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier {
            dockPID = pid; dockWatch.start(pid)
        }
        guard let dockPID, !hitInFlight else { return }
        let gen = hover.generation
        hitInFlight = true
        probe.probe(pid: dockPID, point: point, primaryTop: top, screen: screen.frame) { [weak self] match in
            guard let self else { return }
            self.hitInFlight = false
            guard self.running, self.hover.generation == gen else { self.schedule(); return }
            let current = self.pointer
            guard NSEvent.pressedMouseButtons == 0 else { self.cancelClick(); return }
            guard let match, match.frame.insetBy(dx: -1, dy: -1).contains(current),
                  !self.prefs.excluded.contains(match.process.bundleID) else {
                if hypot(current.x - point.x, current.y - point.y) > 4 {
                    self.schedule()
                } else { self.leave() }
                return
            }
            let previous = self.hover.anchor
            self.hover.enter(match, now: self.now, delay: self.prefs.delay / 1000)
            guard self.hover.anchor != nil else { return }
            if previous?.process != match.process {
                self.dispose()
                self.nextScan = 0
            }
            if self.hover.startIfReady(now: self.now) {
                self.appWatch.start(match.process.pid)
                self.scan()
            } else if self.hover.showAt == nil && match.frame != previous?.frame && self.host.frame != nil {
                self.display(self.host.model.rows)
            }
            if let deadline = self.hover.showAt {
                self.schedule(max(0.01, min(0.04, deadline - self.now)))
            } else if self.now < self.edgeUntil {
                self.schedule(0.04)
            } else {
                // A stationary pointer needs no repeated Dock IPC. AX & movement wake us.
                self.checkStationary()
            }
        }
    }

    private func checkStationary() {
        let p = pointer
        guard let anchor = hover.anchor else { return }
        if !anchor.frame.insetBy(dx: -1, dy: -1).contains(p) { schedule() }
    }

    private func leave() {
        let generation = hover.generation
        hover.exit(now: now, delay: prefs.dismissal / 1000)
        if hover.generation != generation { dispose() }
        if let when = hover.hideAt {
            if now >= when { reset(animate: true) }
            else { schedule(min(0.03, when - now)) }
        } else if now < edgeUntil {
            schedule(0.06)
        }
    }

    private func requestRefresh() {
        guard hover.anchor != nil, hover.showAt == nil, !scanning else { return }
        refresh(after: max(0.06, nextScan - now))
    }

    private func refresh(after seconds: TimeInterval) {
        refreshing?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.scan() }
        refreshing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func scan() {
        guard let match = hover.anchor, hover.showAt == nil, !scanning else { return }
        guard AXIsProcessTrusted() else { stop(); changed?(); return }
        let point = pointer
        if host.frame?.contains(point) != true && !match.frame.contains(point) { schedule() }
        scanning = true
        nextScan = now + 0.15
        windows.windows(of: match.process, intent: intent) { [weak self] rows in
            guard let self else { return }
            self.scanning = false
            if let rows {
                self.lastGood = self.now
                #if DOCKBLINK_LAB
                let eligible = rows.filter(self.fixtureAllowed)
                #else
                let eligible = rows
                #endif
                let filtered = eligible.filter { !($0.minimized && !self.prefs.minimized) }
                let old = self.host.model.rows.map(\.id)
                let stable = filtered.sorted {
                    (old.firstIndex(of: $0.id) ?? Int.max) < (old.firstIndex(of: $1.id) ?? Int.max)
                }
                if stable.isEmpty || (!self.prefs.showSingle && stable.count == 1) {
                    self.capture.cancel(clearCache: true)
                    if self.host.frame != nil { self.host.hide() }
                } else if self.hover.hideAt == nil {
                    self.display(stable)
                }
            } else if self.now - self.lastGood > 1.5 {
                self.capture.cancel(clearCache: true)
                self.host.hide()
            }
            self.refresh(after: self.host.frame == nil ? 1.5 : 0.8)
        }
    }

    // A layout slider must not tear down event monitors or the Dock observer.
    func updateLayout() {
        guard host.frame != nil, hover.anchor != nil else { return }
        if host.model.width != prefs.width { capture.cancel(clearCache: true) }
        display(host.model.rows)
    }

    private func display(_ rows: [WindowRow]) {
        guard let anchor = hover.anchor, !rows.isEmpty,
              let app = NSRunningApplication(processIdentifier: anchor.process.pid), app.processKey == anchor.process,
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(anchor.frame) }) else { return }
        let useImages = pictures
        if !useImages && host.model.pictures {
            capture.cancel(clearCache: true)
            changed?()
        }
        host.present(anchor, app: app, screen: screen, rows: rows, width: prefs.width,
                     pictures: useImages, radius: prefs.cornerRadius)
        if useImages, host.frame != nil {
            capture.show(rows, scale: screen.backingScaleFactor, initialCount: host.visibleCardCount)
        }
    }

    private func choose(_ row: WindowRow) {
        guard host.model.rows.contains(row), hover.anchor?.process == row.owner else { return }
        selection?.cancel()
        let choice = Intent()
        selection = choice
        reset(suppress: true)
        windows.select(row, intent: choice) { [weak self] result in
            self?.activation?(result)
        }
    }

    private func reset(suppress: Bool = false, animate: Bool = false) {
        hover.reset(suppress: suppress)
        dispose(animate: animate)
    }

    private func dispose(animate: Bool = false) {
        intent.cancel()
        intent = Intent()
        appWatch.stop()
        refreshing?.cancel(); refreshing = nil
        scanning = false
        capture.cancel()
        host.hide(animate: animate)
    }
}
