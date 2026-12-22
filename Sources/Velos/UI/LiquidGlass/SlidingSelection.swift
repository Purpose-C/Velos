import AppKit
import Metal

/// 标出选中项的滑块（工具栏、分段选择、开关共用，动作和数值来自 Liquid Glass UI 的 glass-lens.tsx）：
/// 停着时是一块平的；换选中项时鼓成一块透明的玻璃滑过去，经过的图标、文字被它放大弯折，到了再变平。
/// 弹簧用临界阻尼：不回弹。从无到有、从有到无时淡入淡出
final class SlidingSelection: NSView {
    static let cornerRadius: CGFloat = 9

    struct Style {
        var fill = Palette.selection
        var edge: NSColor? = Palette.selectionEdge
        /// nil 表示胶囊形
        var cornerRadius: CGFloat? = SlidingSelection.cornerRadius
        /// 鼓起来时比平时宽、高多少
        var swell = CGSize(width: 0.12, height: 0.35)
        /// 滑块盖在东西上面（开关），而不是垫在图标下面（工具栏）
        var isOnTop = false
    }

    private let style: Style
    /// 被玻璃放大弯折的东西：图标、文字、开关的轨道。和滑块在同一个父视图里
    var contents: () -> [NSView] = { [] }
    private let block = CALayer()
    private let lens = LensLayerView()
    private var link: CADisplayLink?
    private var lastTime: CFTimeInterval = 0

    /// 临界阻尼弹簧
    private struct Spring {
        var x: CGFloat = 0, v: CGFloat = 0
        mutating func step(to target: CGFloat, omega: CGFloat, dt: CGFloat) {
            let d = x - target, b = v + omega * d, e = exp(-omega * dt)
            x = target + (d + b * dt) * e
            v = (v - omega * b * dt) * e
        }
    }
    private var x = Spring(), y = Spring(), press = Spring()
    private var isMoving = false
    private var picture: MTLTexture?
    private var pictureArea = CGRect.zero

    init(style: Style = Style()) {
        self.style = style
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        block.backgroundColor = style.fill.cgColor
        block.borderColor = style.edge?.cgColor
        block.borderWidth = style.edge == nil ? 0 : 1
        block.cornerCurve = .continuous
        block.actions = ["position": NSNull(), "bounds": NSNull(), "opacity": NSNull(), "cornerRadius": NSNull()]
        layer?.addSublayer(block)
        alphaValue = 0
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { finish() }
    }

    /// 移到 rect（和按钮的 frame 同一个坐标）；nil 表示没有选中项
    func move(to rect: CGRect?, animated: Bool = true) {
        let animated = animated && !Motion.isReduced
        let wasShown = alphaValue > 0, old = CGPoint(x: isMoving ? x.x : frame.midX, y: isMoving ? y.x : frame.midY)
        if let rect { frame = rect }
        alphaValue = rect == nil ? 0 : 1
        guard animated, let rect, wasShown, old != CGPoint(x: rect.midX, y: rect.midY) else {
            finish()
            if animated, (rect != nil) != wasShown {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = wasShown ? 1 : 0
                fade.duration = 0.15
                layer?.add(fade, forKey: "opacity")
            }
            return
        }
        // 从现在的位置接着走：滑到一半又换了选中项时不跳
        x.x = old.x
        y.x = old.y
        isMoving = true
        takePicture()
        guard window != nil, link == nil else { return }
        lastTime = CACurrentMediaTime()
        link = displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
        draw()
    }

    override func layout() {
        super.layout()
        if !isMoving { placeBlock(CGRect(origin: .zero, size: frame.size)) }
    }

    private func finish() {
        link?.invalidate()
        link = nil
        isMoving = false
        x.v = 0; y.v = 0; press = Spring()
        picture = nil
        lens.removeFromSuperview()
        for view in contents() { view.layer?.mask = nil }
        block.opacity = 1
        placeBlock(CGRect(origin: .zero, size: frame.size))
    }

