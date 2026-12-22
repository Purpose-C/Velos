import AppKit

/// 玻璃样子的下拉菜单（代替系统菜单，外观与工具栏一致）。
/// 显示在所在视图里；点菜单外任何地方、或按 Esc 都会关闭。
final class GlassMenu: NSView {
    struct Item {
        let id: String
        let title: String
        let isSelected: Bool
    }

    private let panel: GlassPanel
    private let catcher = DismissCatcher()
    private var onSelect: ((String) -> Void)?
    private static let rowHeight: CGFloat = 30
    private static let inset: CGFloat = 6

    /// - Parameters:
    ///   - anchor: 触发按钮在 superview 中的位置；菜单默认出现在它上方（下方放不下时出现在下方）
    @discardableResult
    static func show(items: [Item], in superview: NSView, anchor: CGRect,
                     blending: NSVisualEffectView.BlendingMode, onSelect: @escaping (String) -> Void) -> GlassMenu {
        let menu = GlassMenu(items: items, blending: blending)
        menu.onSelect = onSelect
        menu.catcher.frame = superview.bounds
        menu.catcher.onDismiss = { [weak menu] in menu?.close() }
        superview.addSubview(menu.catcher)
        superview.addSubview(menu)
        let size = menu.frame.size
        var origin = CGPoint(x: anchor.midX - size.width / 2, y: anchor.maxY + 8)
        if origin.y + size.height > superview.bounds.maxY - 4 { origin.y = anchor.minY - 8 - size.height }
        origin.x = min(max(origin.x, 4), superview.bounds.maxX - size.width - 4)
        menu.setFrameOrigin(CGPoint(x: origin.x.rounded(), y: origin.y.rounded()))
        return menu
    }

    private init(items: [Item], blending: NSVisualEffectView.BlendingMode) {
        panel = GlassPanel(cornerRadius: 15, blending: blending)
        super.init(frame: .zero)
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let textWidth = items.map { NSAttributedString(string: $0.title, attributes: [.font: font]).size().width }.max() ?? 100
        let width = max(200, ceil(textWidth) + 52)
        let height = CGFloat(items.count) * Self.rowHeight + Self.inset * 2
        frame = CGRect(x: 0, y: 0, width: width, height: height)
        panel.frame = bounds
        addSubview(panel)
        for (index, item) in items.enumerated() {
            let row = GlassMenuRow(item: item)
            row.frame = CGRect(x: Self.inset, y: height - Self.inset - CGFloat(index + 1) * Self.rowHeight,
                               width: width - Self.inset * 2, height: Self.rowHeight)
            row.action = { [weak self] in
                self?.onSelect?(item.id)
                self?.close()
            }
            panel.addSubview(row)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func close() {
        catcher.removeFromSuperview()
        removeFromSuperview()
    }

    var isOpen: Bool { superview != nil }
}

/// 菜单的一行：左侧勾选（杏色），右侧名称；悬停时圆角高亮
private final class GlassMenuRow: PanelControl {
    private let item: GlassMenu.Item

    init(item: GlassMenu.Item) {
        self.item = item
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func updateAppearance() { needsDisplay = true }

    override func accessibilityLabel() -> String? { item.title }
    override func isAccessibilitySelected() -> Bool { item.isSelected }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered {
            (isPressed ? Palette.pressed : Palette.hover).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 9, yRadius: 9).fill()
        }
        if item.isSelected {
            let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .bold)
                .applying(.init(paletteColors: [Palette.accentInk]))
            if let check = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
                check.draw(in: CGRect(x: 10, y: (bounds.height - check.size.height) / 2,
                                      width: check.size.width, height: check.size.height))
            }
        }
        let text = NSAttributedString(string: item.title, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: item.isSelected ? .semibold : .medium),
            .foregroundColor: Palette.ink,
        ])
        let size = text.size()
        text.draw(at: CGPoint(x: 32, y: (bounds.height - size.height) / 2))
    }
}

/// 菜单打开时铺在下面的透明层：点到它就关闭菜单（这次点击不会传给下面）
final class DismissCatcher: NSView {
    var onDismiss: (() -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onDismiss?() }
    override func rightMouseDown(with event: NSEvent) { onDismiss?() }
}
