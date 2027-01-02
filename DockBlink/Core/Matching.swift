import Foundation
import CoreGraphics

struct Surface: Equatable {
    enum Visibility {
        case onScreen, inactive, uncertain

        init(onScreen: Bool, active: Bool) {
            switch (onScreen, active) {
            case (true, true): self = .onScreen
            case (false, false): self = .inactive
            default: self = .uncertain
            }
        }
    }

    let id: UInt32
    let pid: pid_t
    let bounds: CGRect
    let title: String?
    var visibility: Visibility = .uncertain
    var applicationName: String?
}

enum Matcher {
    /// Chrome decorates AX titles with an app name and possibly an incognito
    /// or profile label. Keep the label for display, never as a partial key.
    static func chromeTitle(_ title: String) -> (page: String, label: String)? {
        decoratedTitle(title, marker: " - Google Chrome")
    }

    private static func decoratedTitle(_ title: String, marker: String) -> (page: String, label: String)? {
        guard let range = title.range(of: marker, options: .backwards), range.lowerBound != title.startIndex else {
            return nil
        }
        let tail = title[range.upperBound...]
        let label = tail.trimmingCharacters(in: .whitespaces)
        let isMode = (label.first == "（" && label.last == "）") ||
                     (label.first == "(" && label.last == ")")
        let isProfile = tail.hasPrefix(" - ") && !tail.dropFirst(3).isEmpty
        guard tail.isEmpty || isMode || isProfile else { return nil }
        return (String(title[..<range.lowerBound]), isProfile ? String(tail.dropFirst(3)) : label)
    }

    static func displayTitle(_ row: WindowRow) -> String {
        guard row.owner.bundleID == "com.google.Chrome", let parsed = chromeTitle(row.title) else {
            return row.title
        }
        guard !parsed.label.isEmpty else { return parsed.page }
        if parsed.label.first == "（" { return parsed.page + parsed.label }
        return parsed.page + " · " + parsed.label
    }

    private static func chromePages(for row: WindowRow) -> [String] {
        guard row.owner.bundleID == "com.google.Chrome", let page = chromeTitle(row.title)?.page else {
            return []
        }
        // Chrome may append memory usage only to the AX title, before the app
        // and profile. Keep the literal page too in case the text is its title.
        var pages = [page]
        let memory = #" - (?:内存用量高?|高?記憶體用量|Memory usage|High memory usage) - "#
        let size = #"[0-9]+(?:,[0-9]{3})*(?:\.[0-9]+)?\h[KMGT]B\z"#
        if page.hasSuffix("B"), let suffix = page.range(of: memory + size, options: .regularExpression),
           suffix.lowerBound != page.startIndex {
            pages.append(String(page[..<suffix.lowerBound]))
        }
        return pages
    }

    private static func matchesChromePage(_ name: String, pages: [String]) -> Bool {
        if pages.contains(name) { return true }
        // The retained length varies. Match both sides of a middle ellipsis
        // exactly and let pair reject candidates with conflicting matches.
        guard !pages.isEmpty, name.contains("…") else { return false }
        let minimumEdge = 12
        let count = name.count
        guard count >= 2 * minimumEdge + 1 else { return false }
        for (offset, index) in name.indices.enumerated()
            where offset >= minimumEdge && count - 1 - offset >= minimumEdge && name[index] == "…" {
            let left = name[..<index], right = name[name.index(after: index)...]
            if pages.contains(where: { $0.count > count && $0.hasPrefix(left) && $0.hasSuffix(right) }) {
                return true
            }
        }
        return false
    }

    private static func compatibleTitles(_ row: WindowRow, _ candidate: Surface, pages: [String]) -> Bool {
        guard let name = candidate.title, !name.isEmpty, !row.title.isEmpty, name != row.title else {
            return true
        }
        if matchesChromePage(name, pages: pages) { return true }
        // Use the OS-reported owner, never guess the brand from page text.
        guard let owner = candidate.applicationName, !owner.isEmpty else { return false }
        return [" - ", " — ", " – "].contains { delimiter in
            decoratedTitle(row.title, marker: delimiter + owner)?.page == name
        }
    }

    static func aligned(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 2 && abs(a.minY - b.minY) <= 2 &&
        abs(a.width - b.width) <= 2 && abs(a.height - b.height) <= 2
    }

    /// Keep the original degree on the surface side, so multiple real AX
    /// windows cannot collapse into the same visible screenshot.
    static func pair(_ windows: [WindowRow], _ surfaces: [Surface]) -> [UUID: UInt32] {
        var choices = [UUID: UInt32]()
        var degree = [UInt32: Int]()
        for row in windows {
            guard let frame = row.frame else { continue }
            let pages = chromePages(for: row)
            let candidates = surfaces.filter {
                $0.pid == row.owner.pid && aligned($0.bounds, frame) &&
                    compatibleTitles(row, $0, pages: pages)
            }
            for item in candidates { degree[item.id, default: 0] += 1 }
            if candidates.count == 1 {
                choices[row.id] = candidates[0].id
                continue
            }
            // ego lite and other apps may leave a second, inactive backing
            // surface at the same rect. Do not break ties across Spaces when
            // candidates are active, have unknown state or lack title evidence.
            guard candidates.count > 1, !row.minimized, !row.hidden, !row.title.isEmpty,
                  let live = candidates.first(where: { $0.visibility == .onScreen }),
                  let name = live.title, !name.isEmpty,
                  candidates.allSatisfy({ $0.title == name && ($0.id == live.id || $0.visibility == .inactive) })
            else { continue }
            choices[row.id] = live.id
        }
        return choices.filter { degree[$0.value] == 1 }
    }
}

struct CostCache<Key: Hashable, Value> {
    private struct Entry {
        let value: Value
        let cost: Int
        let created: TimeInterval
        var used: TimeInterval
    }
    private var entries = [Key: Entry]()
    private(set) var cost = 0
    var count: Int { entries.count }
    let limit: Int
    let maximum: Int

    init(limit: Int, maximum: Int) {
        self.limit = limit
        self.maximum = maximum
    }

    mutating func purge(where expired: (Key, TimeInterval) -> Bool) {
        for (key, entry) in entries where expired(key, entry.created) { remove(key) }
    }

    mutating func remove(_ key: Key) {
        cost -= entries.removeValue(forKey: key)?.cost ?? 0
    }

    mutating func put(_ value: Value, for key: Key, cost size: Int, now: TimeInterval) {
        remove(key)
        guard size > 0, size <= limit, maximum > 0 else { return }
        while cost + size > limit || count >= maximum {
            guard let oldest = entries.min(by: { $0.value.used < $1.value.used })?.key else { break }
            remove(oldest)
        }
        entries[key] = Entry(value: value, cost: size, created: now, used: now)
        cost += size
    }

    mutating func value(_ key: Key, now: TimeInterval, ttl: TimeInterval) -> Value? {
        guard let entry = entries[key] else { return nil }
        guard now - entry.created <= ttl else { remove(key); return nil }
        entries[key]?.used = now
        return entry.value
    }
}

/// One ticket per view revision. A matching window UUID alone doesn't protect
/// against a late callback after the window moves, changes title or reopens.
struct CaptureTicket: Hashable {
    let token: UUID
    let row: UUID
}

struct Slots<T: Hashable> {
    private(set) var active: Set<T> = []
    let limit: Int
    init(_ limit: Int) { self.limit = limit }
    mutating func begin(_ id: T) -> Bool {
        guard active.count < limit else { return false }
        return active.insert(id).inserted
    }
    mutating func finish(_ id: T) { active.remove(id) }
}
