import AppKit

/// 编辑窗口里放画布的滚动视图：按住 ⌥ 滚动以鼠标为中心缩放（双指捏合也可以），放大后普通滚动移动查看位置。
/// 最小是整张图都看得见（长截图打开时只显示一部分，可以缩小到看全）
final class EditorZoomView: NSScrollView {
    /// 用户手动缩放了（⌥ + 滚动、双指捏合、⌘= / ⌘- / ⌘0）：显示比例提示
    var onZoom: (() -> Void)?
    /// 显示比例变了（包括跟着窗口大小自动缩放）：控制点大小、光标区域要重新算
    var onScaleChange: (() -> Void)?

    /// 跟着窗口大小自动缩放时按什么适配：整张放得下、按宽度（竖着长的长截图）、按高度（横着长的长截图）
    enum FitAxis { case all, width, height }
    var fitAxis = FitAxis.all
    /// 自动缩放最多放大到多少（原图 100%）
    var maxFitMagnification: CGFloat = 1
    /// 还没手动缩放过：窗口变大变小时图片跟着缩放（和「预览」一样）；手动缩放后保持用户的比例，⌘0 恢复
    private(set) var followsWindowSize = true

    /// 适配比例：「桌面」（图片 + 四周边距，放大倍数 1 时的大小）放进 clip 需要的放大倍数
    static func fitMagnification(desk: CGSize, clip: CGSize, axis: FitAxis) -> CGFloat {
        guard desk.width > 0, desk.height > 0 else { return 1 }
        switch axis {
        case .all: return min(clip.width / desk.width, clip.height / desk.height)
        case .width: return clip.width / desk.width
        case .height: return clip.height / desk.height
        }
    }

    /// 图片下面的「桌面」：中性的深灰，不影响看图片的颜色
    static let deskColor = NSColor(srgbRed: 0.93, green: 0.93, blue: 0.94, alpha: 1)