    private func placeBlock(_ rect: CGRect) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        block.frame = rect
        block.cornerRadius = min(style.cornerRadius ?? .greatestFiniteMagnitude, min(rect.width, rect.height) / 2)
        CATransaction.commit()
    }

    @objc private func tick() {
        let now = CACurrentMediaTime(), dt = CGFloat(min(now - lastTime, 1.0 / 30))
        lastTime = now
        advance(dt)
    }

    private func advance(_ dt: CGFloat) {
        guard isMoving else { return }
        x.step(to: frame.midX, omega: 14, dt: dt)
        y.step(to: frame.midY, omega: 14, dt: dt)
        let distance = hypot(x.x - frame.midX, y.x - frame.midY)
        press.step(to: distance > frame.width * 0.06 ? 1 : 0, omega: 16, dt: dt)
        if distance < 0.2, press.x < 0.01 { finish() } else { draw() }
    }

    /// 经过的图标、文字拍成一张图，一趟只拍一次
    private func takePicture() {
        guard let superview, let window, let renderer = LiquidGlassRenderer.shared else { return }
        let scale = window.backingScaleFactor
        let margin = ceil(frame.height)
        pictureArea = superview.bounds.insetBy(dx: -margin, dy: -margin)
        let views = contents()
        for view in views { view.layer?.mask = nil }
        picture = renderer.texture(size: CGSize(width: (pictureArea.width * scale).rounded(), height: (pictureArea.height * scale).rounded()),
                                   space: CGColorSpace(name: CGColorSpace.sRGB)!) { context in
            for view in views where !view.isHidden {
                guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: bitmap)
                guard let image = bitmap.cgImage else { continue }
                context.draw(image, in: view.frame.offsetBy(dx: -pictureArea.minX, dy: -pictureArea.minY)
                    .applying(CGAffineTransform(scaleX: scale, y: scale)))
            }
        }
        lens.frame = pictureArea
        if style.isOnTop { superview.addSubview(lens, positioned: .below, relativeTo: self) } else { superview.addSubview(lens) }
    }

    private func draw() {
        let p = min(max(press.x, 0), 1)
        let size = CGSize(width: frame.width * (1 + style.swell.width * p), height: frame.height * (1 + style.swell.height * p))
        let glass = CGRect(x: x.x - size.width / 2, y: y.x - size.height / 2, width: size.width, height: size.height)
        placeBlock(glass.offsetBy(dx: -frame.minX, dy: -frame.minY))
        guard let picture, let window, let renderer = LiquidGlassRenderer.shared else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        block.opacity = Float(1 - p)

        let scale = window.backingScaleFactor, unit = glass.height / 120
        let radius = min(style.cornerRadius.map { $0 * (1 + style.swell.height * p) } ?? .greatestFiniteMagnitude,
                         glass.width / 2 - 0.5, glass.height / 2 - 0.5)
        var u = LiquidGlassUniforms()
        u.mode = 3
        u.size = SIMD2(Float(pictureArea.width * scale), Float(pictureArea.height * scale))
        u.center = SIMD2(Float((glass.midX - pictureArea.minX) / unit), Float((pictureArea.maxY - glass.midY) / unit))
        u.half = SIMD2(Float(glass.width / 2 / unit), Float(glass.height / 2 / unit))
        u.unit = Float(unit * scale)
        u.radius = Float(radius / unit)
        let strength = Float(p), optics: Float = 0.9
        u.bevel = 33.6 + (62 * optics - 33.6) * strength
        if style.cornerRadius != nil {
            u.band = u.bevel * 0.35
            u.bevel = min(u.bevel, u.radius * 1.2)
        }
        u.fieldRadius = min(max(u.radius, u.band), Float((min(glass.width, glass.height) / 2 - 0.5) / unit))
        u.refract = (6 + 31 * strength) * optics * (0.06 + 0.94 * strength)
        u.magnify = 0.12 * strength
        u.dispersion = 0.12 * strength
        u.blurCenter = 0.35
        u.blurEdge = 2.2
        u.blurShift = Float(log2(max(unit * scale / 2.27, 1e-3)))
        u.rim *= strength
        u.caustic *= strength
        u.inner *= strength
        u.topReflection *= strength
        u.topBase *= strength
        u.shadow = 0.12 * (0.55 + 0.45 * strength) * strength
        u.shadowSoftness = 34 * optics
        u.shadowOffset = 22 * optics
        lens.draw(u, back: picture, scale: scale, renderer: renderer)

        // 玻璃底下的原件挖掉，不然会和弯折过的重影
        for view in contents() {
            let mask = view.layer?.mask as? CAShapeLayer ?? CAShapeLayer()
            let path = CGMutablePath()
            path.addRect(view.bounds.insetBy(dx: -20, dy: -20))
            let hole = glass.offsetBy(dx: -view.frame.minX, dy: -view.frame.minY)
            path.addPath(CGPath(roundedRect: hole, cornerWidth: radius, cornerHeight: radius, transform: nil))
            mask.fillRule = .evenOdd
            mask.path = path
            view.layer?.mask = mask
        }
    }

    #if DEBUG
    var debugIsMoving: Bool { isMoving }
    /// 自测：不等屏幕刷新，直接走一段时间
    func debugAdvance(_ seconds: CGFloat) {
        link?.invalidate()
        link = nil
        for _ in 0..<Int(seconds * 120) { advance(1.0 / 120) }
    }
    #endif
}

