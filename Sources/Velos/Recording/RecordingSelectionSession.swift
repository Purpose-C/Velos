import AppKit
import Carbon.HIToolbox

/// 录屏的目标区域
struct RecordingTarget {
    let displayID: CGDirectDisplayID
    /// 全局坐标（点），已对齐像素
    let rect: CGRect
    let screen: NSScreen
    let scale: CGFloat
}

/// 录屏选区：交互与截图一致（窗口识别、拖拽、控制点、方向键微调、⌥S 区域、⌥⇧S 全屏），区别是：
/// - 不冻屏，选区阶段下面是实时画面
/// - 选区用红色，以区别于截图
/// - 选区旁是录制选项条（系统声音、麦克风、指针、帧率）
@MainActor
final class RecordingSelectionSession: OverlayEventHandler {
    /// 按 Enter（或点「开始录制」）时回调
    var onConfirm: ((RecordingTarget) -> Void)?
    var onFinish: (() -> Void)?

    /// 区域的快捷键（⌥S）和全屏的快捷键（⌥⇧S）：界面里按哪个就切到哪种
    private let hotkey: Hotkey
    private let fullHotkey: Hotkey
    private(set) var mode: CaptureMode

    private var overlays: [CGDirectDisplayID: OverlayWindow] = [:]
    private var screens: [CGDirectDisplayID: NSScreen] = [:]
    private var activeDisplayID: CGDirectDisplayID = 0
    private var mousePoint = NSEvent.mouseLocation

    private let selector = RegionSelector()
    private let optionsBar = RecordingOptionsBar()

    private(set) var isFinished = false
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    /// 开始前正在使用的 App、切到前台、被抢走前台时取消（开始时创建）
    private var frontmost: FrontmostAppGuard?

    init(hotkey: Hotkey, fullHotkey: Hotkey, mode: CaptureMode = .region) {
        self.hotkey = hotkey
        self.fullHotkey = fullHotkey
        self.mode = mode
        optionsBar.onStart = { [weak self] in self?.confirm() }
        optionsBar.onChange = { [weak self] in self?.refresh() }
    }

    // MARK: - 开始与结束

    func start() {
        frontmost = FrontmostAppGuard()
        mousePoint = NSEvent.mouseLocation
        activeDisplayID = NSScreen.underMouse?.displayID ?? 0
        let layout = NSScreen.layout   // 只有程序坞、菜单栏变了时不取消
        observe(NSApplication.didChangeScreenParametersNotification) { if NSScreen.layout != layout { $0.cancel() } }

        // 不冻屏：直接在每块屏幕上盖透明遮罩
        selector.windows = WindowList.snapshot(includingOwn: ScreenFreezer.capturableOwnWindows)
        for screen in NSScreen.screens {
            let id = screen.displayID
            screens[id] = screen
            selector.screens[id] = .init(frame: screen.frame, scale: screen.backingScaleFactor)
            let window = OverlayWindow(screen: screen)
            let view = OverlayView(frame: NSRect(origin: .zero, size: screen.frame.size),
                                   image: nil, scale: screen.backingScaleFactor, accent: OverlayAccent.recording)
            view.handler = self
            window.handler = self
            window.contentView = view
            overlays[id] = window
        }
        selector.mouseMoved(to: mousePoint)
        refresh()
        for (id, window) in overlays where id != activeDisplayID { window.orderFrontRegardless() }
        overlays[activeDisplayID]?.makeKeyAndOrderFront(nil)
        HotkeyManager.shared.suspend(.recording)   // 之后的 ⌥S / ⌥⇧S 由遮罩窗口自己处理
        HotkeyManager.shared.suspend(.recordingFull)
        activateForCursor()
        Log.capture.notice("录屏选区已出现")
    }

    func cancel() {
        guard !isFinished else { return }
        Log.capture.notice("录屏已取消")
        finish()
    }

    /// 先把遮罩藏起来（开始录制时画面里立刻看不到遮罩），稍后再由 finish() 真正关闭
    func hideOverlays() {
        isHandingOff = true   // 遮罩藏起来会失去焦点，这不是「被切走」，不能触发自动取消
        for window in overlays.values { window.orderOut(nil) }
    }

    /// 已确认开始录制、正在交给录制模块
    private var isHandingOff = false

    func finish() {
        guard !isFinished else { return }
        isFinished = true
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        frontmost?.stopWatching()
        optionsBar.removeFromSuperview()
        for window in overlays.values {
            window.handler = nil
            (window.contentView as? OverlayView)?.handler = nil
            window.orderOut(nil)
            window.close()
        }
        overlays.removeAll()
        NSCursor.arrow.set()
        HotkeyManager.shared.resume(.recording)
        HotkeyManager.shared.resume(.recordingFull)
        frontmost?.restorePreviousApp()
        onFinish?()
    }

    // MARK: - 前台切换（与截图相同：前台 App 才能显示十字准星，结束后把焦点还回去）

    private func activateForCursor() {
        frontmost?.activate(onActivated: { [weak self] in
            guard let self, !self.isFinished, !self.isHandingOff else { return }
            self.overlayCursor(at: self.mousePoint).set()
        }, onLost: { [weak self] _ in
            guard let self, !self.isFinished, !self.isHandingOff else { return }
            Log.capture.notice("其他 App 切到前台，取消录屏选区")
            self.cancel()
        })
    }

