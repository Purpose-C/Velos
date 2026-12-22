import AppKit

/// 标注工具栏（样子见 GlassStyle），一组按钮一块玻璃：
/// 第一行：[标注工具，最后是马赛克或模糊 ▾] [撤销 重做] [长截图 钉图 保存] [取消] [✓ 完成]
/// 第二行（选了工具或选中了标注时出现）：7 种颜色 + 任意颜色 | 粗细 / 字号 / 强度 | 不透明度
final class AnnotationToolbar: NSView {
    enum Action {
        case undo, redo, pin, save, longCapture, cancel, done
    }

    var onSelectTool: ((AnnotationTool?) -> Void)?
    /// 属性栏里改了颜色、大小（点，含义按工具不同）、实心 / 文字背景、不透明度（0.1 ~ 1）
    var onChangeStyle: (((inout AnnotationStyle) -> Void) -> Void)?
    var onAction: ((Action) -> Void)?

    private let mainBar: GlassPanel
    private let propertyBar: GlassPanel
    private var toolButtons: [AnnotationTool: ToolbarButton] = [:]
    /// 马赛克、模糊共用的按钮：图标是上次用的那种
    private let coverButton = ToolbarButton(image: nil, help: "")
    private let coverMenuButton = ToolbarButton(image: VelosIcons.menuArrow, help: "选择马赛克或模糊")
    /// 标出选中的工具，换工具时滑过去
    private let selection = SlidingSelection()
    /// 选中的颜色后面垫着的那一颗
    private let colorSelection = SlidingSelection(style: .init(swell: CGSize(width: 0.2, height: 0.2)))
    private var selectionPlaced = false
    private var actionButtons: [Action: ToolbarButton] = [:]
    private let doneButton = PillButton(title: "完成", symbol: "checkmark", color: Palette.accent, help: "完成（Enter）")
    private var colorButtons: [SwatchButton] = []
    private let sizeSlider = SizeSlider()
    private let fillButton = ToolbarButton(symbol: "rectangle.fill", help: "实心")
    private let propertySeparator = PanelSeparator()
    private let customColorButton = CustomColorButton()
    private let opacitySeparator = PanelSeparator()
    private let opacitySlider = OpacitySlider()
    private let blending: NSVisualEffectView.BlendingMode
    /// 截图界面有「长截图」按钮；重新编辑窗口没有
    private let showsLongCapture: Bool
    private var currentColor: NSColor = AnnotationPalette.colors[0]
    /// 展开着的调色盘，或马赛克 / 模糊的菜单
    private(set) var popover: GlassPopover?

    private static let buttonSize = CGSize(width: GlassPanel.buttonWidth, height: GlassPanel.controlHeight)
    private static let spacing = GlassPanel.spacing
    private static let padding = GlassPanel.padding

    #if DEBUG
    /// 自测：长截图按钮是否可用；没有这个按钮时为 nil
    var debugLongCaptureEnabled: Bool? { actionButtons[.longCapture]?.isEnabled }
    #endif

