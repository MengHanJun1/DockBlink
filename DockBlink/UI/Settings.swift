import SwiftUI
import UniformTypeIdentifiers

final class AccessState: ObservableObject {
    @Published private(set) var ax = AXIsProcessTrusted()
    @Published private(set) var screen = CGPreflightScreenCaptureAccess()
    var updated: (() -> Void)?

    func check() {
        let currentAX = AXIsProcessTrusted()
        let currentScreen = CGPreflightScreenCaptureAccess()
        guard currentAX != ax || currentScreen != screen else { return }
        ax = currentAX; screen = currentScreen
        updated?()
    }

    func grantScreen() {
        if CGRequestScreenCaptureAccess() { check() }
        else { Permissions.settings("ScreenCapture") }
    }
}

struct SettingsView: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var access: AccessState
    @State private var section = 0
    @State private var selectingApp = false

    private var summary: String {
        if !prefs.enabled { return "已暂停" }
        if !access.ax { return "需要辅助功能权限" }
        return access.screen && prefs.thumbnails ? "窗口预览已开启" : "仅显示窗口标题"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 58, height: 58)
                VStack(alignment: .leading, spacing: 4) {
                    Text("DockBlink").font(.system(size: 19, weight: .semibold))
                    HStack(spacing: 6) {
                        Circle().fill(!prefs.enabled ? Color.secondary : access.ax ? .green : .orange)
                            .frame(width: 7, height: 7)
                        Text(summary).font(.callout).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Toggle("启用窗口预览", isOn: $prefs.enabled).labelsHidden().toggleStyle(.switch)
            }.padding(.horizontal, 24).padding(.bottom, 14)
            Picker("设置", selection: $section) {
                Text("预览").tag(0)
                Text("权限").tag(1)
                Text("排除应用").tag(2)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 306).padding(.bottom, 10)
            Divider()
            Group {
                if section == 1 { permissions }
                else if section == 2 { exclusions }
                else { options }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 500, height: 558)
        .onAppear { if !access.ax || (!access.screen && prefs.thumbnails) { section = 1 } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            access.check()
        }
    }

    private var options: some View {
        Form {
            Section("窗口") {
                Toggle("显示窗口缩略图", isOn: $prefs.thumbnails)
                Toggle("只有一个窗口时也显示", isOn: $prefs.showSingle)
                Toggle("显示已最小化的窗口", isOn: $prefs.minimized)
            }
            Section("鼠标与布局") {
                setting("悬停延迟", $prefs.delay, 0...800, step: 25, unit: "ms")
                setting("关闭延迟", $prefs.dismissal, 0...800, step: 10, unit: "ms")
                setting("卡片宽度", $prefs.width, 160...360, step: 10, unit: "pt")
                setting("整体圆角", $prefs.cornerRadius, 0...24, step: 1, unit: "pt")
            }
            HStack {
                Text("将指针移到 Dock 图标上，点选要使用的窗口。")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("恢复默认值") {
                    prefs.delay = 200; prefs.dismissal = 180; prefs.width = 240; prefs.cornerRadius = 14
                    prefs.showSingle = true; prefs.minimized = true; prefs.thumbnails = true
                }
            }
        }.formStyle(.grouped)
    }

    private func setting(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                         step: Double, unit: String) -> some View {
        HStack {
            Text(name).frame(width: 85, alignment: .leading)
            Slider(value: Binding(get: { value.wrappedValue }, set: {
                value.wrappedValue = ($0 / step).rounded() * step
            }), in: range).accessibilityLabel(name)
            Text("\(Int(value.wrappedValue)) \(unit)").monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 70, alignment: .trailing)
        }
    }

    private var permissions: some View {
        Form {
            Section("系统访问") {
                permission("辅助功能", symbol: "accessibility", detail: "识别 Dock 图标，切换到你选中的窗口。", granted: access.ax) {
                    if access.ax { Permissions.settings("Accessibility") } else { Permissions.requestAX() }
                }
                permission("屏幕录制", symbol: "rectangle.dashed.badge.record",
                           detail: "只为悬停的应用生成缩略图。未授权时显示标题。", granted: access.screen) {
                    if access.screen { Permissions.settings("ScreenCapture") } else { access.grantScreen() }
                }
            }
            Section {
                Text("缩略图仅在本机内存中短暂保留。不会保存截图、上传窗口内容或录制音频。")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text("授权后若仍未生效，请退出并重新打开应用。")
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("重新检查") { access.check() }
                }
            }
        }.formStyle(.grouped)
    }

    private func permission(_ name: String, symbol: String, detail: String, granted: Bool,
                            action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.title2).frame(width: 26).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(name).fontWeight(.medium)
                    if granted { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("已授权") }
                }
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(granted ? "管理…" : "开启…", action: action)
        }.padding(.vertical, 8)
    }

    private var exclusions: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("这些应用保留原生 Dock 行为，不读取窗口列表或生成预览。")
                .foregroundStyle(.secondary)
            List {
                ForEach(prefs.excluded, id: \.self) { id in
                    HStack {
                        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 26, height: 26)
                            Text(url.deletingPathExtension().lastPathComponent)
                        } else { Text(id) }
                        Spacer()
                        Button("移除") { prefs.excluded.removeAll { $0 == id } }.buttonStyle(.link)
                    }.padding(.vertical, 3)
                }
            }
            .overlay {
                if prefs.excluded.isEmpty {
                    Label("暂无排除应用", systemImage: "minus.circle").foregroundStyle(.secondary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            Button { selectingApp = true } label: { Label("添加应用…", systemImage: "plus") }
                .fileImporter(isPresented: $selectingApp, allowedContentTypes: [.applicationBundle]) { result in
                    guard let url = try? result.get(), let id = Bundle(url: url)?.bundleIdentifier,
                          !prefs.excluded.contains(id) else { return }
                    prefs.excluded.append(id)
                }
        }.padding(24)
    }
}
