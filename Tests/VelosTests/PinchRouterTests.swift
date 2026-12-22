import AppKit
import Testing
@testable import Velos

/// 触控板捏合：送给哪张钉图、什么时候借前台、什么时候还（事件都在程序里造，不发给系统）
@MainActor
@Suite struct PinchRouterTests {
    /// 记下借、还、不还了几次
    final class Ledger {
        var borrowed = 0, returned = 0, kept = 0
        var onLost: (() -> Void)?
    }

    private func makePin() throws -> PinWindow {
        let context = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)
        let image = try #require(context?.makeImage()), frame = CGRect(x: 300, y: 300, width: 200, height: 150)
        let pin = PinWindow(capture: CapturedImage(image: image, scale: 2, sourceRect: frame), image: image, frame: frame, longAxis: nil)
        pin.contentView?.layout()
        return pin
    }

    private func router(_ ledger: Ledger, over pin: @escaping () -> PinWindow?) -> PinchRouter {
        PinchRouter(pinUnderPointer: pin) { _, onLost in
            ledger.borrowed += 1
            ledger.onLost = onLost
            return .init(giveBack: { ledger.returned += 1 }, keep: { ledger.kept += 1 })
        }
    }

    private enum Phase: Int64 { case began = 1, changed = 2, ended = 4 }

    private func pinch(_ amount: Double, _ phase: Phase) throws -> NSEvent {
        let event = try #require(CGEvent(source: nil))
        event.type = try #require(CGEventType(rawValue: 29))   // 触控板手势
        event.setIntegerValueField(try #require(CGEventField(rawValue: 110)), value: 8)   // 其中的缩放
        event.setDoubleValueField(try #require(CGEventField(rawValue: 113)), value: amount)
        event.setIntegerValueField(try #require(CGEventField(rawValue: 132)), value: phase.rawValue)
        let made = try #require(NSEvent(cgEvent: event))
        try #require(made.type == .magnify)
        return made
    }

    /// 等到条件成立（最多 3 秒）：不掐秒表，机器慢也不会误判
    private func wait(until done: () -> Bool) async {
        for _ in 0..<300 where !done() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    /// 让主线程在某种状态下转一会儿（菜单开着时系统就是这样转的）。
    /// 期间别的测试插不进来：机器再慢，过去的时间也差不多就是这么久
    func spin(_ mode: RunLoop.Mode, until done: () -> Bool, atMost seconds: TimeInterval) {
        let end = Date(timeIntervalSinceNow: seconds)
        while !done(), Date() < end { _ = RunLoop.main.run(mode: mode, before: Date(timeIntervalSinceNow: 0.02)); usleep(2000) }
    }

    @Test func 捏合放大缩小指针下面的钉图() throws {
        let pin = try makePin(), router = router(Ledger()) { pin }
        #expect(router.handle(try pinch(0, .began)))
        #expect(router.handle(try pinch(0.5, .changed)))
        #expect(pin.frame.width == 300)
        #expect(router.handle(try pinch(-0.5, .changed)))
        #expect(router.handle(try pinch(0, .ended)))
        #expect(pin.frame.width == 150)
    }

    @Test func 一次捏合从头到尾给同一张() throws {
        let first = try makePin(), second = try makePin()
        var under: PinWindow? = first
        let router = router(Ledger()) { under }
        _ = router.handle(try pinch(0, .began))
        under = second   // 缩小后指针到了别的钉图上
        _ = router.handle(try pinch(0.5, .changed))
        _ = router.handle(try pinch(0, .ended))
        #expect(first.frame.width == 300 && second.frame.width == 200)
        _ = router.handle(try pinch(0, .began))
        _ = router.handle(try pinch(0.5, .changed))
        #expect(second.frame.width == 300)
    }

    @Test func 不在钉图上的捏合不碰_留给编辑窗口() throws {
        let pin = try makePin()
        var under: PinWindow?
        let router = router(Ledger()) { under }
        #expect(!router.handle(try pinch(0, .began)))
        under = pin
        #expect(!router.handle(try pinch(0.5, .changed)))
        #expect(pin.frame.width == 200)
    }

    @Test func 手指放上来就借前台_捏完才还() async throws {
        let pin = try makePin(), ledger = Ledger(), router = router(ledger) { pin }
        router.fingers(.mayBegin, on: pin)
        #expect(ledger.borrowed == 1)
        router.fingers(.cancelled, on: pin)   // 变成捏合时，系统先说滚动取消
        _ = router.handle(try pinch(0, .began))
        spin(.default, until: { false }, atMost: 0.5)   // 捏得比较久
        #expect(ledger.returned == 0)
        _ = router.handle(try pinch(0, .ended))
        await wait { ledger.returned == 1 }
        #expect(ledger.returned == 1 && ledger.borrowed == 1)
    }

    @Test func 连着捏几下只借一次() async throws {
        let pin = try makePin(), ledger = Ledger(), router = router(ledger) { pin }
        for _ in 0..<3 {
            router.fingers(.mayBegin, on: pin)
            router.fingers(.cancelled, on: pin)
            _ = router.handle(try pinch(0, .began))
            _ = router.handle(try pinch(0, .ended))
        }
        await wait { ledger.returned == 1 }
        #expect(ledger.borrowed == 1 && ledger.returned == 1)
    }

    @Test func 右键菜单开着时不还_关上才还() throws {
        let pin = try makePin(), ledger = Ledger(), router = router(ledger) { pin }
        router.fingers(.mayBegin, on: pin)
        router.giveBack(after: 0.05)
        spin(.eventTracking, until: { false }, atMost: 0.3)
        #expect(ledger.returned == 0)
        spin(.default, until: { ledger.returned == 1 }, atMost: 3)
        #expect(ledger.returned == 1)
    }

    @Test func 借着前台时按键_马上还回去_不当成钉图的快捷键() async throws {
        let pin = try makePin(), ledger = Ledger(), router = router(ledger) { pin }
        let escape = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                   context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                                   isARepeat: false, keyCode: 53))
        #expect(!router.handle(escape))   // 没借：照常交给钉图（Esc 关掉它）
        router.fingers(.mayBegin, on: pin)
        #expect(router.handle(escape))
        await wait { ledger.returned == 1 }
        #expect(ledger.returned == 1)
    }

    @Test func 借来的焦点不算选中_不亮边框() throws {
        let pin = try makePin(), view = try #require(pin.contentView as? PinView)
        pin.isBorrowed = true
        pin.becomeKey()
        #expect(!view.isSelected)
        pin.isBorrowed = false
        pin.becomeKey()
        #expect(view.isSelected)
    }

    @Test func 点了钉图或自己切走_就不还了() async throws {
        let pin = try makePin(), ledger = Ledger(), router = router(ledger) { pin }
        router.fingers(.mayBegin, on: pin)
        router.keepFocus()
        router.fingers(.mayBegin, on: pin)
        ledger.onLost?()
        try await Task.sleep(for: .milliseconds(500))
        #expect(ledger.borrowed == 2 && ledger.kept == 2 && ledger.returned == 0)
    }
}
