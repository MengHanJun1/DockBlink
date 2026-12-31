import SwiftUI

final class Preferences: ObservableObject {
    @Published var enabled: Bool { didSet { save(enabled, "enabled") } }
    @Published var showSingle: Bool { didSet { save(showSingle, "showSingle") } }
    @Published var minimized: Bool { didSet { save(minimized, "minimized") } }
    @Published var delay: Double { didSet { save(delay, "delay") } }
    @Published var dismissal: Double { didSet { save(dismissal, "dismissal") } }
    @Published var width: Double { didSet { saveLayout(width, "width") } }
    @Published var cornerRadius: Double { didSet { saveLayout(cornerRadius, "cornerRadius") } }
    @Published var excluded: [String] { didSet { save(excluded, "excluded") } }
    @Published var thumbnails: Bool { didSet { save(thumbnails, "thumbnails") } }
    var onChange: (() -> Void)?
    var onLayoutChange: (() -> Void)?
    private let db: UserDefaults

    init(db: UserDefaults = .standard) {
        self.db = db
        db.register(defaults: ["enabled": true, "showSingle": true, "minimized": true,
                               "delay": 200.0, "dismissal": 180.0, "width": 240.0, "thumbnails": true,
                               "cornerRadius": 14.0])
        enabled = db.bool(forKey: "enabled")
        showSingle = db.bool(forKey: "showSingle")
        minimized = db.bool(forKey: "minimized")
        delay = min(800, max(0, db.double(forKey: "delay")))
        dismissal = min(800, max(0, db.double(forKey: "dismissal")))
        width = min(360, max(160, db.double(forKey: "width")))
        cornerRadius = min(24, max(0, db.double(forKey: "cornerRadius")))
        excluded = db.stringArray(forKey: "excluded") ?? []
        thumbnails = db.bool(forKey: "thumbnails")
    }

    private func save(_ value: Any, _ key: String) {
        db.set(value, forKey: key)
        onChange?()
    }

    private func saveLayout(_ value: Double, _ key: String) {
        db.set(value, forKey: key)
        onLayoutChange?()
    }
}
