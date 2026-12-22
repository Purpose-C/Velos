import AppKit
import Testing
@testable import Velos

/// 自己画的按钮、拉条：手感要和系统的一样（事件都在程序里造，不发给系统）
@MainActor
@Suite(.serialized) struct ControlTests {
    private func click(_ type: NSEvent.EventType, _ point: CGPoint) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                        context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    private func press(_ control: PanelControl, from start: CGPoint, to end: CGPoint) throws {
        control.mouseDown(with: try click(.leftMouseDown, start))
        control.mouseDragged(with: try click(.leftMouseDragged, end))
        control.mouseUp(with: try click(.leftMouseUp, end))
    }

    /// 滚动：precise 是触控板（点），不是就是滚轮（格）。正数往上
    private func scroll(_ up: Int32, right: Int32 = 0, precise: Bool, phase: Int64 = 0, momentum: Int64 = 0) throws -> NSEvent {
        let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: precise ? .pixel : .line, wheelCount: 2,
                                         wheel1: up, wheel2: -right, wheel3: 0))
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
        let made = try #require(NSEvent(cgEvent: event))
        try #require(made.hasPreciseScrollingDeltas == precise)
        return made
    }

    private let inside = CGPoint(x: 16, y: 16), outside = CGPoint(x: 80, y: 16)

    @Test func 按住拖出去弹起_拖回来按下_在里面松手才算() throws {
        let button = ToolbarButton(symbol: "pin", help: "钉")
        button.frame = CGRect(x: 0, y: 0, width: 32, height: 32)
        var clicks = 0
        button.action = { clicks += 1 }
        button.mouseDown(with: try click(.leftMouseDown, inside))
        #expect(button.isPressed)
        button.mouseDragged(with: try click(.leftMouseDragged, outside))
        #expect(!button.isPressed)
        button.mouseDragged(with: try click(.leftMouseDragged, inside))
        #expect(button.isPressed)
        button.mouseUp(with: try click(.leftMouseUp, inside))
        #expect(!button.isPressed && clicks == 1)
        try press(button, from: inside, to: outside)
        #expect(clicks == 1)
        button.isEnabled = false
        try press(button, from: inside, to: inside)
        #expect(clicks == 1 && !button.isPressed)
    }

    @Test func 藏起来的按钮点不到() {
        let bar = NSView(frame: CGRect(x: 0, y: 0, width: 100, height: 40))
        let button = ToolbarButton(symbol: "pin", help: "钉")
        button.frame = CGRect(x: 0, y: 0, width: 32, height: 32)
        bar.addSubview(button)
        #expect(bar.hitTest(inside) === button)
        button.isHidden = true
        #expect(bar.hitTest(inside) === bar)
    }

    @Test func 工具栏_按钮都落在自己那块玻璃上_块和块之间空开() {
        let panel = GlassPanel(blending: .withinWindow)
        let first = (0..<3).map { _ in ToolbarButton(symbol: "pin", help: "钉") }
        let second = [ToolbarButton(symbol: "xmark", help: "取消")]
        let done = PillButton(title: "完成", symbol: "checkmark", color: Palette.accent, help: "完成")
        panel.addGroup(first.map { ($0, GlassPanel.controlHeight) })
        panel.addGroup(second.map { ($0, GlassPanel.controlHeight) })
        panel.addButton(done)
        #expect(panel.pieces.count == 2)   // 「完成」自己就是一块玻璃
        #expect(first.allSatisfy { panel.pieces[0].contains($0.frame) } && second.allSatisfy { panel.pieces[1].contains($0.frame) })
        #expect(panel.pieces[1].minX == panel.pieces[0].maxX + GlassPanel.gap && done.frame.minX == panel.pieces[1].maxX + GlassPanel.gap)
        #expect(panel.frame.size == CGSize(width: done.frame.maxX, height: GlassPanel.barHeight))
    }

    @Test func 分段选择_点哪段选哪段() throws {
        let pill = SegmentedPill(titles: ["30", "60"], help: "帧率")
        pill.frame = CGRect(x: 0, y: 0, width: 76, height: 32)
        var picked: [Int] = []
        pill.onSelect = { picked.append($0) }
        try press(pill, from: CGPoint(x: 60, y: 16), to: CGPoint(x: 60, y: 16))
        try press(pill, from: CGPoint(x: 10, y: 16), to: CGPoint(x: 10, y: 16))
        try press(pill, from: CGPoint(x: 10, y: 16), to: CGPoint(x: 200, y: 16))   // 拖出去松手：不算
        #expect(picked == [1, 0])
    }

    @Test func 拉条_滚轮一格一步_触控板按距离_惯性不算() throws {
        let slider = SizeSlider()
        slider.configure(title: "粗细", range: 1...40)
        slider.value = 10
        slider.scrollWheel(with: try scroll(1, precise: false))
        #expect(slider.value == 11)
        slider.scrollWheel(with: try scroll(-1, precise: false))
        #expect(slider.value == 10)
        // 触控板上移动 24 点：走 3 步，不管分成多少个事件
        slider.scrollWheel(with: try scroll(4, precise: true, phase: 1))
        for _ in 0..<5 { slider.scrollWheel(with: try scroll(4, precise: true, phase: 2)) }
        #expect(slider.value == 13)
        // 往右也是变大
        for _ in 0..<2 { slider.scrollWheel(with: try scroll(0, right: 8, precise: true, phase: 2)) }
        #expect(slider.value == 15)
        for _ in 0..<20 { slider.scrollWheel(with: try scroll(30, precise: true, momentum: 2)) }
        #expect(slider.value == 15)
    }

    @Test func 旁白读得出名字_按得动() {
        let button = ToolbarButton(symbol: "pin", help: "钉在屏幕上")
        var clicks = 0
        button.action = { clicks += 1 }
        #expect(button.isAccessibilityElement() && button.accessibilityRole() == .button && button.accessibilityLabel() == "钉在屏幕上")
        #expect(button.accessibilityPerformPress() && clicks == 1)
        button.isEnabled = false
        #expect(!button.accessibilityPerformPress() && clicks == 1)
        let slider = OpacitySlider()
        #expect(slider.accessibilityRole() == .slider && slider.accessibilityLabel() == "不透明度" && slider.accessibilityValue() as? String == "100%")
        #expect(slider.accessibilityPerformDecrement() && slider.accessibilityValue() as? String == "95%")
    }

    @Test func 减弱动态效果时直接到位() {
        defer { Motion.debugReduced = nil }
        let slot = CGRect(x: 100, y: 5, width: 32, height: 32)
        Motion.debugReduced = false
        let moving = SlidingSelection()
        moving.move(to: CGRect(x: 0, y: 5, width: 32, height: 32), animated: false)
        moving.move(to: slot)
        #expect(moving.debugIsMoving && moving.frame == slot)   // 位置已经定了，正在滑过去
        Motion.debugReduced = true
        let still = SlidingSelection()
        still.move(to: CGRect(x: 0, y: 5, width: 32, height: 32), animated: false)
        still.move(to: slot)
        #expect(!still.debugIsMoving && still.frame == slot)
    }

    @Test func 主菜单_常用快捷键都在_没有程序坞图标时不给隐藏() {
        func keys(_ menu: NSMenu) -> [String] { menu.items.flatMap { $0.submenu?.items ?? [] }.map(\.keyEquivalent).filter { !$0.isEmpty } }
        #expect(Set(keys(AppDelegate.makeMainMenu())) == [",", "q", "z", "x", "c", "v", "a", "m", "w"])
        #expect(keys(AppDelegate.makeMainMenu(isRegularApp: true)).contains("h"))
    }
}
