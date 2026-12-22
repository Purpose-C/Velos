import AppKit

/// 覆盖整块屏幕的选区遮罩窗口（每块屏幕一个）。
/// 用「不激活」的面板：一出现就能直接接收键盘，不用等 Velos 切到前台（那要几毫秒，见 FrontmostAppGuard）。
final class OverlayWindow: ScreenPanel {
    weak var handler: OverlayEventHandler?

    init(screen: NSScreen) {
        // 高于菜单栏、程序坞和普通弹出菜单。
        // 注意：不能再设置 isFloatingPanel —— 它会把层级悄悄改回普通浮动层级（低于程序坞和菜单栏）
        super.init(frame: screen.frame, level: .screenSaver)
        setFrame(screen.frame, display: false)
        acceptsMouseMovedEvents = true
        isMovable = false
        // 录屏选区的遮罩大部分是透明的：显式声明接收鼠标事件，透明区域（选区内部）也能拖动和调整
        ignoresMouseEvents = false
    }

    override var canBecomeKey: Bool { true }

    /// 少数按键（⌥A、⌘S）在任何情况下都由截图界面处理，即使焦点在文字输入框里
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let handler, handler.overlayShouldIntercept(event) {
            _ = handler.overlayKeyDown(event)
            return
        }
        super.sendEvent(event)
    }

    override func keyDown(with event: NSEvent) {
        // 未处理的按键直接吞掉：不传给系统，也不发出提示音
        _ = handler?.overlayKeyDown(event)
    }

    override func keyUp(with event: NSEvent) {
        handler?.overlayKeyUp(event)
    }

    override func resignKey() {
        super.resignKey()
        handler?.overlayDidResignKey()
    }
}
