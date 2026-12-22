import AppKit

/// 玻璃样子的下拉菜单（代替系统菜单，外观与工具栏一致）：选中的一行和工具栏里选中的按钮一样，是一块白的胶囊
final class GlassMenu: GlassPopover {
    struct Item {
        let id: String
        let title: String
        var image: NSImage?
        let isSelected: Bool
    }

    private static let rowHeight = GlassPanel.controlHeight
    private static let inset = GlassPanel.padding

    init(items: [Item], blending: NSVisualEffectView.BlendingMode, onSelect: @escaping (String) -> Void) {
        let rows = items.map(GlassMenuRow.init)
        let width = max(112, rows.map(\.fittingWidth).max() ?? 0) + Self.inset * 2
        let step = Self.rowHeight + GlassPanel.spacing
        let height = CGFloat(rows.count) * step - GlassPanel.spacing + Self.inset * 2
        super.init(size: CGSize(width: width, height: height), cornerRadius: GlassPanel.barHeight / 2, blending: blending)
        for (index, row) in rows.enumerated() {
            row.frame = CGRect(x: Self.inset, y: height - Self.inset - Self.rowHeight - CGFloat(index) * step,
                               width: width - Self.inset * 2, height: Self.rowHeight)
            row.action = { [weak self] in
                onSelect(items[index].id)
                self?.close()
            }
            content.addSubview(row)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    #if DEBUG
    func debugChoose(_ index: Int) { content.subviews.compactMap { $0 as? GlassMenuRow }[index].action?() }
    #endif
}

/// 菜单的一行：图标（可以没有）和名称
private final class GlassMenuRow: PanelControl {
    private let item: GlassMenu.Item
    private static let margin: CGFloat = 14

    init(item: GlassMenu.Item) {
        self.item = item
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var color: NSColor { item.isSelected ? Palette.accentInk : Palette.ink }
    private var text: NSAttributedString {
        NSAttributedString(string: item.title, attributes: [.font: roundedFont(ofSize: 13, weight: item.isSelected ? .semibold : .medium),
                                                            .foregroundColor: color])
    }
    private var textX: CGFloat { Self.margin + (item.image == nil ? 0 : 18 + 8) }
    var fittingWidth: CGFloat { textX + ceil(text.size().width) + Self.margin }

    override func updateAppearance() { needsDisplay = true }

    override func accessibilityLabel() -> String? { item.title }
    override func isAccessibilitySelected() -> Bool { item.isSelected }

    override func draw(_ dirtyRect: NSRect) {
        let fill = isPressed ? Palette.pressed : item.isSelected ? Palette.selection : isHovered ? Palette.hover : nil
        if let fill {
            fill.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        }
        if item.isSelected {
            Palette.selectionEdge.setStroke()
            let edge = bounds.insetBy(dx: 0.5, dy: 0.5)
            NSBezierPath(roundedRect: edge, xRadius: edge.height / 2, yRadius: edge.height / 2).stroke()
        }
        if let image = item.image?.tinted(color) {
            let size = image.size
            image.draw(in: CGRect(x: Self.margin + ((18 - size.width) / 2).rounded(), y: ((bounds.height - size.height) / 2).rounded(),
                                  width: size.width, height: size.height))
        }
        text.draw(at: CGPoint(x: textX, y: ((bounds.height - text.size().height) / 2).rounded()))
    }
}

private extension NSImage {
    /// 模板图染成指定的颜色
    func tinted(_ color: NSColor) -> NSImage {
        NSImage(size: size, flipped: false) { rect in
            self.draw(in: rect)
            color.set()
            rect.fill(using: .sourceIn)
            return true
        }
    }
}
