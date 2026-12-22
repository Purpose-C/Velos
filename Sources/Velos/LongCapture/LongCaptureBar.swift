import AppKit

// MARK: - 控制条

/// 一组一块玻璃：[自动滚动] [拼好的长度] [取消] [完成]。编辑、钉图、保存完成后的图上都有，这里不重复放
@MainActor
final class LongCaptureBar: ScreenPanel {
    var onAutoScroll: (() -> Void)?
    var onCancel: (() -> Void)?
    var onDone: (() -> Void)?

    private let bar = GlassPanel(blending: .behindWindow)
    private let autoButton = PillButton(title: "自动滚动", symbol: "play.fill", color: Palette.hot,
                                        help: "自动滚动：匀速、慢慢往下滚（鼠标放在选区里），再点一次停止")
    private let lengthLabel = NSTextField(labelWithString: "")
    private let cancelButton = ToolbarButton(symbol: "xmark", help: "取消长截图（Esc）")
    private let doneButton = PillButton(title: "完成", symbol: "checkmark", color: Palette.accent,
                                        help: "完成：复制到剪贴板、显示缩略图")
    private static let inset: CGFloat = 40   // 给投影留出空间

    init() {
        super.init()
        let root = NSView()
        contentView = root
        root.addSubview(bar)
        lengthLabel.alignment = .center
        lengthLabel.font = roundedFont(ofSize: 12, weight: .medium, monospacedDigits: true)
        lengthLabel.textColor = Palette.ink
        autoButton.action = { [weak self] in self?.onAutoScroll?() }
        cancelButton.action = { [weak self] in self?.onCancel?() }
        doneButton.action = { [weak self] in self?.onDone?() }
        for view in [autoButton, lengthLabel, cancelButton, doneButton] as [NSView] { bar.addSubview(view) }
        setLength(0)
    }

    /// 显示拼好的长度：「已拼接 2400 像素」
    func setLength(_ pixels: Int) {
        lengthLabel.stringValue = pixels == 0 ? "等待滚动…" : "已拼接 \(pixels) 像素"
        relayout()
    }

    /// 自动滚动的按钮：没在滚时是「自动滚动」，在滚时是「停止」
    func setAutoScrolling(_ on: Bool) {
        autoButton.title = on ? "停止" : "自动滚动"
        autoButton.symbol = on ? "stop.fill" : "play.fill"
        autoButton.color = on ? Palette.hot.blended(withFraction: 0.25, of: .black) ?? Palette.hot : Palette.hot
        autoButton.toolTip = on ? "停止自动滚动" : "自动滚动：匀速、慢慢往下滚（鼠标放在选区里），再点一次停止"
        relayout()
    }

    /// 正在生成结果：按钮不能再点
    func setBusy() {
        for control in [autoButton, cancelButton, doneButton] as [PanelControl] { control.isEnabled = false }
        lengthLabel.stringValue = "正在生成…"
        relayout()
    }

    private func relayout() {
        let h = GlassPanel.barHeight, gap = GlassPanel.gap
        autoButton.frame = CGRect(x: 0, y: 0, width: max(autoButton.fittingWidth, 104), height: h)
        let start = autoButton.frame.maxX + gap
        let labelSize = lengthLabel.fittingSize, labelWidth = max(ceil(labelSize.width), 118)
        lengthLabel.frame = CGRect(x: start + 16, y: ((h - labelSize.height) / 2).rounded(), width: labelWidth, height: labelSize.height)
        let length = CGRect(x: start, y: 0, width: labelWidth + 32, height: h)
        let cancel = CGRect(x: length.maxX + gap, y: 0, width: h, height: h)
        cancelButton.frame = cancel.insetBy(dx: GlassPanel.padding, dy: GlassPanel.padding)
        bar.pieces = [length, cancel]
        doneButton.frame = CGRect(x: cancel.maxX + gap, y: 0, width: doneButton.fittingWidth, height: h)
        let width = doneButton.frame.maxX
        let inset = Self.inset
        bar.frame = CGRect(x: inset, y: inset, width: width, height: h)
        let origin = frame.origin
        setFrame(CGRect(x: origin.x, y: origin.y, width: width + inset * 2, height: h + inset * 2), display: true)
    }

    /// 控制条本身（不含给投影留的边距）在屏幕上的位置和大小
    var barFrame: CGRect { frame.insetBy(dx: Self.inset, dy: Self.inset) }

    /// 把控制条本身的左下角放到 origin
    func place(at origin: CGPoint) {
        setFrameOrigin(CGPoint(x: origin.x - Self.inset, y: origin.y - Self.inset))
    }

    #if DEBUG
    var debugButtonCount: Int { bar.subviews.filter { $0 is PanelControl }.count }
    var debugAutoScrollTitle: String { autoButton.title }
    var debugLengthText: String { lengthLabel.stringValue }
    #endif
}
