import AppKit

extension NSApplication {
    /// 切到前台。
    /// 系统推荐的 activate() 要等别的 App 同意：Velos 在后台、又没有刚被点过时会被拒绝（实测每次都拒绝），
    /// 窗口开了却收不到键盘。切到前台都是用户要的操作，所以用一定会切过来的这个
    func takeFront() {
        FrontmostAppGuard.takes += 1
        activate(ignoringOtherApps: true)
    }
}

extension NSAlert {
    /// 在最前面弹出来；关掉以后把前台还给原来的 App
    @discardableResult
    func runInFront() -> NSApplication.ModalResponse {
        let frontmost = FrontmostAppGuard()
        NSApp.takeFront()
        defer { frontmost.restorePreviousApp() }
        return runModal()
    }
}

/// 选区界面（截图、截屏翻译、录屏选区）期间的前台 App 管理：
/// 1. 记下开始前正在用的 App，结束后把焦点还给它
/// 2. 把 Velos 切到前台（前台 App 才能显示十字准星）
/// 3. 成为前台之后，如果被别的 App 抢走前台（⌘Tab、弹窗），通知调用方——键盘已经到不了选区界面，应该取消，免得遮罩卡在屏幕上
///
/// 判断前台用 NSWorkspace 的通知，不用 NSApp.isActive：不激活面板成为焦点窗口后它也会返回 true，但系统前台其实还是原来的 App
@MainActor
final class FrontmostAppGuard {
    private let previousApp: NSRunningApplication?
    private var token: NSObjectProtocol?
    private var isWatchingDeactivation = false

    /// 在选区界面出现前创建：记下当前的前台 App
    init() {
        let frontmost = NSWorkspace.shared.frontmostApplication
        // 前台刚还出去、系统还没切过去：接下来要还的还是那一个
        previousApp = frontmost == .current ? Self.recentlyGiven : frontmost
    }

    /// Velos 是否真的是系统前台 App
    static var isFrontmost: Bool { NSWorkspace.shared.frontmostApplication == .current }

    /// 切到前台
    /// - Parameters:
    ///   - onActivated: Velos 第一次成为前台（这时可以设置十字准星）
    ///   - onLost: 成为前台之后，别的 App 抢走了前台
    func activate(onActivated: @escaping () -> Void, onLost: @escaping (NSRunningApplication) -> Void) {
        let center = NSWorkspace.shared.notificationCenter
        token = center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let self, let app else { return }
                if app == .current {
                    guard !self.isWatchingDeactivation else { return }
                    self.isWatchingDeactivation = true
                    onActivated()
                } else if self.isWatchingDeactivation, !Self.takeBackIfLate() {
                    onLost(app)
                }
            }
        }
        NSApp.takeFront()
    }

    /// 不再监听前台变化（选区界面关闭时）
    func stopWatching() {
        if let token { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        token = nil
    }

    /// 把焦点还给开始前正在用的 App
    func restorePreviousApp() { Self.giveFront(to: previousApp) }

    private static func giveFront(to app: NSRunningApplication?) {
        guard isFrontmost, let app, !app.isTerminated else { return }
        given = (app, .now)
        NSApp.yieldActivation(to: app)
        app.activate(from: .current, options: [])
    }

    // MARK: - 刚还出去又要用

    /// 最近一次把前台还给了谁。系统要过一会儿才真的切过去
    private static var given: (app: NSRunningApplication, at: ContinuousClock.Instant)?

    private static var recentlyGiven: NSRunningApplication? {
        guard let given, .now - given.at < .milliseconds(500) else { return nil }
        return given.app
    }

    /// 刚关掉钉图、刚取消截图就马上再截：上一次还前台这时才生效，新的选区界面一打开就丢了前台。
    /// 不是用户切走的，拿回来接着截，不取消
    static func takeBackIfLate() -> Bool {
        guard recentlyGiven != nil else { return false }
        NSApp.takeFront()
        return true
    }

    // MARK: - 窗口关掉以后

    /// 最近一个在前台的别的 App
    private static var lastOtherApp: NSRunningApplication?
    /// 切到前台的次数：关窗的同时又开了新窗口时，靠它知道不用还了
    fileprivate static var takes = 0

    /// 启动时开始记「最近在用哪个 App」
    static func startTracking() {
        let frontmost = NSWorkspace.shared.frontmostApplication
        if frontmost != .current { lastOtherApp = frontmost }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { if app != .current { lastOtherApp = app } }
        }
    }

    /// 钉图、编辑窗口、录屏预览、设置窗口关掉时调用：Velos 没有别的窗口在用，就把前台还给原来的 App，接着打字不用再点一下。
    /// 菜单栏 App 关掉最后一个窗口后仍占着前台，系统不会自己换回去
    static func returnAfterClosing(_ window: NSWindow) {
        // 键盘已经在别的窗口（编辑窗口里点「钉图」：新钉的那张已经接过去了）
        if let key = NSApp.keyWindow, key !== window { return }
        let taken = takes
        DispatchQueue.main.async {   // 等窗口关完、系统选好下一个焦点窗口
            guard takes == taken else { return }   // 紧接着又打开了别的窗口
            // 接过焦点的是编辑窗口这类：还在用 Velos。是另一张钉图：它只是贴在屏幕上，不算
            if let key = NSApp.keyWindow, !(key is PinWindow) { return }
            giveFront(to: lastOtherApp)
        }
    }
}
