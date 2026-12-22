import AppKit

// 截图工具栏、录屏条、下拉菜单、缩略图共用的样子：系统的液态玻璃，只有深色一种，不跟着系统变浅。
// - 一组按钮一块胶囊形的玻璃，组和组之间空开，不画分隔线
// - 图标和文字是白色；选中的是一块暗的圆角方块 + 杏色图标，换选中项时滑过去，不回弹
// - 只有「完成」（杏色）、「开始录制」「停止」（珊瑚红）带颜色

// MARK: - 配色

/// 全部颜色。设置窗口、翻译窗口（SwiftUI）里的同名颜色也取自这里（见 SettingsPane.swift 的 Color 扩展）
enum Palette {
    /// 杏色：「完成」、选区、拉条、开着的开关
    static let accent = NSColor(srgbRed: 0.96, green: 0.58, blue: 0.36, alpha: 1)
    /// 亮一点的杏色：深色玻璃上选中的图标和文字
    static let accentInk = NSColor(srgbRed: 1, green: 0.70, blue: 0.48, alpha: 1)
    /// 深一点的杏色：自绘光标的细边，浅色背景上也有清楚的轮廓
    static let accentEdge = NSColor(srgbRed: 0.80, green: 0.42, blue: 0.22, alpha: 1)
    /// 浅杏色和它的细边：调整大小光标里朝里的那个小三角
    static let accentPale = NSColor(srgbRed: 0.99, green: 0.84, blue: 0.73, alpha: 1)
    static let accentPaleEdge = NSColor(srgbRed: 0.90, green: 0.66, blue: 0.52, alpha: 1)
    /// 可可色：移动光标的圆心
    static let deepInk = NSColor(srgbRed: 0.33, green: 0.24, blue: 0.18, alpha: 1)
    /// 珊瑚红：「开始录制」「停止」、录屏的选区
    static let hot = NSColor(srgbRed: 0.93, green: 0.37, blue: 0.30, alpha: 1)

    /// 垫在玻璃下面的暗色：后面是一张白纸时，白色的图标和文字也看得清
    static let glass = NSColor(white: 0, alpha: 0.6)
    /// 图标和文字
    static let ink = NSColor(white: 1, alpha: 0.92)
    static let secondaryInk = NSColor(white: 1, alpha: 0.6)
    static let disabledInk = NSColor(white: 1, alpha: 0.28)
    /// 选中的圆角方块：比玻璃再暗一块，加一圈细亮边。不用淡白色的块：后面是白纸时杏色的图标看不清
    static let selection = NSColor(white: 0, alpha: 0.3)
    static let selectionEdge = NSColor(white: 1, alpha: 0.16)
    /// 鼠标悬停、按下的底色
    static let hover = NSColor(white: 1, alpha: 0.12)
    static let pressed = NSColor(white: 1, alpha: 0.22)
    /// 分隔线、拉条的轨道
    static let separator = NSColor(white: 1, alpha: 0.18)
}

/// 圆润的字体（数字、字母用 SF Rounded；中文自动回落到苹方）
/// - Parameter monospacedDigits: 数字等宽（坐标、尺寸这类不断变化的数字不会左右跳动）
func roundedFont(ofSize size: CGFloat, weight: NSFont.Weight, monospacedDigits: Bool = false) -> NSFont {
    let base = monospacedDigits ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
                                : NSFont.systemFont(ofSize: size, weight: weight)
    guard let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
    return NSFont(descriptor: descriptor, size: size) ?? base
}

extension NSAppearance {
    /// Velos 的窗口都用这个：只有深色一种，不跟随系统
    static let velos = NSAppearance(named: .darkAqua)
}

// MARK: - 玻璃

/// 一块玻璃：下面垫一层颜色，上面是系统的液态玻璃。只是底，不接收鼠标，控件盖在它上面。
/// macOS 26 以前没有液态玻璃，用深色的毛玻璃代替。
final class GlassPlate: NSView {
    private let base = NSView()
    private let glass: NSView
    var color: NSColor { didSet { applyColor() } }
    /// nil 表示胶囊形（圆角 = 高度的一半）
    private let cornerRadius: CGFloat?

