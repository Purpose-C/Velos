import AppKit

/// 从按钮里长出来的玻璃面板（下拉菜单、调色盘共用，动作来自 Liquid Glass UI 的 glass-popup.tsx）：
/// 按钮那块玻璃朝面板的方向拉长、撑开，内容随后浮现；关上时缩回按钮里。弹簧用临界阻尼：不回弹。
/// 点面板外面、按 Esc 都会关上
class GlassPopover: NSView {
    /// 面板里的东西放在这里
    let content = NSView()
    var onClose: (() -> Void)?
    private(set) var isOpen = false

    private let panel: GlassPanel
    private let cornerRadius: CGFloat
    /// 铺在下面接住点击的透明层；nil 表示点外面只是关上面板，这次点击照样有用
    private var catcher: DismissCatcher?
    private var clickMonitor: Any?
    /// 从哪个按钮长出来（自己的坐标）
    private var origin = CGRect.zero

    private var link: CADisplayLink?
    private var lastTime: CFTimeInterval = 0
    /// 离按钮远的那条边先走，近的那条边和宽度跟在后面：像一滴水被拉出来
    private var lead = Spring(), trail = Spring()
    private let shape = CAShapeLayer()

    init(size: CGSize, cornerRadius: CGFloat, blending: NSVisualEffectView.BlendingMode) {
        self.cornerRadius = cornerRadius
        panel = GlassPanel(cornerRadius: cornerRadius, blending: blending)
        super.init(frame: CGRect(origin: .zero, size: size))
        wantsLayer = true
        layer?.masksToBounds = false
        content.wantsLayer = true
        addSubview(panel)
        addSubview(content)
        panel.frame = bounds
        content.frame = bounds
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// - Parameters:
    ///   - button: 从哪个按钮长出来，横向也对准它
    ///   - bar: 按钮所在的那一条，面板不盖住它
    ///   - below: 先试下面（下拉菜单），放不下再放上面；默认先试上面
    ///   - letsClicksThrough: 点外面时，这次点击照样传给下面
    func present(in host: NSView, from button: CGRect, avoiding bar: CGRect, below: Bool = false, letsClicksThrough: Bool = false) {
        let size = frame.size, room = host.bounds.insetBy(dx: 4, dy: 4)
        let above = bar.maxY + GlassPanel.gap, under = bar.minY - GlassPanel.gap - size.height
        let fitsAbove = above + size.height <= room.maxY, fitsUnder = under >= room.minY
        let x = min(max(button.midX - size.width / 2, room.minX), room.maxX - size.width)
        let y = below ? (fitsUnder || !fitsAbove ? under : above) : (fitsAbove || !fitsUnder ? above : under)
        setFrameOrigin(CGPoint(x: x.rounded(), y: y.rounded()))
        origin = button.offsetBy(dx: -frame.minX, dy: -frame.minY)

        if letsClicksThrough {
            clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                MainActor.assumeIsolated { self?.closeIfOutside(event) }
                return event
            }
        } else {
            let catcher = DismissCatcher(frame: host.bounds)
            catcher.onDismiss = { [weak self] in self?.close() }
            host.addSubview(catcher)
            self.catcher = catcher
        }
        host.addSubview(self)
        isOpen = true
        if Motion.isReduced { settle() } else { animate() }
    }

    /// - Parameter animated: 所在的界面也要没了的时候不播动画
    func close(animated: Bool = true) {
        guard isOpen else {
            if !animated { removeFromSuperview() }
            return
        }
        isOpen = false
        stopWatchingClicks()
        // 正在里面的输入框打字：键盘先还给窗口，不等动画播完
        if let editor = window?.firstResponder as? NSView, editor.isDescendant(of: self) { window?.makeFirstResponder(nil) }
        onClose?()
        if animated, !Motion.isReduced, window != nil { animate() } else { removeFromSuperview() }
    }

    /// 这个位置（窗口坐标）归面板管：鼠标是箭头
    func covers(_ point: CGPoint) -> Bool {
        guard isOpen, let superview else { return false }
        return catcher != nil || frame.contains(superview.convert(point, from: nil))
    }

    private func closeIfOutside(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        // 点的是展开它的按钮：由按钮决定
        if event.window === window, bounds.contains(point) || origin.contains(point) { return }
        close()
    }

    private func stopWatchingClicks() {
        catcher?.removeFromSuperview()
        catcher = nil
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window == nil else { return }
        stopAnimating()
        stopWatchingClicks()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { isOpen ? super.hitTest(point) : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// 面板上没有控件的地方也吞掉点击
    override func mouseDown(with event: NSEvent) {}

    // MARK: - 长出来、缩回去

    private func animate() {
        if link == nil, window != nil {
            lastTime = CACurrentMediaTime()
            link = displayLink(target: self, selector: #selector(tick))
            link?.add(to: .main, forMode: .common)
        }
        place()
    }

    private func stopAnimating() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick() {
        let now = CACurrentMediaTime(), dt = CGFloat(min(now - lastTime, 1.0 / 30))
        lastTime = now
        advance(dt)
    }

    private func advance(_ dt: CGFloat) {
        let goal: CGFloat = isOpen ? 1 : 0
        lead.step(to: goal, omega: isOpen ? 24 : 26, dt: dt)
        trail.step(to: goal, omega: isOpen ? 17 : 26, dt: dt)
        if isOpen, trail.x > 0.998 { return settle() }
        if !isOpen, lead.x < 0.02 {
            stopAnimating()
            return removeFromSuperview()
        }
        place()
    }

    /// 完全展开的样子
    private func settle() {
        stopAnimating()
        lead = Spring(x: 1)
        trail = Spring(x: 1)
        panel.frame = bounds
        panel.cornerRadius = cornerRadius
        panel.alphaValue = 1
        content.alphaValue = 1
        content.layer?.mask = nil
    }

    private func place() {
        func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
        func ramp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
            let u = min(max((t - a) / (b - a), 0), 1)
            return u * u * (3 - 2 * u)
        }
        let up = bounds.midY > origin.midY
        let low = mix(origin.minY, bounds.minY, up ? trail.x : lead.x), high = mix(origin.maxY, bounds.maxY, up ? lead.x : trail.x)
        let left = mix(origin.minX, bounds.minX, trail.x), right = mix(origin.maxX, bounds.maxX, trail.x)
        let body = CGRect(x: left, y: low, width: right - left, height: high - low)
        let half = min(body.width, body.height) / 2
        let radius = min(half, mix(half, cornerRadius, ramp(0.55, 0.85, trail.x)))
        panel.frame = body
        panel.cornerRadius = radius
        panel.alphaValue = ramp(0, 0.25, lead.x)
        content.alphaValue = isOpen ? ramp(0.5, 0.9, trail.x) : ramp(0.6, 1, trail.x)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.path = CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)
        content.layer?.mask = shape
        CATransaction.commit()
    }

    #if DEBUG
    /// 自测：不等屏幕刷新，直接走一段时间
    func debugAdvance(_ seconds: CGFloat) {
        stopAnimating()
        for _ in 0..<Int(seconds * 120) where superview != nil && !(isOpen && trail.x == 1) { advance(1.0 / 120) }
    }
    var debugPanelFrame: CGRect { panel.frame }
    #endif
}

/// 面板打开时铺在下面的透明层：点到它就关上面板（这次点击不会传给下面）
private final class DismissCatcher: NSView {
    var onDismiss: (() -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onDismiss?() }
    override func rightMouseDown(with event: NSEvent) { onDismiss?() }
}
