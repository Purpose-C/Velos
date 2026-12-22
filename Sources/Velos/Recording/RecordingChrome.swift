import AppKit

/// 录制中的浮动控制条（样子见 GlassStyle）：[红点 计时 | 暂停 / 继续 麦克风静音] [停止]。
/// - 默认放在录制区域下方（就是选区阶段选项条的位置），放不下就放上方，全屏录制放在屏幕底部
/// - 可以拖到任何地方
/// - 不会成为焦点窗口：点它不会打断正在使用的 App
/// - 属于 Velos 的窗口，不会被录进视频
@MainActor
final class RecordingControlBar: ScreenPanel {
    /// 玻璃周围留出画投影的空间：要比投影的范围大，否则投影被窗口边缘截断，会看到一圈淡淡的方框
    private static let shadowInset: CGFloat = 40

    private weak var manager: RecordingManager?
    private let bar = GlassPanel(blending: .behindWindow)
    private let dot = NSView()
    private let timeLabel = NSTextField(labelWithString: "00:00")
    /// 熄屏、锁屏时自动暂停的说明（「屏幕熄灭时自动暂停了」）；没有时隐藏
    private let noteLabel = NSTextField(labelWithString: "")
    private let separator = PanelSeparator()
    private let pauseButton = ToolbarButton(symbol: "pause.fill", help: "暂停")
    private let microphoneButton = ToolbarButton(symbol: "mic.fill", help: "麦克风静音")
    private let stopButton: PillButton
    private var timer: Timer?

    init(manager: RecordingManager) {
        self.manager = manager
        stopButton = PillButton(title: "停止", symbol: "stop.fill", color: Palette.hot,
                                help: "停止录制（\(CaptureCoordinator.shared.recordingHotkey.displayString)）", blending: .behindWindow)
        super.init()
        let root = DragArea()
        contentView = root
        root.addSubview(bar)
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        timeLabel.font = roundedFont(ofSize: 14, weight: .semibold, monospacedDigits: true)
        timeLabel.lineBreakMode = .byClipping
        noteLabel.font = roundedFont(ofSize: 12, weight: .medium)
        noteLabel.lineBreakMode = .byClipping
        noteLabel.isHidden = true
        for view in [dot, timeLabel, noteLabel, separator, pauseButton, microphoneButton, stopButton] as [NSView] {
            bar.addSubview(view)
        }
        pauseButton.action = { [weak manager] in manager?.togglePause() }
        microphoneButton.action = { [weak manager] in manager?.toggleMicrophoneMute() }
        stopButton.action = { [weak manager] in Task { await manager?.stop() } }

        refresh()
        // 计时：只在录制期间运行，控制条关闭时停止
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshTime() }
        }
    }

    override func close() {
        timer?.invalidate()
        timer = nil
        super.close()
    }

    // MARK: - 状态

    /// 暂停 / 静音状态变化后刷新按钮
    func refresh() {
        guard let manager else { return }
        let paused = manager.isPaused
        dot.layer?.backgroundColor = (paused ? Palette.accent : OverlayAccent.recording).cgColor
        pauseButton.setSymbol(paused ? "play.fill" : "pause.fill")
        pauseButton.toolTip = paused ? "继续录制" : "暂停录制"
        let note = manager.autoPauseNote
        if noteLabel.stringValue != (note ?? "") || noteLabel.isHidden != (note == nil) {
            noteLabel.stringValue = note ?? ""
            noteLabel.isHidden = note == nil
            noteLabel.textColor = Palette.secondaryInk
            relayout()
        }

        microphoneButton.isHidden = !manager.capturesMicrophone && !manager.microphoneUnavailable
        if manager.microphoneUnavailable {
            microphoneButton.setSymbol("mic.slash")
            microphoneButton.isEnabled = false
            microphoneButton.toolTip = "没有麦克风权限，本次没有录制麦克风"
        } else {
            let muted = manager.isMicrophoneMuted
            microphoneButton.setSymbol(muted ? "mic.slash.fill" : "mic.fill")
            microphoneButton.isSelected = muted
            microphoneButton.toolTip = muted ? "麦克风已静音（点按取消静音）" : "麦克风静音"
        }
        refreshTime()
    }

    private func refreshTime() {
        guard let manager else { return }
        let text = DurationFormat.clock(manager.elapsed)
        timeLabel.textColor = manager.isPaused ? Palette.accentInk : Palette.ink
        if timeLabel.stringValue != text {
            let lengthChanged = timeLabel.stringValue.count != text.count
            timeLabel.stringValue = text
            if lengthChanged { relayout() }   // 超过一小时多出「h:」，重新排版
        }
    }

    // MARK: - 布局

    private func relayout() {
        let h = GlassPanel.barHeight
        let button = CGSize(width: GlassPanel.buttonWidth, height: GlassPanel.controlHeight)
        var x: CGFloat = 16
        dot.frame = CGRect(x: x, y: (h - 8) / 2, width: 8, height: 8)
        x += 8 + 8
        let labelSize = timeLabel.fittingSize
        timeLabel.frame = CGRect(x: x, y: ((h - labelSize.height) / 2).rounded(), width: ceil(labelSize.width), height: labelSize.height)
        x += ceil(labelSize.width) + 10
        if !noteLabel.isHidden {
            let noteSize = noteLabel.fittingSize
            noteLabel.frame = CGRect(x: x, y: ((h - noteSize.height) / 2).rounded(), width: ceil(noteSize.width), height: noteSize.height)
            x += ceil(noteSize.width) + 10
        }
        separator.frame = CGRect(x: x, y: (h - 20) / 2, width: 1, height: 20)
        x += 1 + 6
        pauseButton.frame = CGRect(origin: CGPoint(x: x, y: GlassPanel.padding), size: button)
        x += button.width + GlassPanel.spacing
        if !microphoneButton.isHidden {
            microphoneButton.frame = CGRect(origin: CGPoint(x: x, y: GlassPanel.padding), size: button)
            x += button.width + GlassPanel.spacing
        }
        x += GlassPanel.padding - GlassPanel.spacing
        bar.pieces = [CGRect(x: 0, y: 0, width: x, height: h)]
        // 「停止」自己是一块
        stopButton.frame = CGRect(x: x + GlassPanel.gap, y: 0, width: stopButton.fittingWidth, height: h)
        x = stopButton.frame.maxX

        // 保持左下角位置不变，只改宽度；变宽后右边超出屏幕的话往左挪（例如多出自动暂停的说明）
        let inset = Self.shadowInset
        var origin = frame.origin
        let width = x + inset * 2
        if let visible = screen?.visibleFrame, origin.x + width - inset > visible.maxX - 8 {
            origin.x = max(visible.maxX - 8 - width + inset, visible.minX + 8 - inset)
        }
        bar.frame = CGRect(x: inset, y: inset, width: x, height: h)
        setFrame(CGRect(x: origin.x, y: origin.y, width: width, height: h + inset * 2), display: true)
    }

    /// 放在录制区域下方居中；下方放不下放上方；全屏录制放在屏幕底部居中
    func place(near region: CGRect, on screen: NSScreen, isFullScreen: Bool) {
        relayout()
        let visible = screen.visibleFrame
        let size = bar.frame.size
        let gap: CGFloat = 12
        var origin: CGPoint
        if !isFullScreen, region.minY - gap - size.height >= visible.minY + 8 {
            origin = CGPoint(x: region.midX - size.width / 2, y: region.minY - gap - size.height)
        } else if !isFullScreen, region.maxY + gap + size.height <= visible.maxY - 8 {
            origin = CGPoint(x: region.midX - size.width / 2, y: region.maxY + gap)
        } else {
            origin = CGPoint(x: visible.midX - size.width / 2, y: visible.minY + 28)
        }
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - 8 - size.width)
        setFrameOrigin(CGPoint(x: origin.x.rounded() - Self.shadowInset, y: origin.y.rounded() - Self.shadowInset))
    }

    #if DEBUG
    /// 自测：控制条上显示的自动暂停说明（隐藏时为 nil）
    var debugNote: String? { noteLabel.isHidden ? nil : noteLabel.stringValue }
    var debugBarFrame: CGRect { bar.frame.offsetBy(dx: frame.minX, dy: frame.minY) }
    var debugTimeText: String { timeLabel.stringValue }
    var debugMicrophoneVisible: Bool { !microphoneButton.isHidden }
    func debugClickPause() { pauseButton.action?() }
    #endif
}

