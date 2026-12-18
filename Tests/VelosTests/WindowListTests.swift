import CoreGraphics
import Testing
@testable import Velos

/// 点窗口截图：认出来的要是鼠标下面的那个 App 窗口
@Suite @MainActor struct WindowListTests {
    private let screen = CGRect(x: 0, y: 0, width: 1710, height: 1107)

    @Test func 程序坞铺满屏幕的透明窗口不算窗口() {
        #expect(WindowList.isScreenOverlay(screen, layer: 20, screens: [screen]))
        #expect(!WindowList.isScreenOverlay(CGRect(x: 0, y: 1073, width: 1710, height: 34), layer: 24, screens: [screen]))   // 菜单栏
        #expect(!WindowList.isScreenOverlay(CGRect(x: 600, y: 400, width: 400, height: 300), layer: 3, screens: [screen]))    // 浮动面板
        #expect(!WindowList.isScreenOverlay(screen, layer: 0, screens: [screen]))                                              // 全屏的 App
    }

    @Test func 第二块屏幕上的浮层也跳过() {
        let second = CGRect(x: 1710, y: 0, width: 1920, height: 1080)
        #expect(WindowList.isScreenOverlay(second, layer: 20, screens: [screen, second]))
    }
}
