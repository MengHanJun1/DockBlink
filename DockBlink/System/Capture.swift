import AppKit
import ScreenCaptureKit

/// All state transitions run on the main queue. Discovery and resizing run off it.
/// Slots represent real outstanding OS calls, including stale calls after dismissal.
final class Capture {
    private struct Memo {
        let image: CGImage
        let row: WindowRow
        let number: CGWindowID
    }
    private struct Job {
        let ticket: CaptureTicket
        let window: SCWindow
        let row: WindowRow
    }
    private let model: CardModel
    private let io = DispatchQueue(label: "DockBlink.capture", qos: .userInitiated, attributes: .concurrent)
    private var cache = CostCache<UUID, Memo>(limit: 24 * 1024 * 1024, maximum: 48)
    private var slots = Slots<CaptureTicket>(2)
    private var pending = [Job]()
    private var surfaces = [UUID: SCWindow]()
    private var visible = Set<UUID>()
    private var session = UUID()
    private var discovery: UUID?
    private var rows = [WindowRow]()
    private var scale: CGFloat = 1
    private var discovered = false
    private var retryIDs = Set<UUID>()
    private var retries = 0
    private var watchdog: DispatchWorkItem?
    private var expiry: DispatchWorkItem?
    private var quietUntil = 0.0
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    var revoked: (() -> Void)?
    var requestRefresh: (() -> Void)?

    init(_ model: CardModel) {
        self.model = model
        model.visible = { [weak self] id, isVisible in
            DispatchQueue.main.async { self?.visibility(id, isVisible) }
        }
    }

    func cancel(clearCache: Bool = false) {
        session = UUID()
        pending.removeAll(); surfaces.removeAll(); rows.removeAll()
        retryIDs.removeAll()
        retries = 0
        discovered = false
        watchdog?.cancel()
        watchdog = nil
        visible.removeAll()
        if clearCache {
            expiry?.cancel()
            cache.purge { _, _ in true }
            model.images.removeAll()
            model.previous.removeAll()
            model.unavailable.removeAll()
        }
    }

    func forget(pid: pid_t) {
        // The cache is small. Evict it all on a process exit rather than let a
        // recycled pid inherit images from a previous lifetime.
        cache.purge { _, _ in true }
    }

    func show(_ current: [WindowRow], scale: CGFloat, initialCount: Int) {
        if current == rows && scale == self.scale {
            // A fresh AX scan can still have the same titles while the capture
            // service has caught up. Don't restart any outstanding jobs.
            guard !retryIDs.isDisjoint(with: visible), discovery == nil, pending.isEmpty,
                  !slots.active.contains(where: { $0.token == session }), now >= quietUntil else { return }
            retries += 1
        } else {
            retries = 0
        }
        retryIDs.removeAll()
        let old = rows
        let lost = Set(old.map(\.id)).subtracting(current.map(\.id))
        let changed = Set(current.filter { !old.contains($0) }.map(\.id)).union(lost)
        lost.forEach { cache.remove($0) }
        visible.subtract(lost)
        model.images = model.images.filter { !changed.contains($0.key) }
        model.previous.subtract(changed)
        model.unavailable.removeAll()
        if old.isEmpty { visible.formUnion(current.prefix(initialCount).map(\.id)) }
        session = UUID()
        rows = current
        self.scale = scale
        pending.removeAll(); surfaces.removeAll(); discovered = false
        for row in current where visible.contains(row.id) { displayCache(row) }
        discoverIfNeeded()
    }

    private func displayCache(_ row: WindowRow) {
        let old = row.minimized || row.hidden
        guard let memo = cache.value(row.id, now: now, ttl: old ? 30 : 2),
              memo.row.owner == row.owner, memo.row.title == row.title,
              old || memo.row.frame == row.frame else { return }
        model.images[row.id] = memo.image
        if old { model.previous.insert(row.id) }
    }

    private func visibility(_ id: UUID, _ shown: Bool) {
        guard let row = rows.first(where: { $0.id == id }) else { return }
        if shown {
            guard visible.insert(id).inserted else { return }
            displayCache(row)
            if discovered { enqueue(row); pump() }
        } else {
            visible.remove(id)
            retryIDs.remove(id)
            pending.removeAll { $0.row.id == id }
            model.images.removeValue(forKey: id)
            model.previous.remove(id)
        }
    }

    private func markMissing() {
        model.unavailable.formUnion(rows.filter { model.images[$0.id] == nil }.map(\.id))
    }

    private func retryOrMarkMissing(_ id: UUID) {
        guard let requestRefresh, retries < 2 else {
            model.unavailable.insert(id)
            return
        }
        // Coalesce failures into one early AX rescan. If still missing, use
        // the panel's next regular scan for a final attempt.
        let first = retryIDs.isEmpty
        retryIDs.insert(id)
        if first && retries == 0 { requestRefresh() }
    }