    /// - Parameter blending: 只有毛玻璃用得到，截图界面用 .withinWindow（虚化下面冻结的画面），
    ///   录屏界面用 .behindWindow（虚化后面实时的屏幕）；液态玻璃自己会取后面的画面
    init(color: NSColor = Palette.glass, cornerRadius: CGFloat? = nil, blending: NSVisualEffectView.BlendingMode) {
        self.color = color
        self.cornerRadius = cornerRadius
        base.wantsLayer = true
        base.layer?.cornerCurve = .continuous
        if #available(macOS 26, *) {
            glass = NSGlassEffectView()
        } else {
            let effect = NSVisualEffectView()
            effect.material = .hudWindow
            effect.blendingMode = blending
            effect.state = .active   // 窗口不是焦点时也保持通透
            effect.wantsLayer = true
            effect.layer?.masksToBounds = true
            effect.layer?.cornerCurve = .continuous
            effect.layer?.borderWidth = 0.5
            effect.layer?.borderColor = Palette.separator.cgColor
            glass = effect
        }
        super.init(frame: .zero)
        appearance = .velos
        // 液态玻璃盖在颜色上面；毛玻璃会把颜色糊掉，要放在颜色下面
        for view in glass is NSVisualEffectView ? [glass, base] : [base, glass] { addSubview(view) }
        applyColor()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyColor()
    }

    /// 「完成」这样带颜色的，玻璃自己也染一遍，不然隔着玻璃发闷；半透明的暗色只垫在下面，玻璃保持通透。
    /// 录屏条、长截图条所在的窗口从来不是当前窗口，系统会把染的颜色褪成灰粉色，也只垫颜色
    private func applyColor() {
        base.layer?.backgroundColor = color.cgColor
        if #available(macOS 26, *), let glass = glass as? NSGlassEffectView {
            glass.tintColor = color.alphaComponent == 1 && window?.canBecomeKey == true ? color : nil
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        let radius = cornerRadius ?? bounds.height / 2
        base.frame = bounds
        base.layer?.cornerRadius = radius
        glass.frame = bounds
        if #available(macOS 26, *), let glass = glass as? NSGlassEffectView {
            glass.cornerRadius = radius
        } else {
            glass.layer?.cornerRadius = radius
        }
    }
}

/// 玻璃面板：控件直接加为它的子视图。
/// 工具栏从左往右一组一组地加（addGroup、addButton），一组按钮一块玻璃，中间空开
final class GlassPanel: NSView {
    /// 一排按钮的高度，和按钮、间距
    static let barHeight: CGFloat = 42
    static let controlHeight: CGFloat = 32
    static let padding: CGFloat = (barHeight - controlHeight) / 2
    static let spacing: CGFloat = 2
    /// 组和组之间、上下两排之间空多少
    static let gap: CGFloat = 8

    private let blending: NSVisualEffectView.BlendingMode
    private let cornerRadius: CGFloat?
    private var plates: [GlassPlate] = []
    /// 玻璃分成哪几块；空着就是整个面板一块
    var pieces: [CGRect] = [] { didSet { needsLayout = true } }

    /// - Parameter cornerRadius: nil 表示胶囊形（圆角 = 高度的一半）
    init(cornerRadius: CGFloat? = nil, blending: NSVisualEffectView.BlendingMode) {
        self.cornerRadius = cornerRadius
        self.blending = blending
        super.init(frame: .zero)
        wantsLayer = true
        appearance = .velos   // 面板里的输入框、文字也用深色的
        layer?.masksToBounds = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        let frames = pieces.isEmpty ? [bounds] : pieces
        while plates.count < frames.count {
            let plate = GlassPlate(cornerRadius: cornerRadius, blending: blending)
            addSubview(plate, positioned: .below, relativeTo: nil)
            plates.append(plate)
        }
        for (plate, frame) in zip(plates, frames) { plate.frame = frame }
    }

    /// 在右边加一组控件：一块玻璃
    func addGroup(_ controls: [(view: NSView, width: CGFloat)]) {
        let start = nextX
        var x = start + Self.padding
        for (view, width) in controls {
            view.frame = CGRect(x: x, y: Self.padding, width: width, height: Self.controlHeight)
            addSubview(view)
            x += width + Self.spacing
        }
        let end = x - Self.spacing + Self.padding
        pieces.append(CGRect(x: start, y: 0, width: end - start, height: Self.barHeight))
        setFrameSize(CGSize(width: end, height: Self.barHeight))
    }

    /// 在右边加一个带颜色的按钮：它自己就是一块玻璃
    func addButton(_ button: PillButton) {
        button.frame = CGRect(x: nextX, y: 0, width: button.fittingWidth, height: Self.barHeight)
        addSubview(button)
        setFrameSize(CGSize(width: button.frame.maxX, height: Self.barHeight))
    }

    private var nextX: CGFloat { frame.width == 0 ? 0 : frame.width + Self.gap }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 面板上没有控件的地方也吞掉点击（不要穿透到下面的遮罩，否则会误触框选）
    override func mouseDown(with event: NSEvent) {}
}

/// 面板里的细分隔线
final class PanelSeparator: NSView {
    override func draw(_ dirtyRect: NSRect) {
        Palette.separator.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.width / 2, yRadius: bounds.width / 2).fill()
    }
}

/// 不接收鼠标、只按闭包画东西的透明层（盖在玻璃上面写字）
final class OverlayDrawing: NSView {
    var drawing: (() -> Void)?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) { drawing?() }
}
