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

/// 图标按钮：悬停时有淡淡的白底；选中时是暗底、图标变成杏色
final class ToolbarButton: PanelControl {
    var isSelected = false { didSet { updateAppearance() } }
    /// 选中的暗底由自己画。一组只能选一个的（标注工具）由外面那块会滑动的来标（SlidingSelection），关掉这个
    var drawsSelection = true { didSet { updateAppearance() } }
    private let iconView = NSImageView()

    init(symbol: String, help: String) {
        super.init(frame: .zero)
        toolTip = help
        iconView.imageScaling = .scaleNone
        addSubview(iconView)
        setSymbol(symbol)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 点在按钮上任何地方（包括图标）都算按这个按钮；藏起来时要自己让开，系统不会替我们判断
    override func hitTest(_ point: NSPoint) -> NSView? {
        !isHidden && frame.contains(point) ? self : nil
    }

    override func isAccessibilitySelected() -> Bool { isSelected }

    /// 更换图标（开关类按钮在开 / 关时显示不同图标）
    func setSymbol(_ symbol: String) {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: toolTip)?.withSymbolConfiguration(config)
        updateAppearance()
    }

    /// 换成自己画的图标（模板图，颜色和系统图标一样跟着按钮状态变）
    func setImage(_ image: NSImage) {
        iconView.image = image
        updateAppearance()
    }

    override func layout() {
        super.layout()
        iconView.frame = bounds
        layer?.cornerRadius = min(SlidingSelection.cornerRadius, min(bounds.width, bounds.height) / 2)
        layer?.cornerCurve = .continuous
    }

    override func updateAppearance() {
        let background: NSColor = if isPressed {
            Palette.pressed
        } else if isSelected {
            drawsSelection ? Palette.selection : .clear
        } else {
            isHovered && isEnabled ? Palette.hover : .clear
        }
        layer?.backgroundColor = background.cgColor
        layer?.borderColor = Palette.selectionEdge.cgColor
        layer?.borderWidth = isSelected && drawsSelection ? 1 : 0
        iconView.contentTintColor = !isEnabled ? Palette.disabledInk : isSelected ? Palette.accentInk : Palette.ink
    }
}

/// 标出选中项的圆角方块：换选中项时滑过去（一下子出发、慢慢停下，不回弹），从无到有、从有到无时淡入淡出。
/// 垫在按钮下面，不接收鼠标
final class SlidingSelection: NSView {
    static let cornerRadius: CGFloat = 9

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = Palette.selection.cgColor
        layer?.borderColor = Palette.selectionEdge.cgColor
        layer?.borderWidth = 1
        layer?.cornerRadius = Self.cornerRadius
        layer?.cornerCurve = .continuous
        alphaValue = 0
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// 移到 rect（和按钮的 frame 同一个坐标）；nil 表示没有选中项
    func move(to rect: CGRect?, animated: Bool = true) {
        guard let layer else { return }
        // 从现在看到的样子接着走：滑到一半又换了选中项时不跳
        let now = layer.presentation() ?? layer
        let x = now.position.x, opacity = now.opacity
        let slides = rect != nil && opacity > 0
        if let rect { frame = rect }
        alphaValue = rect == nil ? 0 : 1
        layer.removeAnimation(forKey: Self.animationKey)
        guard animated, !Motion.isReduced else { return }
        let animation = CABasicAnimation(keyPath: slides ? "position.x" : "opacity")
        animation.fromValue = slides ? x : opacity
        animation.duration = slides ? Motion.slideDuration : 0.15
        animation.timingFunction = Motion.slideCurve
        layer.add(animation, forKey: Self.animationKey)
    }

    private static let animationKey = "选中项"

    #if DEBUG
    var debugIsMoving: Bool { layer?.animation(forKey: Self.animationKey) != nil }
    #endif
}

/// 带颜色的胶囊按钮（图标 + 白字）：「完成」杏色、「开始录制」「停止」珊瑚红。自己就是一块玻璃
final class PillButton: PanelControl {
    var title: String { didSet { label.needsDisplay = true } }
    var symbol: String { didSet { label.needsDisplay = true } }
    var color: NSColor { didSet { updateAppearance() } }
    private let plate: GlassPlate
    /// 图标和字单独一层，盖在玻璃上面
    private let label = OverlayDrawing()

    init(title: String, symbol: String, color: NSColor, help: String) {
        self.title = title
        self.symbol = symbol
        self.color = color
        plate = GlassPlate(color: color, blending: .withinWindow)
        super.init(frame: .zero)
        toolTip = help
        addSubview(plate)
        label.drawing = { [weak self] in self?.drawLabel() }
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 按内容计算的合适宽度
    var fittingWidth: CGFloat { ceil(attributedTitle.size().width) + 54 }

    private var attributedTitle: NSAttributedString {
        NSAttributedString(string: title, attributes: [
            .font: roundedFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor.white.withAlphaComponent(isEnabled ? 1 : 0.5),
        ])
    }

    override func layout() {
        super.layout()
        plate.frame = bounds
        label.frame = bounds
    }

    /// 悬停亮一点，按下暗一点，不能点时变淡
    override func updateAppearance() {
        plate.color = if !isEnabled {
            color.withAlphaComponent(0.4)
        } else if isPressed {
            color.blended(withFraction: 0.18, of: .black) ?? color
        } else if isHovered {
            color.blended(withFraction: 0.14, of: .white) ?? color
        } else {
            color
        }
        label.needsDisplay = true
    }

    override func accessibilityLabel() -> String? { title }

    private func drawLabel() {
        let text = attributedTitle
        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .bold)
            .applying(.init(paletteColors: [.white.withAlphaComponent(isEnabled ? 1 : 0.5)]))
        let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config)
        let textSize = text.size(), iconSize = icon?.size ?? .zero
        let x = (bounds.width - iconSize.width - 6 - textSize.width) / 2
        icon?.draw(in: CGRect(x: x, y: (bounds.height - iconSize.height) / 2, width: iconSize.width, height: iconSize.height))
        text.draw(at: CGPoint(x: x + iconSize.width + 6, y: (bounds.height - textSize.height) / 2))
    }
}

/// 分段选择（帧率 30 / 60）：和标注工具一样，选中的那一段是会滑动的圆角方块 + 杏色的字
final class SegmentedPill: PanelControl {
    let titles: [String]
    var selectedIndex = 0 {
        didSet {
            guard selectedIndex != oldValue else { return }
            selection.move(to: segmentRect(selectedIndex), animated: window != nil)
            labels.needsDisplay = true
        }
    }
    var onSelect: ((Int) -> Void)?
    private let selection = SlidingSelection()
    /// 文字单独一层，盖在选中块上面
    private let labels = OverlayDrawing()

    init(titles: [String], help: String) {
        self.titles = titles
        super.init(frame: .zero)
        toolTip = help
        addSubview(selection)
        labels.drawing = { [weak self] in self?.drawTitles() }
        addSubview(labels)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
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
                .font: roundedFont(ofSize: 13, weight: .semibold),
                .foregroundColor: index == selectedIndex ? Palette.accentInk : Palette.ink,
            ])
            let size = text.size()
            text.draw(at: CGPoint(x: segment.midX - size.width / 2, y: segment.midY - size.height / 2))
        }
    }
}
