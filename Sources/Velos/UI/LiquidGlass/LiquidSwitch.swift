import AppKit

/// 开关（数值和动作来自 Switch.tsx）：轨道是一条玻璃，开着是杏色的、关着是灰的，颜色跟着圆钮渐变；
/// 圆钮是白色胶囊，按住或滑动时鼓成透明的玻璃，把轨道放大弯折。可以点，也可以拖
final class LiquidSwitch: PanelControl {
    static let size = CGSize(width: 44, height: 22)
    private static let knobSize = CGSize(width: 26, height: 18)
    private static let inset: CGFloat = 2
    /// 圆钮从一头到另一头走多远
    private static let travel = size.width - inset * 2 - knobSize.width

    private let track = OverlayDrawing()
    private let knob = SlidingSelection(style: .init(frost: GlassBead.knobFrost, swell: CGSize(width: 0.45, height: 0.45), isOnTop: true))
    private(set) var isOn = false
    /// 圆钮走到哪了：0 = 关，1 = 开
    private var progress: CGFloat = 0
    /// 按下时鼠标的位置；拖过以后，圆钮被拖到了哪
    private var pressX: CGFloat?, dragged: CGFloat?

    init() {
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        layer?.masksToBounds = false
        track.wantsLayer = true
        track.frame = bounds
        track.drawing = { [weak self] in self?.drawTrack() }
        addSubview(track)
        addSubview(knob)
        knob.contents = { [weak self] in self.map { [$0.track] } ?? [] }
        knob.onStep = { [weak self] center in
            self?.progress = min(max((center.x - Self.inset - Self.knobSize.width / 2) / Self.travel, 0), 1)
            self?.track.needsDisplay = true
        }
        knob.move(to: slot(0), animated: false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func slot(_ position: CGFloat) -> CGRect {
        CGRect(origin: CGPoint(x: Self.inset + position * Self.travel, y: Self.inset), size: Self.knobSize)
    }

    private func drawTrack() {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        GlassTrack.draw(track.bounds, tint: nil, in: context)
        context.setAlpha(progress)
        GlassTrack.draw(track.bounds, tint: Palette.accent, in: context)
    }

    func set(_ on: Bool, animated: Bool) {
        guard on != isOn else { return }
        isOn = on
        guard dragged == nil else { return }
        knob.move(to: slot(on ? 1 : 0), animated: animated)
    }

    // MARK: 鼠标

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        pressX = convert(event.locationInWindow, from: nil).x
        knob.isHeld = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pressX else { return }
        let distance = convert(event.locationInWindow, from: nil).x - pressX
        guard dragged != nil || abs(distance) >= 3 else { return }
        let position = min(max((isOn ? 1 : 0) + distance / Self.travel, 0), 1)
        dragged = position
        knob.move(to: slot(position))
    }

    override func mouseUp(with event: NSEvent) {
        guard pressX != nil else { return }
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        let next = dragged.map { $0 > 0.5 } ?? (inside ? !isOn : isOn)
        pressX = nil
        dragged = nil
        knob.isHeld = false
        if next != isOn { action?() }
        // 没拨成（例如没有权限）也回到原位
        knob.move(to: slot(isOn ? 1 : 0))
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

/// 开关、拉条的轨道：一条玻璃。tint 是 nil 时是灰的
@MainActor
enum GlassTrack {
    static let gray = NSColor(white: 0.42, alpha: 1)

    static func draw(_ rect: CGRect, tint: NSColor?, in context: CGContext) {
        GlassImage.drawPill(around: rect, color: tint?.glassy ?? gray, frost: tint == nil ? 0.26 : 0.86, in: context)
    }
}
