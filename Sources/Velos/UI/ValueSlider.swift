import AppKit

/// 数值拉条：[名称] ——●—— 数值。拖动、点按或在上面滚动都能改；按 step 取整。
/// 样子和动作来自 RangeSlider.tsx：轨道是一条玻璃，圆钮平时是白色胶囊，按住时鼓成透明的玻璃，把轨道放大弯折
class ValueSlider: PanelControl {
    var onChange: ((CGFloat) -> Void)?
    var value: CGFloat = 1 { didSet { if value != oldValue { placeKnob(); needsDisplay = true } } }
    var minimum: CGFloat = 0 { didSet { if minimum != oldValue { placeKnob() } } }
    var maximum: CGFloat = 1 { didSet { if maximum != oldValue { placeKnob() } } }
    /// 取整的单位（例如 1 点、1%）
    var step: CGFloat = 1
    /// 左边的名称（可以没有）
    var title: String? { didSet { if title != oldValue { placeKnob(); needsDisplay = true } } }
    /// 右边显示的数值文字
    var format: (CGFloat) -> String = { "\(Int($0.rounded()))" }

    private static let knobSize = CGSize(width: 22, height: 14)
    private let rail = OverlayDrawing()
    private let knob = SlidingSelection(style: .init(frost: GlassBead.knobFrost, swell: CGSize(width: 0.5, height: 0.5), isOnTop: true))
    /// 圆钮画到了哪（0–1）：轨道的颜色填到这里
    private var filled: CGFloat = 0
    private var moveArea: NSTrackingArea?

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer?.masksToBounds = false
        rail.wantsLayer = true
        rail.drawing = { [weak self] in self?.drawRail() }
        addSubview(rail)
        addSubview(knob)
        knob.contents = { [weak self] in self.map { [$0.rail] } ?? [] }
        knob.onStep = { [weak self] center in
            guard let self else { return }
            self.filled = min(max((center.x - self.track.minX - Self.knobSize.width / 2) / (self.track.width - Self.knobSize.width), 0), 1)
            self.rail.needsDisplay = true
        }
        placeKnob()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        rail.frame = bounds
        placeKnob()
    }

    /// 圆钮放到数值对应的位置；按住时跟着鼠标滑过去，其他时候直接到位
    private func placeKnob() {
        guard knobRect != knob.frame || knob.alphaValue == 0 else { return }
        knob.move(to: knobRect, animated: knob.isHeld)
    }

    /// 点在圆钮上（包括滑块视图上）都算点拉条
    override func hitTest(_ point: NSPoint) -> NSView? { !isHidden && frame.contains(point) ? self : nil }

    private var titleWidth: CGFloat { title.map { ceil(attributed($0).size().width) + 8 } ?? 0 }

    /// 圆钮的位置。两头正好和轨道的两头齐
    private var knobRect: CGRect {
        let track = self.track
        let fraction = maximum > minimum ? (min(max(value, minimum), maximum) - minimum) / (maximum - minimum) : 0
        return CGRect(x: track.minX + fraction * (track.width - Self.knobSize.width), y: bounds.midY - Self.knobSize.height / 2,
                      width: Self.knobSize.width, height: Self.knobSize.height)
    }

    /// 圆钮上（和拖着时）是一对左右小三角（暖色，和选区、标注的控制点同一种），其他地方是箭头
    func cursor(at point: CGPoint) -> NSCursor {
        isPressed || knobRect.insetBy(dx: -4, dy: -4).contains(point) ? Self.dragCursor : .arrow
    }

    static let dragCursor = NSCursor.warmResize(angle: 0, outward: false)

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let moveArea { removeTrackingArea(moveArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        moveArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        cursor(at: convert(event.locationInWindow, from: nil)).set()
    }

    override func cursorUpdate(with event: NSEvent) {
        cursor(at: convert(event.locationInWindow, from: nil)).set()
    }

    private var track: CGRect {
        CGRect(x: 8 + titleWidth, y: bounds.midY - 3, width: max(30, bounds.width - 60 - titleWidth), height: 6)
    }

    override func updateAppearance() { needsDisplay = true }

    private func attributed(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .font: roundedFont(ofSize: 12, weight: .semibold, monospacedDigits: true),
            .foregroundColor: Palette.ink,
        ])
    }

    override func draw(_ dirtyRect: NSRect) {
        if let title {
            let label = attributed(title)
            label.draw(at: CGPoint(x: 8, y: bounds.midY - label.size().height / 2))
        }
        let label = attributed(format(value))
        let size = label.size()
        label.draw(at: CGPoint(x: bounds.maxX - 6 - size.width, y: bounds.midY - size.height / 2))
    }

    private func drawRail() {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        GlassTrack.draw(track, tint: nil, in: context)
        guard filled > 0.005 else { return }
        var done = track
        done.size.width = max((filled * track.width).rounded(), track.height)
        GlassTrack.draw(done, tint: Palette.accent, in: context)
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        // 按在圆钮上：从按的地方接着拖，不跳；按在轨道上：先滑到那里
        let x = convert(event.locationInWindow, from: nil).x
        grab = knobRect.insetBy(dx: -4, dy: 0).contains(CGPoint(x: x, y: bounds.midY)) ? x - knobRect.midX : 0
        knob.isHeld = true
        pick(event)
        Self.dragCursor.set()
    }

    override func mouseDragged(with event: NSEvent) {
        pick(event)
        Self.dragCursor.set()
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        knob.isHeld = false
        cursor(at: convert(event.locationInWindow, from: nil)).set()
    }

    /// 在拉条上滚动微调：往上、往右变大（和「自然滚动」开没开无关）。
    /// 滚轮一格走一步；触控板按手指移动的距离走，抬手后的惯性不算（不然轻轻一滑就到头）
    override func scrollWheel(with event: NSEvent) {
        guard isEnabled, event.momentumPhase == [] else { return }
        if event.phase == .began { scrolled = 0 }
        let sign: CGFloat = event.isDirectionInvertedFromDevice ? -1 : 1
        let up = event.scrollingDeltaY * sign, right = event.scrollingDeltaX * -sign
        let delta = abs(right) > abs(up) ? right : up
        guard delta != 0 else { return }
        guard event.hasPreciseScrollingDeltas else { return set(value + (delta > 0 ? scrollStep : -scrollStep)) }
        scrolled += delta
        let steps = (scrolled / Self.scrollDistance).rounded(.towardZero)
        guard steps != 0 else { return }
        scrolled -= steps * Self.scrollDistance
        set(value + steps * scrollStep)
    }

    var scrollStep: CGFloat { step }
    /// 触控板上手指移动多远走一步（点）
    static let scrollDistance: CGFloat = 8
    /// 触控板上还没走满一步的距离
    private var scrolled: CGFloat = 0

    /// 按下时鼠标离圆钮中心多远
    private var grab: CGFloat = 0

    private func pick(_ event: NSEvent) {
        let x = convert(event.locationInWindow, from: nil).x - grab
        set(minimum + (x - track.minX - Self.knobSize.width / 2) / (track.width - Self.knobSize.width) * (maximum - minimum))
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .slider }
    override func accessibilityLabel() -> String? { title ?? toolTip }
    override func accessibilityValue() -> Any? { format(value) }
    override func accessibilityPerformPress() -> Bool { false }
    override func accessibilityPerformIncrement() -> Bool { set(value + scrollStep); return true }
    override func accessibilityPerformDecrement() -> Bool { set(value - scrollStep); return true }

    /// 按 step 取整，限制在范围内；变了才回调
    func set(_ newValue: CGFloat) {
        let stepped = step > 0 ? (newValue / step).rounded() * step : newValue
        let clamped = min(max(stepped, minimum), maximum)
        guard clamped != value else { return }
        value = clamped
        onChange?(clamped)
    }
}

/// 不透明度：10% ~ 100%，取整到 1%，滚动一次 5%
final class OpacitySlider: ValueSlider {
    static let width: CGFloat = 124

    override init(frame: NSRect) {
        super.init(frame: frame)
        minimum = 0.1
        maximum = 1
        step = 0.01
        value = 1
        format = { "\(Int(($0 * 100).rounded()))%" }
        toolTip = "不透明度"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var scrollStep: CGFloat { 0.05 }
}

/// 大小：粗细 / 宽度 / 字号 / 大小 / 强度（按工具），取整到 1 点，滚动一次 1 点
final class SizeSlider: ValueSlider {
    static let width: CGFloat = 168

    override init(frame: NSRect) {
        super.init(frame: frame)
        step = 1
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(title: String, range: ClosedRange<CGFloat>) {
        self.title = title
        minimum = range.lowerBound
        maximum = range.upperBound
        toolTip = "\(title)（\(Int(range.lowerBound))–\(Int(range.upperBound))，可以在上面滚动微调）"
    }
}
