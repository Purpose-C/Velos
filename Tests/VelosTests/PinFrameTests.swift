import AppKit
import Testing
@testable import Velos

/// 钉图默认的位置和大小：原始大小、钉在原位；比屏幕大才缩小
@MainActor
@Suite struct PinFrameTests {
    /// 一块 1440×900 点的屏幕，上面 32 点是菜单栏，下面 70 点是程序坞
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let visible = CGRect(x: 0, y: 70, width: 1440, height: 798)

    @Test func 普通截图原大小钉在原位() {
        let source = CGRect(x: 300, y: 200, width: 500, height: 300)
        #expect(PinManager.pinFrame(size: source.size, source: source, screen: screen, visible: visible) == source)
    }

    @Test func 很大的截图也是原大小只要在屏幕里() {
        // 以前超过屏幕 80% 就缩到 60%；现在只要放得下就原大小、原位
        let source = CGRect(x: 20, y: 80, width: 1300, height: 780)
        #expect(PinManager.pinFrame(size: source.size, source: source, screen: screen, visible: visible) == source)
        // 全屏截图：原大小盖满整块屏幕
        #expect(PinManager.pinFrame(size: screen.size, source: screen, screen: screen, visible: visible) == screen)
    }

    @Test func 比屏幕还大才缩小到正好放得下() {
        // 例如在更大的外接屏上截的图，钉到这块屏幕上
        let size = CGSize(width: 2880, height: 1800)
        let frame = PinManager.pinFrame(size: size, source: CGRect(origin: .zero, size: size), screen: screen, visible: visible)
        #expect(frame.width <= visible.width && frame.height <= visible.height && visible.contains(frame))
        #expect(abs(frame.width / frame.height - size.width / size.height) < 0.01)   // 长宽比不变
    }

    @Test func 长截图原宽度钉在原位只露出一段() {
        // 选区左上角在 (400, 800)，拼出来 600 × 5000 点
        let size = CGSize(width: 600, height: 5000)
        let source = CGRect(x: 400, y: 300, width: 600, height: 500)   // 开头那一屏的位置
        let frame = PinManager.pinFrame(size: size, source: source, screen: screen, visible: visible)
        #expect(frame.width == 600, "原宽度")
        #expect(frame.height <= (visible.height * 0.85).rounded() && frame.height > 500, "只露出一段：\(frame.height)")
        #expect(frame.minX == 400, "左边和原位对齐")
        #expect(visible.contains(frame), "\(frame)")
    }
}

/// 钉图缩放：不管什么形状，滚轮、拖角都能放大缩小
@MainActor
@Suite struct PinZoomTests {
    private let visible = CGRect(x: 0, y: 70, width: 1710, height: 1003)

    /// 不显示到屏幕上，直接把滚轮事件交给它
    private func pin(_ width: Int, _ height: Int) throws -> (window: PinWindow, view: PinView) {
        let context = CGContext(data: nil, width: width * 2, height: height * 2, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)
        let image = try #require(context?.makeImage())
        let size = CGSize(width: width, height: height)
        let source = CGRect(x: 300, y: 300, width: width, height: min(height, 700))
        let frame = PinManager.pinFrame(size: size, source: source, screen: CGRect(x: 0, y: 0, width: 1710, height: 1107), visible: visible)
        let window = PinWindow(capture: CapturedImage(image: image, scale: 2, sourceRect: frame), image: image, frame: frame,
                               longAxis: PinView.longAxis(for: size, visible: visible.size))
        let view = try #require(window.contentView as? PinView)
        view.layout()
        return (window, view)
    }

    private func scroll(_ view: PinView, _ amount: Int32, option: Bool = false) throws {
        let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: amount, wheel2: 0, wheel3: 0))
        event.flags = option ? .maskAlternate : []
        for _ in 0..<6 {
            view.scrollWheel(with: try #require(NSEvent(cgEvent: event)))
            view.layout()
        }
    }

    // 普通、一行字、很矮、很窄、扁、小图标、短的长条
    @Test(arguments: [(600, 400), (500, 24), (300, 15), (14, 300), (700, 200), (16, 16), (200, 600)])
    func 整张露着的图_滚轮能放大再缩回来(width: Int, height: Int) throws {
        let (window, view) = try pin(width, height), before = window.frame.size
        try scroll(view, 10)
        let bigger = window.frame.size
        #expect(bigger.width > before.width && bigger.height > before.height)
        #expect(abs(bigger.width / bigger.height / (before.width / before.height) - 1) < 0.06)   // 比例不变（尺寸取整有一点误差）
        try scroll(view, -10)
        #expect(abs(window.frame.width - before.width) <= 1 && abs(window.frame.height - before.height) <= 1)
    }

    @Test(arguments: [(500, 24), (300, 15), (14, 300), (16, 16)])
    func 小图拖角跟着手走_不会一下跳大(width: Int, height: Int) throws {
        let (window, view) = try pin(width, height), before = window.frame.size
        view.debugResize(.bottomRight, by: CGSize(width: 4, height: -4))
        // 看长边：短边只有十几点时，按比例只多出零点几点，取整后看不出来
        #expect(max(window.frame.width, window.frame.height) > max(before.width, before.height))
        #expect(window.frame.width <= before.width + 5 && window.frame.height <= before.height + 5)
    }

    @Test func 长截图_滚轮翻看_按住Option缩放() throws {
        let (window, view) = try pin(400, 3000), before = window.frame.size
        try scroll(view, -10)
        #expect(window.frame.size == before && view.debugScrollOffset > 0)
        try scroll(view, 10, option: true)
        #expect(window.frame.width > before.width)
    }

    @Test func 一直缩小也停在看得见的大小() throws {
        for (width, height) in [(600, 400), (500, 24), (16, 16)] {
            let (window, view) = try pin(width, height)
            for _ in 0..<20 { try scroll(view, -30) }
            #expect(min(window.frame.width, window.frame.height) >= CGFloat(min(20, width, height)) - 1)
            try scroll(view, 10)   // 缩到底以后还能放大
            #expect(min(window.frame.width, window.frame.height) > CGFloat(min(20, width, height)))
        }
    }
}
