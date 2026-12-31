import AppKit
import SwiftUI

private enum Metrics {
    static let spacing: CGFloat = 8
    static let inset: CGFloat = 12
    static let header: CGFloat = 26
    static var headerArea: CGFloat { 2 * inset + header + spacing }
}

final class CardModel: ObservableObject {
    @Published var rows: [WindowRow] = []
    @Published var images = [UUID: CGImage]()
    @Published var unavailable = Set<UUID>()
    @Published var previous = Set<UUID>()
    @Published var columns = 1
    @Published var width: CGFloat = 240
    @Published var cornerRadius: CGFloat = 14
    @Published var pictures = false
    var height: CGFloat { pictures ? (width * 0.625).rounded() + 40 : 38 }
    var appName = ""
    var icon: NSImage?
    var choose: ((WindowRow) -> Void)?
    var visible: ((UUID, Bool) -> Void)?
    var pressed: UUID?

    func clean() {
        pressed = nil
        rows = []
        images = [:]
        previous = []
        unavailable = []
        icon = nil
    }
}

private struct Card: View {
    @ObservedObject var model: CardModel
    let row: WindowRow
    let index: Int
    @State private var hover = false

    var body: some View {
        let cardShape = RoundedRectangle(cornerRadius: (model.cornerRadius * 0.70).rounded(), style: .continuous)
        let imageShape = RoundedRectangle(cornerRadius: model.cornerRadius * 0.5, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            if model.pictures {
                ZStack {
                    if let image = model.images[row.id] {
                        // Clip the fitted image itself, not just its wider letterbox.
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .aspectRatio(CGFloat(image.width) / CGFloat(image.height), contentMode: .fit)
                            .clipShape(imageShape)
                            .overlay(imageShape.strokeBorder(.primary.opacity(0.13), lineWidth: 0.6))
                            .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                    } else if let icon = model.icon {
                        imageShape.fill(.primary.opacity(0.045))
                        Image(nsImage: icon).resizable().scaledToFit()
                            .frame(width: 42, height: 42).opacity(0.8)
                    }
                    if model.previous.contains(row.id) || model.unavailable.contains(row.id) {
                        Text(model.previous.contains(row.id) ? "上次预览" : "暂无预览")
                            .font(.caption2).padding(.horizontal, 6).padding(.vertical, 3)
                            .background(.regularMaterial, in: Capsule())
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(6)
                    }
                }
                .frame(width: model.width - 10, height: model.height - 40)
                .padding(.top, 5)
            }
            HStack(spacing: 5) {
                if row.minimized || row.hidden {
                    Image(systemName: row.minimized ? "minus.circle" : "eye.slash")
                        .accessibilityLabel(row.minimized ? "已最小化" : "已隐藏")
                }
                Text(row.title.isEmpty ? "未命名窗口 \(index + 1)" : Matcher.displayTitle(row))
                    .font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                if row.title.isEmpty == false && model.rows.filter({ $0.title == row.title }).count > 1 {
                    Text("#\(index + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 5).frame(height: model.pictures ? 34 : 38)
        }
        .padding(.horizontal, 5)
        .frame(width: model.width, height: model.height)
        .background(.primary.opacity(hover ? 0.11 : 0.04), in: cardShape)
        .clipShape(cardShape)
        .overlay(cardShape.strokeBorder(.primary.opacity(hover ? 0.14 : 0.045), lineWidth: 0.75))
        .contentShape(cardShape)
        .animation(.easeOut(duration: 0.10), value: hover)
        .onHover { hover = $0 }
        .onDisappear { if model.pressed == row.id { model.pressed = nil } }
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local).onChanged { _ in
            if model.pressed == nil { model.pressed = row.id }
        }.onEnded { event in
            defer { model.pressed = nil }
            let rect = CGRect(x: 0, y: 0, width: model.width, height: model.height)
            if model.pressed == row.id, rect.contains(event.location), model.rows.contains(row) {
                model.choose?(row)
            }
        })
        .onAppear { model.visible?(row.id, true) }
        .onDisappear { model.visible?(row.id, false) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.choose?(row) }
    }
}

struct PreviewView: View {
    @ObservedObject var model: CardModel
    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.spacing) {
            HStack(spacing: 6) {
                if let icon = model.icon {
                    Image(nsImage: icon).resizable().frame(width: 19, height: 19)
                }
                Text(model.appName).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text("\(model.rows.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.primary.opacity(0.065), in: Capsule())
                Spacer()
                if !model.pictures {
                    Text("仅标题").font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 5).frame(height: Metrics.header)
            ScrollView(.vertical) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(model.width), spacing: Metrics.spacing),
                                         count: model.columns), spacing: Metrics.spacing) {
                    ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                        Card(model: model, row: row, index: index)
                    }
                }
            }.scrollBounceBehavior(.basedOnSize)
        }.padding(Metrics.inset)
    }
}