/// 盖在图标上面、只画那块玻璃的一层
private final class LensLayerView: NSView {
    private let metal = LiquidGlassRenderer.makeLayer()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(metal)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func draw(_ uniforms: LiquidGlassUniforms, back: MTLTexture, scale: CGFloat, renderer: LiquidGlassRenderer) {
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.contentsScale = scale
        metal.frame = bounds
        metal.drawableSize = CGSize(width: CGFloat(uniforms.size.x).rounded(), height: CGFloat(uniforms.size.y).rounded())
        renderer.draw(uniforms, back: back, in: metal)
    }
}

/// 开关：滑块是白色胶囊，拨动时鼓成玻璃滑过轨道，停下又变回白色（数值来自 Switch.tsx）
final class LiquidSwitch: PanelControl {
    static let size = CGSize(width: 44, height: 22)
    private static let knob = CGSize(width: 26, height: 18)
    private let track = OverlayDrawing()
    private let knob = SlidingSelection(style: .init(fill: .white, edge: NSColor(white: 0, alpha: 0.08), cornerRadius: nil,
                                                     swell: CGSize(width: 0.55, height: 0.55), isOnTop: true))
    private(set) var isOn = false

    init() {
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        layer?.masksToBounds = false
        track.wantsLayer = true
        track.frame = bounds
        track.drawing = { [weak self] in
            guard let self else { return }
            (self.isOn ? Palette.accent : NSColor(white: 0, alpha: 0.14)).setFill()
            NSBezierPath(roundedRect: self.track.bounds, xRadius: Self.size.height / 2, yRadius: Self.size.height / 2).fill()
        }
        addSubview(track)
        addSubview(knob)
        knob.contents = { [weak self] in self.map { [$0.track] } ?? [] }
        knob.move(to: slot, animated: false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var slot: CGRect {
        CGRect(x: isOn ? Self.size.width - 2 - Self.knob.width : 2, y: 2, width: Self.knob.width, height: Self.knob.height)
    }

    func set(_ on: Bool, animated: Bool) {
        guard on != isOn else { return }
        isOn = on
        track.needsDisplay = true
        knob.move(to: slot, animated: animated)
    }

    override var intrinsicContentSize: NSSize { Self.size }
    override func hitTest(_ point: NSPoint) -> NSView? { !isHidden && frame.contains(point) ? self : nil }
    override func updateAppearance() { alphaValue = isEnabled ? 1 : 0.4 }
    override func accessibilityRole() -> NSAccessibility.Role? { .checkBox }
    override func accessibilityValue() -> Any? { isOn ? 1 : 0 }

    #if DEBUG
    var debugKnob: SlidingSelection { knob }
    #endif
}
