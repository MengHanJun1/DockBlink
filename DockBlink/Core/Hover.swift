import Foundation
import CoreGraphics

enum Edge { case left, right, bottom }

struct Anchor: Equatable {
    let process: ProcessKey
    let frame: CGRect
    let edge: Edge
}

enum Geometry {
    static func flip(_ rect: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
    }

    static func edge(dock: CGRect?, icon: CGRect, screen: CGRect) -> Edge {
        if let dock, dock.width > dock.height { return .bottom }
        if dock == nil && icon.midY - screen.minY <= min(icon.midX - screen.minX, screen.maxX - icon.midX) {
            return .bottom
        }
        return icon.midX < screen.midX ? .left : .right
    }

    static func nearEdge(_ p: CGPoint, screen: CGRect) -> Bool {
        screen.contains(p) && min(p.y - screen.minY, p.x - screen.minX, screen.maxX - p.x) <= 220
    }

    static func popup(icon: CGRect, edge: Edge, area: CGRect, desired: CGSize) -> CGRect {
        let width = min(area.width, desired.width), height = min(area.height, desired.height)
        var x = icon.midX - width / 2
        var y = icon.midY - height / 2
        switch edge {
        case .bottom: y = icon.maxY + 12
        case .left: x = icon.maxX + 12
        case .right: x = icon.minX - width - 12
        }
        return CGRect(x: min(max(x, area.minX), area.maxX - width),
                      y: min(max(y, area.minY), area.maxY - height),
                      width: width, height: height)
    }

    static func bridge(_ p: CGPoint, icon: CGRect, edge: Edge, panel: CGRect) -> Bool {
        // Narrow around the icon, widening toward the near edge of the panel.
        let from: CGFloat, to: CGFloat, position: CGFloat, center: CGFloat
        let low: CGFloat, high: CGFloat, other: CGFloat
        if edge == .bottom {
            from = icon.maxY; to = panel.minY; position = p.y; center = icon.midX
            low = panel.minX; high = panel.maxX; other = p.x
        } else {
            from = edge == .left ? icon.maxX : icon.minX
            to = edge == .left ? panel.minX : panel.maxX
            position = p.x; center = icon.midY
            low = panel.minY; high = panel.maxY; other = p.y
        }
        guard to != from else { return false }
        let ratio = (position - from) / (to - from)
        let pad = max(icon.width, icon.height) / 2 + 4
        return (0...1).contains(ratio) &&
            (center - pad) * (1 - ratio) + low * ratio <= other &&
            other <= (center + pad) * (1 - ratio) + high * ratio
    }
}

/// Pure monotonic-time transitions. Generation changes even on A → B → A.
struct Hover {
    private(set) var generation = 0
    private(set) var anchor: Anchor?
    private(set) var showAt: TimeInterval?
    private(set) var hideAt: TimeInterval?
    private(set) var suppressed: ProcessKey?

    mutating func enter(_ match: Anchor, now: TimeInterval, delay: TimeInterval) {
        if match.process == suppressed { return }
        suppressed = nil
        if anchor?.process != match.process {
            generation &+= 1
            showAt = now + delay
        }
        anchor = match
        hideAt = nil
    }

    mutating func startIfReady(now: TimeInterval) -> Bool {
        guard let deadline = showAt, now >= deadline, hideAt == nil else { return false }
        showAt = nil
        return true
    }

    mutating func keep() { hideAt = nil }

    mutating func exit(now: TimeInterval, delay: TimeInterval) {
        suppressed = nil
        if showAt != nil { reset(); return }
        if anchor != nil && hideAt == nil { hideAt = now + delay }
    }

    mutating func reset(suppress: Bool = false) {
        suppressed = suppress ? anchor?.process : nil
        showAt = nil; hideAt = nil; anchor = nil
        generation &+= 1
    }
}