/// NSVisualEffectView composites the backdrop separately from its child views.
/// Mask that layer explicitly, including when the panel changes size or scale.
private final class RoundedBackdrop: NSVisualEffectView {
    private var maskSize = CGSize.zero
    private var maskScale: CGFloat = 0
    var radius: CGFloat = 14 {
        didSet {
            guard radius != oldValue else { return }
            layer?.cornerRadius = radius
            maskSize = .zero
            needsLayout = true
        }
    }

    override func layout() {
        super.layout()
        let size = bounds.size
        let scale = window?.backingScaleFactor ?? 1
        guard size.width > 0, size.height > 0, size != maskSize || scale != maskScale else { return }
        maskSize = size
        maskScale = scale
        let radius = self.radius
        maskImage = radius == 0 ? nil : NSImage(size: size, flipped: false) { rect in
            NSColor.white.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        window?.invalidateShadow()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }
}

final class PanelHost {
    let model = CardModel()
    private let panel = PassivePanel(size: CGSize(width: 300, height: 200))
    private let blur = RoundedBackdrop()
    private var dismissal: DispatchWorkItem?
    var frame: CGRect? { panel.isVisible && dismissal == nil ? panel.frame : nil }
    var visibleCardCount: Int {
        guard let frame else { return 0 }
        let lines = (frame.height - Metrics.headerArea + Metrics.spacing) / (model.height + Metrics.spacing)
        return max(1, Int(ceil(lines))) * model.columns
    }

    init() {
        blur.material = .popover
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = blur.radius
        blur.layer?.cornerCurve = .circular
        blur.layer?.masksToBounds = true
        blur.layer?.borderWidth = 0.75
        blur.layer?.borderColor = NSColor.white.withAlphaComponent(0.32).cgColor
        panel.contentView = blur
        let content = FirstClickView(rootView: PreviewView(model: model))
        content.sizingOptions = []
        content.frame = blur.bounds
        content.autoresizingMask = [.width, .height]
        blur.addSubview(content)
    }

    func present(_ anchor: Anchor, app: NSRunningApplication, screen: NSScreen,
                 rows: [WindowRow], width: CGFloat, pictures: Bool, radius: CGFloat = 14) {
        let area = screen.visibleFrame.insetBy(dx: 10, dy: 10)
        let side = anchor.edge != .bottom
        let cardWidth = min(width, max(90, area.width - 2 * Metrics.inset))
        let spacing = Metrics.spacing
        let available = max(1, Int((area.width - 2 * Metrics.inset + spacing) / (cardWidth + spacing)))
        let height = pictures ? (cardWidth * 0.625).rounded() + 40 : 38
        let perCol = max(1, Int((area.height - Metrics.headerArea + spacing) / (height + spacing)))
        let count = rows.count
        guard count > 0 else { hide(); return }
        let columns = min(available, side || !pictures ? (count + perCol - 1) / perCol : count)
        let lines = (count + columns - 1) / columns
        let size = CGSize(width: CGFloat(columns) * (cardWidth + spacing) - spacing + 2 * Metrics.inset,
                          height: CGFloat(lines) * (height + spacing) - spacing + Metrics.headerArea)
        let rect = Geometry.popup(icon: anchor.frame, edge: anchor.edge, area: area, desired: size)
        let show = frame == nil
        dismissal?.cancel(); dismissal = nil
        if show {
            model.appName = app.localizedName ?? anchor.process.bundleID
            model.icon = app.icon
        }
        if model.pictures != pictures { model.pictures = pictures }
        if model.columns != columns { model.columns = columns }
        if model.width != cardWidth { model.width = cardWidth }
        let clampedRadius = min(24, max(0, radius))
        if model.cornerRadius != clampedRadius { model.cornerRadius = clampedRadius }
        blur.radius = clampedRadius
        if model.rows != rows { model.rows = rows }
        if panel.frame != rect { panel.setFrame(rect, display: true) }
        guard show else { return }
        panel.ignoresMouseEvents = false
        panel.alphaValue = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 1 : 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.09
            panel.animator().alphaValue = 1
        }
    }

    func hide(animate: Bool = false) {
        dismissal?.cancel(); dismissal = nil
        panel.ignoresMouseEvents = true
        if animate && panel.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let work = DispatchWorkItem { [weak self] in self?.hide() }
            dismissal = work
            NSAnimationContext.runAnimationGroup { group in
                group.duration = 0.08
                panel.animator().alphaValue = 0
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.09, execute: work)
        } else {
            panel.orderOut(nil)
            model.clean()
        }
    }
}
