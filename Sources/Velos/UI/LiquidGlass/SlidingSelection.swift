import AppKit
import Metal

/// 标出选中项的滑块（工具栏、分段选择、开关共用，动作和数值来自 Liquid Glass UI 的 glass-lens.tsx）：
/// 停着时是一小块透明的玻璃（GlassBead），和玻璃条两头的圆弧同心；换选中项时鼓起来滑过去，经过的图标、文字被它放大弯折，到了再落回去。
/// 弹簧用临界阻尼：不回弹。原版的弹簧带一点回弹，到得早；去掉回弹后要快一些才一样跟手。
/// 从无到有、从有到无时淡入淡出
final class SlidingSelection: NSView {
    struct Style {
        /// 停着时有多白
        var frost = GlassBead.frost
        /// 鼓起来时比平时宽、高多少
        var swell = CGSize(width: 0.12, height: 0.35)
        /// 滑块盖在东西上面（开关），而不是垫在图标下面（工具栏）
        var isOnTop = false
    }

    private let style: Style
    /// 被玻璃放大弯折的东西：图标、文字、开关的轨道。和滑块在同一个父视图里，父视图的坐标从下往上
    var contents: () -> [NSView] = { [] }
    /// 每走一步时，滑块中心到了哪（开关、拉条的轨道跟着变色）。设了它，被放大的画面就每一步重拍
    var onStep: ((CGPoint) -> Void)?
    /// 按住：鼓成透明的玻璃，松手才落回去；按住时移动是跟着鼠标走，更快
    var isHeld = false {
        didSet {
            guard isHeld != oldValue, alphaValue > 0, !Motion.isReduced else { return }
            if !isMoving { x = Spring(x: frame.midX); y = Spring(x: frame.midY) }
            start()
        }
    }
    private static let slideSpeed: CGFloat = 24, dragSpeed: CGFloat = 60, pressSpeed: CGFloat = 26
    private let bead: GlassBead
    private let lens = LensLayerView()
    private var link: CADisplayLink?
    private var lastTime: CFTimeInterval = 0

    private var x = Spring(), y = Spring(), press = Spring()
    private var isMoving = false
    private var picture: MTLTexture?
    private var pictureArea = CGRect.zero

    init(style: Style = Style()) {
        self.style = style
        bead = GlassBead(frost: style.frost)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        addSubview(bead)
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
        start()
    }

    private func start() {
        isMoving = true
        if onStep == nil || lens.superview == nil { takePicture() }
        guard window != nil, link == nil else { return }
        lastTime = CACurrentMediaTime()
        link = displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
        draw()
    }

    override func layout() {
        super.layout()
        if !isMoving { bead.frame = bounds }
    }

    private func finish() {
        link?.invalidate()
        link = nil
        isMoving = false
        x.v = 0; y.v = 0; press = Spring()
        picture = nil
        lens.removeFromSuperview()
        for view in contents() { view.layer?.mask = nil }
        bead.isHidden = false
        bead.frame = bounds
        onStep?(CGPoint(x: frame.midX, y: frame.midY))
    }

    @objc private func tick() {
        let now = CACurrentMediaTime(), dt = CGFloat(min(now - lastTime, 1.0 / 30))
        lastTime = now
        advance(dt)
    }

    private func advance(_ dt: CGFloat) {
        guard isMoving else { return }
        let before = (x.x, y.x, press.x), speed = isHeld ? Self.dragSpeed : Self.slideSpeed
        x.step(to: frame.midX, omega: speed, dt: dt)
        y.step(to: frame.midY, omega: speed, dt: dt)
        let distance = hypot(x.x - frame.midX, y.x - frame.midY)
        press.step(to: isHeld || distance > frame.width * 0.06 ? 1 : 0, omega: Self.pressSpeed, dt: dt)
        if !isHeld, distance < 0.2, press.x < 0.01 { return finish() }
        // 按住不动时不用一直重画
        guard abs(x.x - before.0) + abs(y.x - before.1) > 0.01 || abs(press.x - before.2) > 0.001 else { return }
        if let onStep {
            onStep(CGPoint(x: x.x, y: y.x))
            takePicture()
        }
        draw()
    }

    /// 经过的图标、文字拍成一张图。它们不会变，一趟只拍一次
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
        guard lens.superview == nil else { return }
        if style.isOnTop { superview.addSubview(lens, positioned: .below, relativeTo: self) } else { superview.addSubview(lens) }
    }

    private func draw() {
        let p = min(max(press.x, 0), 1)
        let size = CGSize(width: frame.width * (1 + style.swell.width * p), height: frame.height * (1 + style.swell.height * p))
        let glass = CGRect(x: x.x - size.width / 2, y: y.x - size.height / 2, width: size.width, height: size.height)
        guard let picture, let window, let renderer = LiquidGlassRenderer.shared else {
            bead.frame = glass.offsetBy(dx: -frame.minX, dy: -frame.minY)
            return
        }
        bead.isHidden = true   // 滑动时整块都由透镜画
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let scale = window.backingScaleFactor, radius = min(glass.width, glass.height) / 2 - 0.5
        var u = LiquidGlassUniforms(selection: glass, in: pictureArea, scale: scale, press: p, frost: style.frost)
        u.mode = 3
        u.frostOnTop = style.isOnTop ? 1 : 0
        lens.draw(u, back: picture, scale: scale, renderer: renderer)

        // 玻璃底下的原件挖掉，不然会和弯折过的重影
        for view in contents() {
            let mask = view.layer?.mask as? CAShapeLayer ?? CAShapeLayer()
            let path = CGMutablePath()
            path.addRect(view.bounds.insetBy(dx: -20, dy: -20))
            let hole = view.convert(glass, from: superview)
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

/// 临界阻尼弹簧：到位的时候正好停住，不回弹
struct Spring {
    var x: CGFloat = 0, v: CGFloat = 0
    mutating func step(to target: CGFloat, omega: CGFloat, dt: CGFloat) {
        let d = x - target, b = v + omega * d, e = exp(-omega * dt)
        x = target + (d + b * dt) * e
        v = (v - omega * b * dt) * e
    }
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
