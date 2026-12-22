import AppKit

/// 玻璃样子的小标签（见 GlassStyle）：选区尺寸、钉图的缩放比例和透明度、缩略图上的时长和状态。
/// 用 NSTextField 绘制文字（按屏幕倍数渲染，清晰锐利）。
final class PillLabel: NSView {
    private let panel: GlassPanel
    private let field = NSTextField(labelWithString: "")
    private let padding: NSSize

    /// - Parameter blending: 截图界面 .withinWindow（虚化冻结画面），录屏界面 .behindWindow（虚化实时屏幕）
    init(padding: NSSize, blending: NSVisualEffectView.BlendingMode = .withinWindow) {
        self.padding = padding
        panel = GlassPanel(blending: blending)
        super.init(frame: .zero)
        addSubview(panel)
        field.isBezeled = false
        field.drawsBackground = false
        field.isEditable = false
        field.isSelectable = false
        field.lineBreakMode = .byClipping
        addSubview(field)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 圆润的等宽数字、白色
    func setText(_ text: String) {
        setText(NSAttributedString(string: text, attributes: [
            .font: roundedFont(ofSize: 12, weight: .semibold, monospacedDigits: true),
            .foregroundColor: Palette.ink,
        ]))
    }

    /// 设置文字并按文字大小调整自身尺寸
    func setText(_ text: NSAttributedString) {
        field.attributedStringValue = text
        let textSize = field.fittingSize
        let size = NSSize(width: ceil(textSize.width + padding.width * 2),
                          height: ceil(textSize.height + padding.height * 2))
        setFrameSize(size)
        panel.frame = bounds
        field.frame = NSRect(x: padding.width, y: padding.height, width: ceil(textSize.width), height: ceil(textSize.height))
    }

    /// 不拦截鼠标：标签下面的区域照样可以拖选
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    #if DEBUG
    var debugText: String { field.stringValue }
    #endif
}