/// 控制条的底板：按钮以外的地方都可以按住拖动整个控制条
private final class DragArea: NSView {
    private var dragStart: (mouse: CGPoint, origin: CGPoint)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 点在按钮上交给按钮；其他地方（玻璃、计时文字）都由这里接管，用来拖动
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        var view: NSView? = hit
        while let current = view, current !== self {
            if current is PanelControl { return hit }
            view = current.superview
        }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        dragStart = (NSEvent.mouseLocation, window.frame.origin)
        NSCursor.closedHand.push()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragStart, let window else { return }
        let p = NSEvent.mouseLocation
        window.setFrameOrigin(CGPoint(x: dragStart.origin.x + p.x - dragStart.mouse.x,
                                      y: dragStart.origin.y + p.y - dragStart.mouse.y))
    }

    override func mouseUp(with event: NSEvent) {
        if dragStart != nil { NSCursor.pop() }
        dragStart = nil
    }
}

// MARK: - 红框

/// 录制区域的边框：录制中是一圈珊瑚红的玻璃，暂停时变成杏色、断成一段段。
/// 画在录制区域外侧，不挡住内容；鼠标可以穿透；属于 Velos 的窗口，不会被录进视频。
@MainActor
final class RecordingFrameWindow: ScreenPanel {
    private let border = GlassImage.makeLayer()
    /// 暂停时盖在边框上，只露出一段一段
    private let dashes = CAShapeLayer()
    private let thickness: CGFloat
    private let isFullScreen: Bool

    var isPaused = false { didSet { updateStyle(scale: backingScaleFactor) } }

    init(region: CGRect, screen: NSScreen, isFullScreen: Bool) {
        self.isFullScreen = isFullScreen
        // 区域录制：边框画在区域外面；全屏录制：沿屏幕边缘画在内侧
        thickness = isFullScreen ? 5 : 4
        let frame = isFullScreen ? screen.frame : region.insetBy(dx: -thickness, dy: -thickness)
        super.init(frame: frame)
        ignoresMouseEvents = true

        let view = NSView(frame: CGRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        dashes.frame = view.bounds
        dashes.fillColor = nil
        dashes.strokeColor = .black
        dashes.lineWidth = thickness
        dashes.lineCap = .round
        dashes.lineDashPattern = [8, 10]
        dashes.path = CGPath(rect: view.bounds.insetBy(dx: thickness / 2, dy: thickness / 2), transform: nil)
        view.layer?.addSublayer(border)
        contentView = view
        updateStyle(scale: screen.backingScaleFactor)
    }

    private func updateStyle(scale: CGFloat) {
        guard let bounds = contentView?.bounds else { return }
        GlassImage.showFrame(in: border, around: bounds, thickness: thickness, radius: isFullScreen ? 0 : thickness, scale: scale, color: isPaused ? Palette.accent : OverlayAccent.recording)
        border.mask = isPaused ? dashes : nil
    }

    #if DEBUG
    var debugIsDashed: Bool { border.mask != nil }
    #endif
}