    /// - Parameter canvas: 图片画布；外面包一层四周留边距的「桌面」，缩小到比窗口还小时居中
    init(frame: CGRect, canvas: NSView, maxMagnification: CGFloat) {
        super.init(frame: frame)
        contentView = CenteringClipView()
        documentView = EditorDesk(canvas: canvas, margin: AnnotationEditorWindowController.margin)
        drawsBackground = true
        backgroundColor = Self.deskColor
        contentView.drawsBackground = true
        contentView.backgroundColor = Self.deskColor
        // 长截图一直显示滚动条（竖着长的在右边、横着长的在下面），圆角滑块；用不着的见 updateScrollers
        verticalScroller = DeskScroller()
        horizontalScroller = DeskScroller()
        autohidesScrollers = true
        scrollerStyle = .legacy
        allowsMagnification = true
        self.maxMagnification = maxMagnification
        updateMinimum()
        NotificationCenter.default.addObserver(self, selector: #selector(liveMagnifyEnded),
                                               name: NSScrollView.didEndLiveMagnifyNotification, object: self)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 窗口大小变了：没手动缩放过就跟着缩放；图片比窗口小时保持居中。
    /// 看到的最上面一行不动（画布的原点在左下角，系统保持的是最下面一行）：长截图拉矮窗口时还停在原来的地方
    override func setFrameSize(_ newSize: NSSize) {
        let top = contentView.bounds.maxY
        super.setFrameSize(newSize)
        updateMinimum()
        fitToWindowIfFollowing()
        scroll(to: CGPoint(x: contentView.bounds.minX, y: top - contentView.bounds.height))
    }

    /// 整张图（连同四周边距）都看得见的放大倍数。这时没有滚动条，按整个滚动视图算
    private var wholeMagnification: CGFloat {
        Self.fitMagnification(desk: documentView?.frame.size ?? .zero, clip: frame.size, axis: .all)
    }

    override func reflectScrolledClipView(_ clip: NSClipView) {
        updateScrollers()
        super.reflectScrolledClipView(clip)
    }

    /// 整张都看得见、或者跟着窗口按宽度（高度）适配时，用不着的滚动条直接拿掉。
    /// 只靠系统的自动隐藏不行：滚动条自己占的那一条会让系统一直以为放不下，图片的一条边就被盖住了
    private func updateScrollers() {
        let whole = magnification < wholeMagnification + 0.0001
        let vertical = !whole && !(followsWindowSize && fitAxis == .height)
        let horizontal = !whole && !(followsWindowSize && fitAxis == .width)
        if hasVerticalScroller != vertical { hasVerticalScroller = vertical }
        if hasHorizontalScroller != horizontal { hasHorizontalScroller = horizontal }
    }

    /// 最小能缩到看见整张图，不比打开时的大小更大；窗口拉小了，它也跟着变小
    private func updateMinimum() {
        let whole = min(1, wholeMagnification)
        minMagnification = followsWindowSize ? whole : min(whole, magnification)
    }

    private func fitToWindowIfFollowing() {
        guard followsWindowSize, let desk = documentView else { return }
        let fit = fitAxis == .all ? wholeMagnification
            : Self.fitMagnification(desk: desk.frame.size, clip: contentView.frame.size, axis: fitAxis)
        let target = min(max(fit, minMagnification), min(maxFitMagnification, maxMagnification))
        guard abs(target - magnification) > 0.0001 else { return }
        let visible = contentView.documentVisibleRect
        setMagnification(target, centeredAt: CGPoint(x: visible.midX, y: visible.midY))
        onScaleChange?()
    }

    /// 滚到这里；图片比窗口小的方向放在正中间（系统的 scroll(to:) 不会，要先约束一次）
    private func scroll(to origin: CGPoint) {
        let wanted = CGRect(origin: origin, size: contentView.bounds.size)
        contentView.scroll(to: contentView.constrainBoundsRect(wanted).origin)
        reflectScrolledClipView(contentView)
    }

    /// 系统「显示滚动条」的设置变了也保持常显的滚动条
    override var scrollerStyle: NSScroller.Style {
        get { .legacy }
        set { super.scrollerStyle = .legacy }
    }

    override func scrollWheel(with event: NSEvent) {
        guard event.modifierFlags.contains(.option) else {
            super.scrollWheel(with: event)
            return
        }
        guard let canvas = documentView, event.scrollingDeltaY != 0 else { return }
        // 手指离开后的惯性滚动不缩放：手停下就停
        guard event.momentumPhase.isEmpty else { return }
        let factor = Self.zoomFactor(deltaY: event.scrollingDeltaY, precise: event.hasPreciseScrollingDeltas)
        let anchor = canvas.convert(event.locationInWindow, from: nil)
        followsWindowSize = false
        setMagnification(min(max(magnification * factor, minMagnification), maxMagnification), centeredAt: anchor)
        onScaleChange?()
        onZoom?()
    }

    /// ⌥ + 滚动一次的缩放倍数：往上滚放大、往下滚缩小。
    /// - 鼠标滚轮：每格固定 15%（系统的滚轮加速会让一格报好几行，不按行数算）
    /// - 触控板：按滑动的距离，每 100 点约 35%；一次滑动会来几十个事件，每个最多改变 10%
    static func zoomFactor(deltaY: CGFloat, precise: Bool) -> CGFloat {
        guard precise else { return deltaY > 0 ? 1.15 : 1 / 1.15 }
        return min(max(exp(deltaY * 0.003), 1 / 1.1), 1.1)
    }

    /// 以可见区域中心缩放（⌘= / ⌘-）
    func zoom(by factor: CGFloat) {
        let visible = contentView.documentVisibleRect
        let center = CGPoint(x: visible.midX, y: visible.midY)
        followsWindowSize = false
        setMagnification(min(max(magnification * factor, minMagnification), maxMagnification), centeredAt: center)
        onScaleChange?()
        onZoom?()
    }

    /// 回到适配窗口的大小，之后重新跟着窗口缩放（⌘0）
    func zoomToFit() {
        followsWindowSize = true
        magnification = 1
        fitToWindowIfFollowing()
        scrollToStart()
        onScaleChange?()
        onZoom?()
    }

    /// 回到图的开头（左上角）：画布的坐标原点在左下角，要滚到最上面
    func scrollToStart() {
        guard let desk = documentView else { return }
        scroll(to: CGPoint(x: 0, y: desk.frame.height - contentView.bounds.height))
    }

    /// 双指捏合结束
    @objc private func liveMagnifyEnded() {
        followsWindowSize = false
        onScaleChange?()
        onZoom?()
    }
}

/// 编辑窗口里的画布：边界（bounds）是原图的点尺寸，外框（frame）是显示尺寸，
/// 由 AppKit 负责缩放显示和换算鼠标坐标，标注和文字输入框都直接使用原图坐标。
final class EditorCanvasView: NSView {
    weak var editor: AnnotationEditorWindowController?
    private let imageLayer = CALayer()
    private weak var annotationLayer: CALayer?