    private func discoverIfNeeded() {
        guard let owner = rows.first?.owner, discovery == nil, !discovered else { return }
        if now < quietUntil { markMissing(); return }
        if rows.allSatisfy({ $0.minimized || $0.hidden }) {
            discovered = true
            markMissing()
            return
        }
        let token = session
        discovery = token
        let timeout = DispatchWorkItem { [weak self] in
            if self?.session == token { self?.markMissing() }
        }
        watchdog?.cancel()
        watchdog = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: timeout)
        let snapshot = rows
        io.async { [weak self] in
            SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: false) { content, _ in
                let windows = content?.windows.filter {
                    $0.owningApplication?.processID == owner.pid && $0.windowLayer == 0 && $0.windowID != 0
                } ?? []
                let candidates = windows.map {
                    Surface(id: $0.windowID, pid: owner.pid, bounds: $0.frame, title: $0.title,
                            visibility: .init(onScreen: $0.isOnScreen, active: $0.isActive),
                            applicationName: $0.owningApplication?.applicationName)
                }
                let mapping = Matcher.pair(snapshot, candidates)
                let byNumber = Dictionary(windows.map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a })
                let matched = mapping.compactMapValues { byNumber[$0] }
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.discovery = nil
                    guard self.session == token else { self.discoverIfNeeded(); return }
                    guard self.check() else { return }
                    self.discovered = true
                    self.surfaces = matched
                    if content == nil { self.quietUntil = self.now + 2 }
                    for row in self.rows where self.visible.contains(row.id) { self.enqueue(row) }
                    self.pump()
                }
            }
        }
    }

    private func check() -> Bool {
        guard AXIsProcessTrusted(), CGPreflightScreenCaptureAccess() else {
            cancel(clearCache: true)
            revoked?()
            return false
        }
        return true
    }

    private func enqueue(_ row: WindowRow) {
        if row.minimized || row.hidden {
            if model.images[row.id] == nil { model.unavailable.insert(row.id) }
            return
        }
        guard let window = surfaces[row.id] else {
            model.images.removeValue(forKey: row.id)
            retryOrMarkMissing(row.id)
            return
        }
        if model.images[row.id] != nil,
           cache.value(row.id, now: now, ttl: 2)?.number == window.windowID { return }
        model.images.removeValue(forKey: row.id)
        let ticket = CaptureTicket(token: session, row: row.id)
        guard !slots.active.contains(ticket), !pending.contains(where: { $0.ticket == ticket }) else { return }
        pending.append(Job(ticket: ticket, window: window, row: row))
    }

    private func pump() {
        while !pending.isEmpty && slots.active.count < slots.limit {
            let job = pending.removeFirst()
            guard job.ticket.token == session, visible.contains(job.row.id), slots.begin(job.ticket) else { continue }
            let width = model.width * scale, height = (model.height - 40) * scale
            let frame = job.window.frame
            guard frame.width > 0, frame.height > 0, frame.width.isFinite, frame.height.isFinite else {
                slots.finish(job.ticket); model.unavailable.insert(job.row.id); continue
            }
            let factor = min(width / frame.width, height / frame.height)
            io.async { [weak self] in
                let filter = SCContentFilter(desktopIndependentWindow: job.window)
                let config = SCStreamConfiguration()
                config.width = max(2, Int(frame.width * factor))
                config.height = max(2, Int(frame.height * factor))
                config.ignoreShadowsSingleWindow = true
                config.preservesAspectRatio = true
                config.showsCursor = false
                config.capturesAudio = false
                SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) { image, _ in
                    DispatchQueue.main.async { [weak self] in self?.received(image, for: job) }
                }
            }
        }
    }

    private func received(_ image: CGImage?, for job: Job) {
        slots.finish(job.ticket)
        defer { pump() }
        let id = job.row.id
        guard job.ticket.token == session, visible.contains(id), rows.contains(job.row),
              surfaces[id]?.windowID == job.window.windowID, check() else { return }
        guard let image, image.width >= 4, image.height >= 4 else {
            retryOrMarkMissing(id)
            return
        }
        let cost = image.bytesPerRow * image.height
        let memo = Memo(image: image, row: job.row, number: job.window.windowID)
        cache.put(memo, for: id, cost: cost, now: now)
        model.unavailable.remove(id)
        model.previous.remove(id)
        model.images[id] = image
        scheduleExpiry()
    }

    private func scheduleExpiry() {
        guard expiry == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.expiry = nil
            let cutoff = self.now - 30
            self.cache.purge { _, created in created <= cutoff }
            if self.cache.count > 0 { self.scheduleExpiry() }
        }
        expiry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 31, execute: work)
    }
}
