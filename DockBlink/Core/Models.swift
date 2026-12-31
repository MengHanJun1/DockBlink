import Foundation
import CoreGraphics

struct ProcessKey: Hashable {
    let pid: pid_t
    let launched: Date?
    let bundleID: String
}

struct WindowRow: Identifiable, Equatable {
    let id: UUID
    let owner: ProcessKey
    let title: String
    let frame: CGRect?
    let minimized: Bool
    let hidden: Bool
}

enum ActivationMode: String, CaseIterable {
    case raise = "仅提升窗口"
    case mainRaise = "设主窗口后提升"
    case adaptive = "按需激活应用"
}

enum ActivationResult: String {
    case focused, stale, unresponsive, blocked, interrupted, unverified
}

/// Invalidate any in-flight work when the user changes their mind.
final class Intent {
    private let lock = NSLock()
    private var valid = true
    var active: Bool { lock.withLock { valid } }
    func cancel() { lock.withLock { valid = false } }
}
