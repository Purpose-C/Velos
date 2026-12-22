import AppKit

/// 盖在屏幕上的透明浮窗，录屏、长截图、晾衣绳、小提示都用它：
/// 没有边框，每个桌面和全屏 App 上都在，Velos 退到后台也不消失，不抢焦点；投影由里面的内容自己画
class ScreenPanel: NSPanel {
    init(frame: CGRect = .zero, level: NSWindow.Level = .statusBar) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.level = level
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