    /// - Parameters:
    ///   - blending: 截图界面 .withinWindow（虚化冻结画面）；编辑窗口同样
    ///   - showsLongCapture: 显示「长截图」按钮（只在截图界面）
    init(blending: NSVisualEffectView.BlendingMode = .withinWindow, showsLongCapture: Bool = false) {
        mainBar = GlassPanel(blending: blending)
        propertyBar = GlassPanel(blending: blending)
        self.blending = blending
        self.showsLongCapture = showsLongCapture
        super.init(frame: .zero)
        addSubview(mainBar)
        addSubview(propertyBar)
        buildMainBar()
        buildPropertyBar()
        update(tool: nil, style: AnnotationStyle(), canUndo: false, canRedo: false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 两行之间的空隙不拦截鼠标（让下面的遮罩照常接收）
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }

    // MARK: - 构建

    private func buildMainBar() {
        mainBar.addSubview(selection)
        var tools: [(view: NSView, width: CGFloat)] = AnnotationTool.allCases.filter { !AnnotationTool.covers.contains($0) }.map { tool in
            let button = ToolbarButton(image: tool.icon, help: tool.title)
            // 弱引用 button：按钮持有这个闭包，闭包再强引用按钮就成了循环引用，
            // 每次截图后工具栏的按钮（连同图标、图层）都释放不掉，用得越多内存越高
            button.action = { [weak self, weak button] in
                guard let self, let button else { return }
                // 再点一次当前工具：取消选择（回到调整选区）
                self.onSelectTool?(button.isSelected ? nil : tool)
            }
            button.drawsSelection = false
            toolButtons[tool] = button
            return (button, Self.buttonSize.width)
        }
        coverButton.drawsSelection = false
        coverButton.action = { [weak self] in
            guard let self else { return }
            self.onSelectTool?(self.coverButton.isSelected ? nil : ToolStyleMemory.cover)
        }
        for tool in AnnotationTool.covers { toolButtons[tool] = coverButton }
        tools.append((coverButton, Self.buttonSize.width))
        coverMenuButton.action = { [weak self] in self?.toggleCoverMenu() }
        tools.append((coverMenuButton, ToolbarButton.menuArrowWidth))
        mainBar.addGroup(tools)
        selection.contents = { [weak self] in self.map { Array(Set($0.toolButtons.values)) } ?? [] }
        addGroup([actionButton(.undo, symbol: "arrow.uturn.backward", help: "撤销（⌘Z）"),
                  actionButton(.redo, symbol: "arrow.uturn.forward", help: "重做（⌘⇧Z）")])
        // 长截图放在钉图、下载的左边
        var output = [actionButton(.pin, symbol: "pin", help: "钉在屏幕上"),
                      actionButton(.save, symbol: "square.and.arrow.down", help: "保存到文件（⌘S）")]
        if showsLongCapture {
            let button = actionButton(.longCapture, symbol: "scissors", help: "长截图：滚动页面，截取超出屏幕的内容")
            button.setImage(VelosIcons.longCapture)
            output.insert(button, at: 0)
        }
        addGroup(output)
        mainBar.addGroup([(actionButton(.cancel, symbol: "xmark", help: "取消（Esc）"), GlassPanel.controlHeight)])   // 自己一块，是圆的
        doneButton.action = { [weak self] in self?.onAction?(.done) }
        mainBar.addButton(doneButton)
    }

    private func addGroup(_ buttons: [ToolbarButton]) {
        mainBar.addGroup(buttons.map { ($0, Self.buttonSize.width) })
    }

    private func actionButton(_ action: Action, symbol: String, help: String) -> ToolbarButton {
        let button = ToolbarButton(symbol: symbol, help: help)
        button.action = { [weak self] in self?.onAction?(action) }
        actionButtons[action] = button
        return button
    }

    private func buildPropertyBar() {
        propertyBar.addSubview(colorSelection)
        colorSelection.contents = { [weak self] in self.map { $0.colorButtons + [$0.customColorButton] } ?? [] }
        for color in AnnotationPalette.colors {
            let swatch = SwatchButton(color: color)
            swatch.action = { [weak self] in self?.onChangeStyle?({ $0.color = color }) }
            propertyBar.addSubview(swatch)
            colorButtons.append(swatch)
        }
        customColorButton.action = { [weak self] in self?.toggleColorPicker() }
        propertyBar.addSubview(customColorButton)
        propertyBar.addSubview(propertySeparator)
        sizeSlider.onChange = { [weak self] value in self?.onChangeStyle?({ $0.size = value }) }
        propertyBar.addSubview(sizeSlider)
        fillButton.action = { [weak self] in self?.onChangeStyle?({ $0.filled.toggle() }) }
        propertyBar.addSubview(fillButton)
        propertyBar.addSubview(opacitySeparator)
        opacitySlider.onChange = { [weak self] value in self?.onChangeStyle?({ $0.opacity = value }) }
        propertyBar.addSubview(opacitySlider)
    }

    // MARK: - 调色盘、马赛克和模糊的菜单

    var colorPicker: ColorPickerView? { popover as? ColorPickerView }
    var isShowingColorPicker: Bool { colorPicker != nil }

    /// 关上展开着的面板；原来开着的返回 true（Esc 先关它）
    @discardableResult
    func closePopover(animated: Bool = true) -> Bool {
        guard let popover else { return false }
        popover.close(animated: animated)
        return true
    }

    /// 小箭头：展开、收起菜单，选了哪个就用哪个
    private func toggleCoverMenu() {
        if popover is GlassMenu { closePopover(); return }
        guard let host = superview else { return }
        let items = AnnotationTool.covers.map { GlassMenu.Item(id: $0.rawValue, title: $0.title, image: $0.icon, isSelected: $0 == ToolStyleMemory.cover) }
        let menu = GlassMenu(items: items, blending: blending) { [weak self] id in self?.onSelectTool?(AnnotationTool(rawValue: id)) }
        show(menu)
        menu.present(in: host, from: host.convert(coverMenuButton.frame, from: mainBar), avoiding: host.convert(mainBar.frame, from: self),
                     below: true)
    }

    private func show(_ new: GlassPopover) {
        closePopover()
        popover = new
        new.onClose = { [weak self, weak new] in
            if self?.popover === new { self?.popover = nil }
        }
    }

    private func toggleColorPicker() {
        if isShowingColorPicker { closePopover(); return }
        guard let host = superview else { return }
        let picker = ColorPickerView(color: currentColor, blending: blending)
        show(picker)
        picker.onChange = { [weak self] color, opacity in
            self?.onChangeStyle?({
                $0.color = color
                if let opacity { $0.opacity = min(max(opacity, 0.1), 1) }   // 颜色代码里带了不透明度（#RRGGBBAA、rgba）
            })
        }
        // 避开整个工具栏，不挡住主栏
        picker.present(in: host, from: host.convert(customColorButton.frame, from: propertyBar), avoiding: frame)
    }

    /// 工具栏移走（截图结束、换屏幕）时展开着的面板一起关掉
    override func viewWillMove(toSuperview newSuperview: NSView?) {
        if newSuperview !== superview { closePopover(animated: false) }
        super.viewWillMove(toSuperview: newSuperview)
    }

    // MARK: - 状态

    /// 刷新选中状态；选了工具时显示第二行（马赛克 / 模糊只显示强度）。
    /// - Parameter selectionTool: 没选工具但选中了标注时，按这个标注的种类显示第二行
    /// - Parameter canLongCapture: 长截图按钮是否可用（已经画了标注时不可用）
    func update(tool: AnnotationTool?, style: AnnotationStyle, canUndo: Bool, canRedo: Bool,
                selectionTool: AnnotationTool? = nil, canLongCapture: Bool = true) {
        if let tool, AnnotationTool.covers.contains(tool), tool != ToolStyleMemory.cover { ToolStyleMemory.cover = tool }
        coverButton.setImage(ToolStyleMemory.cover.icon)
        coverButton.toolTip = ToolStyleMemory.cover.title
        let selected = tool.flatMap { toolButtons[$0] }
        for button in Set(toolButtons.values) { button.isSelected = button === selected }
        // 第一次刷新时直接放好，不播动画
        let animated = selectionPlaced
        selection.move(to: selected?.frame, animated: animated)
        selectionPlaced = true
        if let longCapture = actionButtons[.longCapture] {
            longCapture.isEnabled = canLongCapture
            longCapture.toolTip = canLongCapture ? "长截图：滚动页面，截取超出屏幕的内容"
                                                 : "长截图要在画标注之前开始"
        }
        actionButtons[.undo]?.isEnabled = canUndo
        actionButtons[.redo]?.isEnabled = canRedo
        currentColor = style.color
        let propertyTool = tool ?? selectionTool

        // 第二行布局：颜色 + 任意颜色（需要时）| 粗细 | 不透明度（需要时）
        // 马赛克 / 模糊没有颜色，也不能调不透明度（变淡会露出被遮住的内容）
        let showColors = propertyTool?.usesColor ?? false
        var x = Self.padding + 4
        for swatch in colorButtons {
            swatch.isHidden = !showColors
            swatch.isSelected = swatch.color.isSameColor(as: style.color)
            if showColors {
                swatch.frame = CGRect(x: x, y: Self.padding, width: 28, height: Self.buttonSize.height)
                x += 28 + Self.spacing
            }
        }
        customColorButton.isHidden = !showColors
        customColorButton.customColor = colorButtons.contains { $0.isSelected } ? nil : style.color
        if showColors {
            customColorButton.frame = CGRect(x: x, y: Self.padding, width: 28, height: Self.buttonSize.height)
            x += 28 + Self.spacing
        } else {
            if isShowingColorPicker { closePopover() }
        }
        let color: NSView = colorButtons.first { $0.isSelected } ?? customColorButton
        colorSelection.move(to: showColors ? color.frame.insetBy(dx: 0, dy: (color.frame.height - color.frame.width) / 2) : nil, animated: animated)
        propertySeparator.isHidden = !showColors
        if showColors {
            propertySeparator.frame = CGRect(x: x + 4, y: Self.padding + 8, width: 1.5, height: Self.buttonSize.height - 16)
            x += 13
        }
        if let propertyTool {
            sizeSlider.configure(title: propertyTool.sizeTitle, range: propertyTool.sizeRange)
            sizeSlider.value = style.size
        }
        sizeSlider.frame = CGRect(x: x, y: Self.padding, width: SizeSlider.width, height: Self.buttonSize.height)
        x += SizeSlider.width + Self.spacing
        // 矩形、椭圆：实心开关；文字：底色开关
        let showsFill = propertyTool?.supportsFill ?? false
        fillButton.isHidden = !showsFill
        if let propertyTool, showsFill {
            fillButton.setSymbol(propertyTool == .ellipse ? "circle.fill" : propertyTool == .text ? "a.square.fill" : "rectangle.fill")
            fillButton.toolTip = propertyTool.fillTitle
            fillButton.isSelected = style.filled
            fillButton.frame = CGRect(origin: CGPoint(x: x, y: Self.padding), size: Self.buttonSize)
            x += Self.buttonSize.width + Self.spacing
        }
        opacitySeparator.isHidden = !showColors
        opacitySlider.isHidden = !showColors
        if showColors {
            opacitySeparator.frame = CGRect(x: x + 4, y: Self.padding + 8, width: 1.5, height: Self.buttonSize.height - 16)
            x += 13
            opacitySlider.value = style.opacity
            opacitySlider.frame = CGRect(x: x, y: Self.padding, width: OpacitySlider.width, height: Self.buttonSize.height)
            x += OpacitySlider.width + Self.spacing
        }
        propertyBar.frame.size = CGSize(width: x - Self.spacing + Self.padding + 4, height: GlassPanel.barHeight)
        propertyBar.isHidden = propertyTool == nil
        layoutBars()
    }

    #if DEBUG
    func debugToggleColorPicker() { toggleColorPicker() }
    func debugTapCover() { coverButton.action?() }
    func debugToggleCoverMenu() { toggleCoverMenu() }
    var debugOpacitySlider: OpacitySlider { opacitySlider }
    var debugSizeSlider: SizeSlider { sizeSlider }
    var debugFillButton: ToolbarButton { fillButton }
    var debugCustomColorButton: CustomColorButton { customColorButton }
    var debugPropertyBarVisible: Bool { !propertyBar.isHidden }
    var debugShowsOpacity: Bool { !opacitySlider.isHidden }
    #endif

    /// 两行右对齐：主栏在上，属性栏在下
    private func layoutBars() {
        let width = max(mainBar.frame.width, propertyBar.isHidden ? 0 : propertyBar.frame.width)
        let propertyHeight = propertyBar.isHidden ? 0 : propertyBar.frame.height + GlassPanel.gap
        let height = mainBar.frame.height + propertyHeight
        setFrameSize(CGSize(width: width, height: height))
        mainBar.setFrameOrigin(CGPoint(x: width - mainBar.frame.width, y: height - mainBar.frame.height))
        propertyBar.setFrameOrigin(CGPoint(x: width - propertyBar.frame.width, y: 0))
    }
}

// MARK: - 属性栏按钮

extension NSColor {
    /// 按 sRGB 的 8 位分量比较（调色盘、颜色代码得到的颜色与预设颜色比较时用）
    func isSameColor(as other: NSColor) -> Bool { ColorCode.hex(self) == ColorCode.hex(other) }
}

/// 任意颜色按钮：彩虹色的圆环；当前颜色不是预设颜色时，圆环中间显示这个颜色并标为选中
final class CustomColorButton: PanelControl {
    var customColor: NSColor? { didSet { needsDisplay = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        toolTip = "任意颜色：调色盘，或输入 / 粘贴颜色代码"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func updateAppearance() { needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        let diameter: CGFloat = isHovered && customColor == nil ? 19 : 18
        let circle = CGRect(x: bounds.midX - diameter / 2, y: bounds.midY - diameter / 2, width: diameter, height: diameter)
        // 彩虹圆环：分段画 36 段圆弧
        let center = CGPoint(x: circle.midX, y: circle.midY)
        let radius = diameter / 2 - 2.25
        for i in 0..<36 {
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: radius, startAngle: CGFloat(i) * 10 + 90, endAngle: CGFloat(i + 1) * 10 + 90.6)
            arc.lineWidth = 4.5
            NSColor(hue: CGFloat(i) / 36, saturation: 0.85, brightness: 1, alpha: 1).setStroke()
            arc.stroke()
        }
        let inner = circle.insetBy(dx: 4.5, dy: 4.5)
        (customColor ?? NSColor.white).setFill()
        NSBezierPath(ovalIn: inner).fill()
        if customColor == nil {
            // 中间一个小加号
            let plus = NSBezierPath()
            plus.move(to: CGPoint(x: center.x - 2.5, y: center.y))
            plus.line(to: CGPoint(x: center.x + 2.5, y: center.y))
            plus.move(to: CGPoint(x: center.x, y: center.y - 2.5))
            plus.line(to: CGPoint(x: center.x, y: center.y + 2.5))
            plus.lineWidth = 1.5
            plus.lineCapStyle = .round
            NSColor(white: 0.35, alpha: 1).setStroke()
            plus.stroke()
        }
    }
}

/// 颜色圆点：白色描边的小圆，选中时后面垫着一颗玻璃（SlidingSelection）
final class SwatchButton: PanelControl {
    let color: NSColor
    var isSelected = false { didSet { needsDisplay = true } }

    init(color: NSColor) {
        self.color = color
        super.init(frame: .zero)
        toolTip = "颜色"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func updateAppearance() { needsDisplay = true }

    override func accessibilityLabel() -> String? { color.accessibilityName }
    override func isAccessibilitySelected() -> Bool { isSelected }

    override func draw(_ dirtyRect: NSRect) {
        let diameter: CGFloat = isHovered && !isSelected ? 19 : 18
        let circle = CGRect(x: bounds.midX - diameter / 2, y: bounds.midY - diameter / 2, width: diameter, height: diameter)
        // 柔和的小投影，让圆点「浮」在玻璃上
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
        shadow.shadowBlurRadius = 2
        shadow.shadowOffset = CGSize(width: 0, height: -1)
        shadow.set()
        color.setFill()
        NSBezierPath(ovalIn: circle).fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.white.withAlphaComponent(0.9).setStroke()
        let edge = NSBezierPath(ovalIn: circle.insetBy(dx: 0.75, dy: 0.75))
        edge.lineWidth = 1.5
        edge.stroke()
    }
}

