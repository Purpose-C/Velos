import AppKit

// 玻璃面板上的控件：图标按钮、带颜色的按钮、分段选择，和标出选中项的滑块

/// 自己画的按钮的公共部分：悬停、按下、旁白（VoiceOver），都和系统按钮一样
class PanelControl: NSView {
    var action: (() -> Void)?
    var isEnabled = true { didSet { updateAppearance() } }
    private(set) var isHovered = false
    private(set) var isPressed = false
    /// 在这个按钮上按下了，还没松手
    private var isTracking = false
    private var trackingArea: NSTrackingArea?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; updateAppearance() }
    override func mouseExited(with event: NSEvent) { isHovered = false; updateAppearance() }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isTracking = true
        isPressed = true
        updateAppearance()
    }

    /// 按住拖出去就弹起来，拖回来又按下；松手时在按钮里才算数
    override func mouseDragged(with event: NSEvent) {
        guard isTracking else { return }
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        guard inside != isPressed else { return }
        isPressed = inside
        updateAppearance()
    }

    override func mouseUp(with event: NSEvent) {
        guard isTracking else { return }
        isTracking = false
        isPressed = false
        updateAppearance()
        let point = convert(event.locationInWindow, from: nil)
        if isEnabled, bounds.contains(point) { clicked(at: point) }
    }

    func clicked(at point: CGPoint) { action?() }

    /// 子类根据状态刷新外观
    func updateAppearance() {}

    // MARK: 旁白

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { toolTip }
    override func accessibilityHelp() -> String? { nil }   // 名字就是提示文字，不念两遍
    override func accessibilityChildren() -> [Any]? { [] }
    override func isAccessibilityEnabled() -> Bool { isEnabled }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        clicked(at: CGPoint(x: bounds.midX, y: bounds.midY))
        return true
    }
}

/// 图标按钮：悬停时有一块淡淡的胶囊；选中时胶囊是一小块玻璃、图标变成杏色
final class ToolbarButton: PanelControl {
    var isSelected = false { didSet { updateAppearance() } }
    /// 选中的胶囊由自己画。一组只能选一个的（标注工具）由外面那块会滑动的来标（SlidingSelection），关掉这个
    var drawsSelection = true { didSet { updateAppearance() } }
    private let bead = GlassBead()
    private let iconView = NSImageView()
    /// 图标右边的小箭头，点它展开菜单；选中的胶囊把它们两个一起包住
    private(set) var arrow: ToolbarButton?
    /// 带小箭头的按钮多宽、箭头那一截多宽
    static let widthWithArrow: CGFloat = 54
    private static let arrowWidth: CGFloat = 21

    init(image: NSImage?, help: String) {
        super.init(frame: .zero)
        toolTip = help
        layer?.masksToBounds = false
        addSubview(bead)
        iconView.imageScaling = .scaleNone
        iconView.image = image
        addSubview(iconView)
        updateAppearance()
    }

    convenience init(symbol: String, help: String) {
        self.init(image: VelosIcons.symbol(symbol), help: help)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func addArrow(help: String, action: @escaping () -> Void) {
        let arrow = ToolbarButton(image: VelosIcons.menuArrow, help: help)
        arrow.action = action
        addSubview(arrow)
        self.arrow = arrow
    }

    /// 点在按钮上任何地方（包括图标）都算按这个按钮；藏起来时要自己让开，系统不会替我们判断
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, frame.contains(point) else { return nil }
        return arrow?.hitTest(convert(point, from: superview)) ?? self
    }

    override func accessibilityChildren() -> [Any]? { arrow.map { [$0] } ?? [] }

    override func isAccessibilitySelected() -> Bool { isSelected }

    /// 更换图标（开关类按钮在开 / 关时显示不同图标）
    func setSymbol(_ symbol: String) {
        setImage(VelosIcons.symbol(symbol))
    }

    /// 换成自己画的图标（模板图，颜色和系统图标一样跟着按钮状态变）
    func setImage(_ image: NSImage?) {
        iconView.image = image
        updateAppearance()
    }

    override func layout() {
        super.layout()
        bead.frame = bounds
        if let arrow {
            // 图标靠左，和只有图标的按钮离左边一样远；箭头紧挨着它
            iconView.frame = CGRect(x: 0, y: 0, width: GlassPanel.buttonWidth, height: bounds.height)
            arrow.frame = CGRect(x: bounds.width - Self.arrowWidth - 2, y: (bounds.height - Self.arrowWidth) / 2, width: Self.arrowWidth, height: Self.arrowWidth)
        } else {
            iconView.frame = bounds
        }
        layer?.cornerRadius = min(bounds.width, bounds.height) / 2
    }

    override func updateAppearance() {
        let background: NSColor = if isPressed {
            Palette.pressed
        } else {
            isHovered && isEnabled && !isSelected ? Palette.hover : .clear
        }
        layer?.backgroundColor = background.cgColor
        bead.isHidden = !(isSelected && drawsSelection)
        arrow?.iconView.contentTintColor = isSelected ? Palette.accentInk : Palette.ink
        iconView.contentTintColor = !isEnabled ? Palette.disabledInk : isSelected ? Palette.accentInk : Palette.ink
    }
}

