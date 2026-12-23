import Carbon.HIToolbox
import Foundation
import Testing
@testable import Velos

/// 绳上按空格看图：点按还是按住、能翻哪几张
@MainActor
@Suite struct ClotheslineSpaceKeyTests {
    /// 按下是第 100 秒，手指 0.12 秒后松开（点按）。电脑越慢，预览出来得越晚
    @Test(arguments: [0.02, 0.4, 1.5, 6.0]) func 点按_预览出来得再慢也一直开着(opening: TimeInterval) {
        #expect(!ClotheslineQuickLook.isHold(openedAt: 100 + opening, releasedAt: 100.12))
    }

    @Test func 按住看_松开就关() {
        #expect(ClotheslineQuickLook.isHold(openedAt: 100.4, releasedAt: 102))
        #expect(ClotheslineQuickLook.isHold(openedAt: 100.4, releasedAt: 100.4 + ClotheslineQuickLook.holdThreshold + 0.01))
    }

    /// 按了好一会儿、预览还没出来就松开了：还没看到，不能一出来就关
    @Test func 预览还没出来就松开_留着() {
        #expect(!ClotheslineQuickLook.isHold(openedAt: 101.5, releasedAt: 101))
    }

    private func entries(_ count: Int) -> [ScreenshotHistory.Entry] {
        (0..<count).map { .init(url: URL(fileURLWithPath: "/tmp/\($0).png"), date: Date(timeIntervalSince1970: Double($0)), scale: 2) }
    }

    @Test func 前面有一张坏了_看到的还是指着的那张() throws {
        let all = entries(5)
        let result = try #require(ClotheslineQuickLook.previewable(all, from: all[3]) { $0 == all[1] ? nil : $0.url })
        #expect(result.items.map(\.entry) == [all[0], all[2], all[3], all[4]])
        #expect(result.items[result.index].entry == all[3])
    }

    @Test func 指着的那张坏了或已经取下_打不开() {
        let all = entries(3)
        #expect(ClotheslineQuickLook.previewable(all, from: all[1]) { $0 == all[1] ? nil : $0.url } == nil)
        #expect(ClotheslineQuickLook.previewable([all[0], all[2]], from: all[1]) { $0.url } == nil)
    }
}

/// 没人用的组合键：⌃⌥⇧⌘F19
private let spareKey = Hotkey(keyCode: UInt32(kVK_F19), carbonModifiers: UInt32(controlKey | optionKey | shiftKey | cmdKey))

/// 借来的键（空格、Delete、⌘Z、Esc）：手指松开以后才还给系统，免得按住不放的重复按键漏给前面的 App。
/// 真的向系统借 spareKey，按下、松开是假装的
@MainActor
@Suite(.serialized, .enabled("系统允许注册快捷键") { await HotkeyManager.shared.canRegister(spareKey) })
struct BorrowedKeyTests {
    let manager = HotkeyManager.shared

    func borrow(onRelease: ((TimeInterval) -> Void)? = nil, _ press: @escaping () -> Void) throws -> UInt32 {
        try #require(manager.addTemporary(keyCode: Int(spareKey.keyCode), modifiers: spareKey.carbonModifiers, onRelease: onRelease, handler: press))
    }

    @Test func 按住不放只算一次_松开给出真正的时刻() throws {
        var presses = 0, released: TimeInterval?
        let number = try borrow(onRelease: { released = $0 }) { presses += 1 }
        for _ in 0..<3 { manager.debugTemporary(number, isPress: true) }
        manager.debugTemporary(number, isPress: false, at: 123.5)
        #expect(presses == 1 && released == 123.5)
        manager.debugTemporary(number, isPress: true)
        #expect(presses == 2)
        manager.debugTemporary(number, isPress: false)
        manager.removeTemporary(number)
        #expect(manager.debugTemporaryCount == 0 && manager.canRegister(spareKey))
    }

    /// 走一遍真的接收流程（事件只发给测试自己）
    private func send(_ kind: Int, to number: UInt32, at time: TimeInterval) throws {
        var created: EventRef?
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kind), time, 0, &created)
        let event = try #require(created)
        defer { ReleaseEvent(event) }
        var id = EventHotKeyID(signature: 0x5645_4C4F, id: number)
        SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                          MemoryLayout<EventHotKeyID>.size, &id)
        #expect(SendEventToEventTarget(event, GetApplicationEventTarget()) == noErr)
    }

    /// Velos 正忙、晚了半秒才轮到处理：给出的还是手指松开的时刻；系统给的时刻不像样（0）就算现在
    @Test func 处理得晚_给出的还是松开的时刻() throws {
        var presses = 0, released: TimeInterval = -1
        let number = try borrow(onRelease: { released = $0 }) { presses += 1 }
        let now = GetCurrentEventTime()
        try send(kEventHotKeyPressed, to: number, at: now - 0.62)
        try send(kEventHotKeyReleased, to: number, at: now - 0.5)
        #expect(presses == 1 && abs(released - (now - 0.5)) < 0.001)
        try send(kEventHotKeyPressed, to: number, at: 0)
        try send(kEventHotKeyReleased, to: number, at: 0)
        #expect(presses == 2 && released >= now)
        manager.removeTemporary(number)
    }

    @Test func 还按着就说不用了_松开才还_期间什么也不做() throws {
        var presses = 0
        var number: UInt32 = 0
        number = try borrow { presses += 1; manager.removeTemporary(number) }   // 按一下就用完了，例如 Delete 取下
        manager.debugTemporary(number, isPress: true)
        #expect(manager.debugTemporaryCount == 1)
        manager.debugTemporary(number, isPress: true)   // 按住不放的重复
        #expect(presses == 1)
        manager.debugTemporary(number, isPress: false)
        #expect(manager.debugTemporaryCount == 0 && manager.canRegister(spareKey))
    }

    @Test func 一直收不到松开_两秒后也还() async throws {
        let number = try borrow {}
        manager.debugTemporary(number, isPress: true)
        manager.removeTemporary(number)
        #expect(manager.debugTemporaryCount == 1)
        // 忙的电脑上定时会晚一点：最多等 10 秒
        for _ in 0..<100 where manager.debugTemporaryCount > 0 { try await Task.sleep(for: .milliseconds(100)) }
        #expect(manager.debugTemporaryCount == 0 && manager.canRegister(spareKey))
    }

    @Test func 还按着又要借_接着用_下一次按下才算() throws {
        var first = 0, second = 0
        let number = try borrow { first += 1 }
        manager.debugTemporary(number, isPress: true)
        manager.removeTemporary(number)
        let again = try borrow { second += 1 }
        #expect(again == number && manager.debugTemporaryCount == 1)
        manager.debugTemporary(again, isPress: true)    // 还是刚才按住的那一下
        manager.debugTemporary(again, isPress: false)
        #expect(first == 1 && second == 0 && manager.debugTemporaryCount == 1)
        manager.debugTemporary(again, isPress: true)
        manager.debugTemporary(again, isPress: false)
        #expect(second == 1)
        manager.removeTemporary(again)
        #expect(manager.debugTemporaryCount == 0)
    }
}
