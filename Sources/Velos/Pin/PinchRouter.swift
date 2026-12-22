import AppKit

/// 让触控板的双指捏合到得了钉图。
///
/// 滚轮事件发给指针下面的窗口，捏合不是：macOS 只发给前台 App，而且交给它的焦点窗口（没有公开的办法改）。所以：
/// - Velos 在前台：收到的捏合转给指针下面的那张钉图（焦点可能在另一张钉图、编辑窗口上）
/// - 前台是别的 App：捏合根本到不了 Velos。两根手指刚放上触控板、还没动时，系统会先告诉指针下面的窗口「可能要滚动」，
///   趁这时借一下前台，接下来的捏合就到这里；手指离开后马上还回去，原来的 App 接着打字
@MainActor
final class PinchRouter {
    /// 借来的前台。giveBack：还给原来的 App；keep：不还了（用户点了钉图，或者自己切走了）
    struct Loan {
        let giveBack: () -> Void
        let keep: () -> Void
    }

    /// 手指离开后等一小会儿再还：变成捏合时系统会先说「滚动取消」；连着捏几下也不用来回切
    static let grace: TimeInterval = 0.35
    /// 保险：手指离开的消息没收到（切桌面、弹出窗口），最多借这么久
    static let longest: TimeInterval = 5
    /// 这么短时间内还按过键盘：在打字，手只是碰到了触控板，不借
    static let typingPause: TimeInterval = 0.5

    private let pinUnderPointer: () -> PinWindow?
    private let borrow: @MainActor (PinWindow, _ onLost: @escaping () -> Void) -> Loan?

    private var monitor: Any?
    private var loan: Loan?
    private var returnTimer: Timer?

    /// 正在进行的这一次捏合归谁：从头到尾都给同一张，缩小到指针外面也不会半路换人
    private enum Owner {
        case pin(PinWindow)
        case other
    }
    private var owner: Owner?

    init(pinUnderPointer: @escaping () -> PinWindow?,
         borrow: @escaping @MainActor (PinWindow, @escaping () -> Void) -> Loan? = PinchRouter.borrowFrontmost) {
        self.pinUnderPointer = pinUnderPointer
        self.borrow = borrow
    }

    /// 有钉图时才监听，最后一张关掉就停
    var isRunning: Bool {
        get { monitor != nil }
        set {
            guard newValue != isRunning else { return }
            if newValue {
                monitor = NSEvent.addLocalMonitorForEvents(matching: [.magnify, .keyDown]) { [weak self] event in
                    let handled = MainActor.assumeIsolated { self?.handle(event) == true }
                    return handled ? nil : event
                }
            } else {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
                owner = nil
            }
        }
    }

    /// Velos 收到的捏合和按键。返回 true：在这里处理掉了，不再往下传
    func handle(_ event: NSEvent) -> Bool {
        if event.type == .magnify { return pinch(event) }
        // 借着前台时按的键是打给原来的 App 的：不当成 Esc（关钉图）、⌘Q（退出），马上还回去
        guard loan != nil else { return false }
        giveBack(after: 0)
        return true
    }

    // MARK: - 手势

    /// 两根手指在钉图上：滚轮事件的阶段（PinView 收到后告诉这里）
    func fingers(_ phase: NSEvent.Phase, on pin: PinWindow) {
        switch phase {
        case .mayBegin:
            if loan == nil { loan = borrow(pin) { [weak self] in self?.keepFocus() } }
            giveBack(after: Self.longest)
        case .ended, .cancelled:
            giveBack(after: Self.grace)
        default:
            giveBack(after: Self.longest)
        }
    }

    /// 返回 true：给了钉图，别的窗口不用再处理
    private func pinch(_ event: NSEvent) -> Bool {
        if event.phase == .began || owner == nil {
            owner = pinUnderPointer().map(Owner.pin) ?? .other
        }
        let ended = event.phase.isEmpty || event.phase == .ended || event.phase == .cancelled
        defer { if ended { owner = nil } }
        guard case .pin(let pin)? = owner else { return false }
        pin.pinch(by: event.magnification, at: NSEvent.mouseLocation)
        if ended {
            Log.capture.notice("钉图：捏合缩放完，\(self.loan == nil ? "Velos 本来就在前台" : "借了前台", privacy: .public)")
        }
        giveBack(after: ended ? Self.grace : Self.longest)
        return true
    }

    // MARK: - 借和还

    /// 点了钉图（选中它），或者用户自己切到了别的 App：不用还了
    func keepFocus() {
        returnTimer?.invalidate()
        loan?.keep()
        loan = nil
    }

    /// 过一会儿把前台还回去。计时器只在平常状态走：右键菜单、存储窗口开着时不还（还了它们会被关掉），等关上再还
    func giveBack(after delay: TimeInterval) {
        guard loan != nil else { return }
        returnTimer?.invalidate()
        returnTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.loan?.giveBack()
                self?.loan = nil
            }
        }
    }

    /// 借前台；不用借、不该借时返回 nil
    private static func borrowFrontmost(for pin: PinWindow, onLost: @escaping () -> Void) -> Loan? {
        guard !FrontmostAppGuard.isFrontmost else { return nil }
        if pin.isKeyWindow {
            // 已经点过、选中的钉图：捏完照样选中，按 Esc 还能关，所以不还
            NSApp.takeFront()
            return nil
        }
        guard CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) > typingPause else { return nil }
        let frontmost = FrontmostAppGuard()
        pin.isBorrowed = true
        // 先让钉图拿到键盘再切前台：开着的编辑窗口不会跟着跳到最前面
        pin.makeKey()
        frontmost.activate(onActivated: {}, onLost: { _ in onLost() })
        return Loan(giveBack: {
            frontmost.stopWatching()
            frontmost.restorePreviousApp()
            pin.isBorrowed = false
        }, keep: {
            frontmost.stopWatching()
            pin.isBorrowed = false
        })
    }
}