/// 带颜色的胶囊按钮（图标 + 字）：「完成」杏色、「开始录制」「停止」珊瑚红。自己就是一块染了色的玻璃，字是深的同色
final class PillButton: PanelControl {
    var title: String { didSet { label.needsDisplay = true } }
    var symbol: String { didSet { label.needsDisplay = true } }
    var color: NSColor { didSet { updateAppearance() } }
    private let plate: GlassPlate
    /// 图标和字单独一层，盖在玻璃上面
    private let label = OverlayDrawing()

    init(title: String, symbol: String, color: NSColor, help: String, blending: NSVisualEffectView.BlendingMode? = .withinWindow) {
        self.title = title
        self.symbol = symbol
        self.color = color
        plate = GlassPlate(color: color.glassy, blending: blending)
        super.init(frame: .zero)
        toolTip = help
        plate.isButton = true
        addSubview(plate)
        label.drawing = { [weak self] in self?.drawLabel() }
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 图标的颜色；不设就和字一样
    var symbolColor: NSColor? { didSet { label.needsDisplay = true } }
    private var ink: NSColor {
        let ink = color == Palette.accent ? Palette.amberInk : color == Palette.hot ? Palette.hotInk : Palette.ink
        return ink.withAlphaComponent(isEnabled ? 1 : 0.4)
    }

    /// 按内容计算的合适宽度
    var fittingWidth: CGFloat { ceil(attributedTitle.size().width) + 54 }

    private var attributedTitle: NSAttributedString {
        NSAttributedString(string: title, attributes: [
            .font: roundedFont(ofSize: 13, weight: .semibold),
            .foregroundColor: ink,
        ])
    }

    override func layout() {
        super.layout()
        plate.frame = bounds
        label.frame = bounds
    }

    /// 悬停、按下时鼓起来、亮起来（GlassPlate 管），不能点时变淡
    override func updateAppearance() {
        plate.color = color.glassy.withAlphaComponent(isEnabled ? color.glassy.alphaComponent : 0.4)
        plate.isButton = isEnabled
        plate.isPressed = isPressed
        label.needsDisplay = true
    }

    override func accessibilityLabel() -> String? { title }

    private func drawLabel() {
        let text = attributedTitle
        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .bold)
            .applying(.init(paletteColors: [symbolColor ?? ink]))
        let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config)
        let textSize = text.size(), iconSize = icon?.size ?? .zero
        let x = (bounds.width - iconSize.width - 6 - textSize.width) / 2
        icon?.draw(in: CGRect(x: x, y: (bounds.height - iconSize.height) / 2, width: iconSize.width, height: iconSize.height))
        text.draw(at: CGPoint(x: x + iconSize.width + 6, y: (bounds.height - textSize.height) / 2))
    }
}

/// 分段选择（帧率 30 / 60、设置里的选项）：和标注工具一样，选中的那一段是会滑动的玻璃 + 杏色的字
final class SegmentedPill: PanelControl {
    let titles: [String]
    var selectedIndex = 0 {
        didSet {
            guard selectedIndex != oldValue else { return }
            labels.needsDisplay = true
            selection.move(to: segmentRect(selectedIndex), animated: window != nil)
        }
    }
    var onSelect: ((Int) -> Void)?
    private let selection = SlidingSelection()
    private let fontSize: CGFloat
    /// 文字单独一层，盖在选中块上面
    private let labels = OverlayDrawing()

    init(titles: [String], help: String?, fontSize: CGFloat = 13) {
        self.titles = titles
        self.fontSize = fontSize
        super.init(frame: .zero)
        toolTip = help
        labels.wantsLayer = true
        selection.contents = { [weak self] in self.map { [$0.labels] } ?? [] }
        addSubview(selection)
        labels.drawing = { [weak self] in self?.drawTitles() }
        addSubview(labels)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        guard labels.frame != bounds else { return }
        labels.frame = bounds
        selection.move(to: segmentRect(selectedIndex), animated: false)
    }

    override func clicked(at point: CGPoint) {
        onSelect?(min(Int(point.x / (bounds.width / CGFloat(titles.count))), titles.count - 1))
    }

    override func accessibilityValue() -> Any? { titles[selectedIndex] }

    /// 旁白的「按下」：换到下一个
    override func accessibilityPerformPress() -> Bool {
        onSelect?((selectedIndex + 1) % titles.count)
        return true
    }

    private func segmentRect(_ index: Int) -> CGRect {
        let spacing = GlassPanel.spacing
        let width = (bounds.width + spacing) / CGFloat(titles.count) - spacing
        return CGRect(x: CGFloat(index) * (width + spacing), y: 0, width: width, height: bounds.height)
    }

    private func drawTitles() {
        for (index, title) in titles.enumerated() {
            let segment = segmentRect(index)
            let text = NSAttributedString(string: title, attributes: [
                .font: roundedFont(ofSize: fontSize, weight: .semibold),
                .foregroundColor: index == selectedIndex ? Palette.accentInk : Palette.ink,
            ])
            let size = text.size()
            text.draw(at: CGPoint(x: segment.midX - size.width / 2, y: segment.midY - size.height / 2))
        }
    }
}
