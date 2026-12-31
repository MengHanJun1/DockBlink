import AppKit
import SwiftUI

final class PassivePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(size: CGSize) {
        super.init(contentRect: CGRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isExcludedFromWindowsMenu = true
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.transient, .ignoresCycle, .canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        acceptsMouseMovedEvents = true
        animationBehavior = .none
    }
}

final class FirstClickView<T: View>: NSHostingView<T> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Manual verification runs only against dedicated Finder folders named DockBlink-Test-1…5.
final class FinderLab: ObservableObject {
    private let service = WindowService()
    private var intent = Intent()
    private var panel: NSPanel?
    @Published var rows = [WindowRow]()
    @Published var mode = ActivationMode.adaptive
    @Published var status = ""
    private var attempts = 0
    private var successes = 0

    func present() {
        close()
        intent = Intent()
        let view = FirstClickView(rootView: LabView(lab: self))
        let window = PassivePanel(size: CGSize(width: 360, height: 380))
        window.contentView = view
        window.center()
        window.isMovableByWindowBackground = true
        window.orderFrontRegardless()
        panel = window
        reload()
    }

    func reload() {
        guard AXIsProcessTrusted() else { status = "请先开启辅助功能"; return }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else { return }
        service.windows(of: app.processKey, intent: intent) { [weak self] windows in
            guard let self else { return }
            self.rows = (windows ?? []).filter { row in (1...5).contains { row.title == "DockBlink-Test-\($0)" } }
                .sorted { $0.title < $1.title }
            self.status = "已识别 \(self.rows.count) 个测试窗口"
        }
    }

    func choose(_ row: WindowRow) {
        intent.cancel()
        intent = Intent()
        let start = ProcessInfo.processInfo.systemUptime
        service.select(row, mode: mode, intent: intent) { [weak self] result in
            guard let self else { return }
            self.attempts += 1
            if result == .focused { self.successes += 1 }
            let ms = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
            self.status = "\(result.rawValue) · \(ms) ms · 焦点 \(self.successes)/\(self.attempts)"
        }
    }

    func close() {
        intent.cancel()
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        rows = []
        service.clear()
    }
}

private struct LabView: View {
    @ObservedObject var lab: FinderLab
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Finder 窗口验证").font(.headline)
                Spacer()
                Button("关闭") { lab.close() }
            }
            Picker("方式", selection: $lab.mode) {
                ForEach(ActivationMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Text("仅列出 DockBlink-Test-1 到 DockBlink-Test-5。点击后检查焦点，并观察其余窗口的相对层级。")
                .font(.callout).foregroundStyle(.secondary)
            ScrollView {
                ForEach(lab.rows) { row in
                    Button { lab.choose(row) } label: {
                        Label(row.title, systemImage: "folder").frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            HStack {
                Text(lab.status).font(.caption).monospacedDigit()
                Spacer()
                if AXIsProcessTrusted() {
                    Button("重新读取") { lab.reload() }
                } else {
                    Button("授权") { Permissions.requestAX(); lab.close() }
                }
            }
        }
        .padding(20).frame(width: 360, height: 380)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}