    private func observe(_ name: Notification.Name, _ action: @escaping (RecordingSelectionSession) -> Void) {
        let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isFinished else { return }
                action(self)
            }
        }
        observers.append((NotificationCenter.default, token))
    }

    // MARK: - 模式切换与确认

    /// 切到区域或全屏（界面里按区域 / 全屏的快捷键）
    func setMode(_ newMode: CaptureMode) {
        guard !isFinished, newMode != mode else { return }
        mode = newMode
        selector.cancelInteraction()
        Log.capture.notice("录屏切换到\(self.mode == .region ? "区域" : "全屏", privacy: .public)模式")
        refresh()
        overlayCursor(at: mousePoint).set()
    }

    /// Enter / 「开始录制」：区域模式录选区（没有选区录高亮的窗口），全屏模式录鼠标所在的屏幕
    func confirm() {
        guard !isFinished, let target = selector.target(in: mode, activeDisplayID: activeDisplayID),   // 什么都没选：不做任何事
              let screen = screens[target.displayID] else { return }
        onConfirm?(RecordingTarget(displayID: target.displayID, rect: target.rect, screen: screen,
                                   scale: screen.backingScaleFactor))
    }

    // MARK: - 界面刷新

    private func refresh() {
        for (id, window) in overlays {
            guard let view = window.contentView as? OverlayView else { continue }
            view.apply(selector.overlayState(for: id, mode: mode, isActive: id == activeDisplayID))
        }
        placeOptionsBar()
    }

    /// 选项条和截图的工具栏摆在一样的地方
    private func placeOptionsBar() {
        let targetID = mode == .region ? selector.selectionDisplayID : activeDisplayID
        guard let id = targetID, let screen = screens[id], let view = overlays[id]?.contentView,
              mode == .fullscreen || (selector.selection != nil && !selector.isInteracting) else {
            optionsBar.removeFromSuperview()
            return
        }
        optionsBar.refresh()
        if optionsBar.superview !== view {
            optionsBar.removeFromSuperview()
            view.addSubview(optionsBar)
        }
        let selection = mode == .region ? selector.selection?.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY) : nil
        optionsBar.setFrameOrigin(ToolbarPlacement.origin(size: optionsBar.frame.size, selection: selection, in: view.bounds))
    }

    private func track(_ point: NSPoint) {
        mousePoint = point
        if let id = NSScreen.screen(containing: point)?.displayID, screens[id] != nil {
            activeDisplayID = id
        }
    }

    // MARK: - OverlayEventHandler：键盘

    func overlayKeyDown(_ event: NSEvent) -> Bool {
        guard !isFinished else { return false }
        // 按住不放的自动重复：除方向键外一律忽略
        if event.isARepeat && ArrowKey.direction(event.keyCode) == nil { return true }
        if hotkey.matches(event) {
            setMode(.region)
            return true
        }
        if fullHotkey.matches(event) {
            setMode(.fullscreen)
            return true
        }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch Int(event.keyCode) {
        case kVK_Escape:
            // 下拉菜单开着时 Esc 只关菜单
            if !optionsBar.closeMenu() { cancel() }
        case kVK_Return, kVK_ANSI_KeypadEnter:
            confirm()
        case kVK_Space where modifiers.isEmpty:
            selector.isSpaceDown = true
        case _ where mode == .region:
            guard let direction = ArrowKey.direction(event.keyCode), let step = ArrowKey.step(modifiers) else { return false }
            if selector.nudge(dxPixels: direction.dx * step, dyPixels: direction.dy * step) { refresh() }
        default:
            return false
        }
        return true
    }

    func overlayKeyUp(_ event: NSEvent) {
        if Int(event.keyCode) == kVK_Space { selector.isSpaceDown = false }
    }

    func overlayShouldIntercept(_ event: NSEvent) -> Bool { false }

    func overlayDidResignKey() {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isFinished, !self.isHandingOff else { return }
            if !self.overlays.values.contains(where: { $0.isKeyWindow }) {
                if FrontmostAppGuard.takeBackIfLate() { self.overlays[self.activeDisplayID]?.makeKey(); return }
                Log.capture.notice("录屏选区失去焦点，自动取消")
                self.cancel()
            }
        }
    }

    // MARK: - OverlayEventHandler：鼠标

    func overlayCursor(at point: NSPoint) -> NSCursor {
        if optionsBar.isMenuOpen { return .arrow }   // 麦克风菜单开着：点外面只是关掉它
        if let view = optionsBar.superview, let window = view.window,
           optionsBar.frame.contains(view.convert(window.convertPoint(fromScreen: point), from: nil)) {
            return .arrow
        }
        return mode == .region ? selector.cursor(at: point) : .arrow
    }

    func overlayMouseMoved(to point: NSPoint) {
        track(point)
        if mode == .region { selector.mouseMoved(to: point) }
        refresh()
    }

    func overlayMouseDown(at point: NSPoint, clicks: Int = 1) {
        track(point)
        guard mode == .region else { return }
        selector.mouseDown(at: point)
        refresh()
    }

    func overlayMouseDragged(to point: NSPoint) {
        track(point)
        guard mode == .region else { return }
        selector.mouseDragged(to: point)
        refresh()
    }

    func overlayMouseUp(at point: NSPoint) {
        track(point)
        guard mode == .region else { return }
        selector.mouseUp(at: point)
        refresh()
    }

    func overlayRightMouseDown(at point: NSPoint) {
        track(point)
        if mode == .region, selector.selection != nil {
            selector.clearSelection(at: point)
            refresh()
        } else {
            cancel()
        }
    }

    #if DEBUG
    var debugSelector: RegionSelector { selector }
    var debugOptionsBar: RecordingOptionsBar { optionsBar }
    var debugOverlayCount: Int { overlays.count }
    #endif
}