    init(image: CGImage, imageSize: CGSize, displaySize: CGSize, scale: CGFloat) {
        super.init(frame: CGRect(origin: .zero, size: displaySize))
        setBoundsSize(imageSize)
        wantsLayer = true
        // 不铺底色：切了圆角的截图四角透明，透出下面编辑界面的背景（铺黑色的话四角是黑的）
        layer?.backgroundColor = nil
        imageLayer.frame = CGRect(origin: .zero, size: imageSize)
        imageLayer.contents = image
        imageLayer.contentsScale = scale
        imageLayer.contentsGravity = .resize
        imageLayer.minificationFilter = .trilinear
        layer?.addSublayer(imageLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func installAnnotationLayer(_ annotationLayer: CALayer) {
        self.annotationLayer = annotationLayer
        layer?.addSublayer(annotationLayer)
        fitAnnotationLayer()
        guard let clip = enclosingScrollView?.contentView else { return }
        clip.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(fitAnnotationLayer), name: NSView.boundsDidChangeNotification, object: clip)
    }

    /// 标注层只盖住看得见的那一块，按屏幕上的像素画：图片缩小、放大着看时，线和字还是清楚的
    /// （按原图的像素画再整层缩放就糊了）；很长的长截图也只占一屏的内存
    @objc private func fitAnnotationLayer() {
        guard let annotationLayer, let window else { return }
        let visible = window.convertToBacking(convert(visibleRect, to: nil)).integral
        let area = convert(window.convertFromBacking(visible), from: nil)
        guard area.width > 0, area.height > 0 else { return }
        let density = visible.width / area.width
        guard annotationLayer.bounds != area || annotationLayer.contentsScale != density else { return }
        annotationLayer.contentsScale = density
        annotationLayer.bounds = area
        annotationLayer.position = CGPoint(x: area.midX, y: area.midY)
        annotationLayer.setNeedsDisplay()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        fitAnnotationLayer()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        fitAnnotationLayer()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 窗口边缘这一圈系统要显示调整窗口大小的箭头：画布的光标不能盖住它
    private static let windowEdgeMargin: CGFloat = 6

    private func isNearWindowEdge(_ event: NSEvent) -> Bool {
        guard let window else { return false }
        let p = event.locationInWindow, size = window.frame.size, m = Self.windowEdgeMargin
        return p.x < m || p.y < m || p.x > size.width - m || p.y > size.height - m
    }

    override func resetCursorRects() {
        guard let editor, let window else { return }
        // 只在可见部分、并让出窗口边缘那一圈
        let inner = CGRect(origin: .zero, size: window.frame.size).insetBy(dx: Self.windowEdgeMargin, dy: Self.windowEdgeMargin)
        let rect = visibleRect.intersection(convert(inner, from: nil))
        if !rect.isEmpty { addCursorRect(rect, cursor: editor.canvasCursor) }
    }

    /// 跟踪鼠标移动，悬停在标注上时换成四向移动光标
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        guard !isNearWindowEdge(event) else { return }
        editor?.canvasCursor(at: point(event)).set()
    }

    private func point(_ event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)   // 已经换算成原图坐标（bounds）
    }

    override func mouseDown(with event: NSEvent) { editor?.canvasMouseDown(at: point(event), clicks: event.clickCount) }
    override func mouseDragged(with event: NSEvent) {
        editor?.canvasMouseDragged(to: point(event))
        editor?.canvasCursor(at: point(event)).set()
    }
    override func mouseUp(with event: NSEvent) {
        editor?.canvasMouseUp(at: point(event))
        editor?.canvasCursor(at: point(event)).set()
    }
}

/// 编辑窗口的「桌面」：图片画布放在中间，四周留一圈和窗口同色的边距（整个界面一个颜色，不画投影）。
/// 边距里点不到画布，所以标注只能从图片里开始画。
final class EditorDesk: NSView {
    init(canvas: NSView, margin: CGFloat) {
        super.init(frame: CGRect(x: 0, y: 0, width: canvas.frame.width + margin * 2, height: canvas.frame.height + margin * 2))
        canvas.setFrameOrigin(CGPoint(x: margin, y: margin))
        addSubview(canvas)
        canvas.layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { false }
}

/// 缩小到比窗口还小时，把图片放在中间（系统默认贴在左下角）
final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let document = documentView else { return rect }
        let frame = document.frame
        if frame.width < rect.width { rect.origin.x = (frame.width - rect.width) / 2 }
        if frame.height < rect.height { rect.origin.y = (frame.height - rect.height) / 2 }
        return rect
    }
}

/// 滚动条：没有轨道，只有一根圆角滑块（鼠标放上去更明显）
final class DeskScroller: NSScroller {
    private var hovering = false { didSet { needsDisplay = true } }

    override class var isCompatibleWithOverlayScrollers: Bool { false }
    /// 轨道透明，露出下面的桌面
    override var isOpaque: Bool { false }
    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}

    override func draw(_ dirtyRect: NSRect) {
        // 轨道涂成桌面色，只留滑块
        EditorZoomView.deskColor.setFill()
        dirtyRect.fill()
        drawKnob()
    }

    override func drawKnob() {
        let knob = rect(for: .knob)
        guard !knob.isEmpty else { return }
        let vertical = bounds.height > bounds.width
        let thickness: CGFloat = hovering ? 9 : 7
        let rect = vertical
            ? CGRect(x: knob.midX - thickness / 2, y: knob.minY + 3, width: thickness, height: knob.height - 6)
            : CGRect(x: knob.minX + 3, y: knob.midY - thickness / 2, width: knob.width - 6, height: thickness)
        NSColor(white: 0, alpha: hovering ? 0.45 : 0.25).setFill()
        NSBezierPath(roundedRect: rect, xRadius: thickness / 2, yRadius: thickness / 2).fill()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
}

/// 编辑窗口的底：纯色的「桌面」，工具栏的玻璃后面就是它
final class EditorBackdrop: NSView, GlassBackdrop {
    var glassColorSpace: CGColorSpace { CGColorSpace(name: CGColorSpace.sRGB)! }

    func drawGlassBackdrop(_ rect: CGRect, in context: CGContext) {
        context.setFillColor(EditorZoomView.deskColor.cgColor)
        context.fill(rect)
    }
}
