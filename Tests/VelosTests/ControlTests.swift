import AppKit
import SwiftUI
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
        panel.addGroup(first.map { ($0, GlassPanel.buttonWidth) })
        panel.addGroup(second.map { ($0, GlassPanel.controlHeight) })
        panel.addButton(done)
        #expect(panel.pieces.count == 2)   // 「完成」自己就是一块玻璃
        // 选中的胶囊和玻璃两头的圆弧同心：离上下和离两头一样远
        #expect(first[0].frame.minX == first[0].frame.minY && panel.pieces[0].maxX - first[2].frame.maxX == first[0].frame.minY)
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

    @Test func 拉条_按在圆钮上不跳_按在轨道上滑过去() throws {
        let slider = SizeSlider(frame: CGRect(x: 0, y: 0, width: SizeSlider.width, height: 34))
        slider.configure(title: "粗细", range: 1...40)
        slider.value = 20
        slider.layoutSubtreeIfNeeded()
        let knob = try #require(slider.subviews.compactMap { $0 as? SlidingSelection }.first)
        let start = CGPoint(x: knob.frame.midX + 6, y: 17)
        slider.mouseDown(with: try click(.leftMouseDown, start))
        #expect(slider.value == 20 && knob.isHeld)              // 按在圆钮偏右的地方：不动，圆钮鼓起来
        slider.mouseDragged(with: try click(.leftMouseDragged, CGPoint(x: 400, y: 17)))
        #expect(slider.value == 40)
        slider.mouseUp(with: try click(.leftMouseUp, CGPoint(x: 400, y: 17)))
        #expect(!knob.isHeld)
        let far = knob.frame
        try press(slider, from: CGPoint(x: 0, y: 17), to: CGPoint(x: 0, y: 17))
        #expect(slider.value == 1 && knob.frame.minX < far.minX)
        #expect(slider.hitTest(CGPoint(x: knob.frame.midX, y: 17)) === slider)
    }

    @Test func 开关_点一下_拖过半_拖不到半() throws {
        let toggle = LiquidSwitch()
        toggle.layoutSubtreeIfNeeded()
        var changes = 0
        toggle.action = { changes += 1; toggle.set(!toggle.isOn, animated: true) }
        let left = CGPoint(x: 10, y: 11), right = CGPoint(x: 34, y: 11)
        try press(toggle, from: left, to: left)
        #expect(toggle.isOn && changes == 1)
        try press(toggle, from: right, to: left)                          // 拖到另一头
        #expect(!toggle.isOn && changes == 2)
        try press(toggle, from: left, to: CGPoint(x: 15, y: 11))          // 只拖了一点：弹回去
        #expect(!toggle.isOn && changes == 2 && toggle.debugKnob.frame.minX == 2)
        toggle.isEnabled = false
        try press(toggle, from: left, to: left)
        #expect(changes == 2)
    }

    @Test func 小箭头紧挨着图标_各点各的() throws {
        let button = ToolbarButton(image: nil, help: "马赛克")
        var chosen = 0, opened = 0
        button.action = { chosen += 1 }
        button.addArrow(help: "选择") { opened += 1 }
        let bar = GlassPanel(blending: .withinWindow)
        bar.addGroup([(button, ToolbarButton.widthWithArrow)])
        bar.layoutSubtreeIfNeeded(); button.layoutSubtreeIfNeeded()
        let arrow = try #require(button.arrow)
        // 图标大约 18 点宽，在左边 40 点的正中间；箭头的中心离它的右边不超过 14 点
        #expect(arrow.frame.midX - (GlassPanel.buttonWidth / 2 + 9) <= 14)
        #expect(bar.hitTest(bar.convert(CGPoint(x: 20, y: 17), from: button)) === button)
        #expect(bar.hitTest(bar.convert(CGPoint(x: arrow.frame.midX, y: 17), from: button)) === arrow)
        #expect(button.accessibilityPerformPress() && arrow.accessibilityPerformPress())
        #expect(chosen == 1 && opened == 1)
        #expect(button.accessibilityChildren()?.first as? ToolbarButton === arrow)
    }

    @Test func 鼠标放上去只变亮_不会动() throws {
        let button = PillButton(title: "完成", symbol: "checkmark", color: Palette.accent, help: "")
        button.frame = CGRect(x: 0, y: 0, width: 80, height: 42)
        button.layoutSubtreeIfNeeded()
        let plate = try #require(button.subviews.compactMap { $0 as? GlassPlate }.first)
        func layers(_ layer: CALayer) -> [CALayer] { [layer] + (layer.sublayers ?? []).flatMap(layers) }
        func light() -> Float { let c = plate.color.glassVector; return c.x + c.y + c.z }
        let normal = light(), frame = plate.frame
        button.mouseEntered(with: NSEvent())
        #expect(light() > normal)
        button.mouseDown(with: NSEvent())
        #expect(light() < normal)
        let all = layers(try #require(button.layer))
        #expect(plate.frame == frame && all.allSatisfy { CATransform3DIsIdentity($0.transform) && $0.animationKeys() == nil })
        button.mouseUp(with: NSEvent()); button.mouseExited(with: NSEvent())
        #expect(plate.color == Palette.accent)
    }

    @Test func 边框里面一点颜色都没有() throws {
        guard LiquidGlassRenderer.shared != nil else { return }   // 没有 Metal 的机器
        for (scale, radius) in [(CGFloat(1), CGFloat(4)), (2, 4), (2, 24), (2, 0)] {
            let size = CGSize(width: 90, height: 70), thickness: CGFloat = 4
            let context = try #require(CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                                 space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.scaleBy(x: scale, y: scale)
            let layer = GlassImage.makeLayer()
            GlassImage.showFrame(in: layer, around: CGRect(origin: .zero, size: size), thickness: thickness, radius: radius, scale: scale, color: Palette.accent)
            layer.render(in: context)
            let picture = NSBitmapImageRep(cgImage: try #require(context.makeImage()))
            func alpha(_ x: CGFloat, _ y: CGFloat) -> CGFloat { picture.colorAt(x: Int(x * scale), y: Int(y * scale))?.alphaComponent ?? -1 }
            // 边框的正中间有颜色；里面紧挨着边框的第一个像素开始就是空的
            #expect(alpha(45, 2) > 0.5 && alpha(2, 35) > 0.5 && alpha(88, 35) > 0.5 && alpha(45, 68) > 0.5, "\(scale) \(radius)")
            for point in [(45.0, 4.0), (4, 35), (85.5, 35), (45, 65.5), (45, 35)] {
                #expect(alpha(point.0, point.1) == 0, "\(scale) \(radius) \(point)")
            }
        }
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

    @Test func 面板从按钮里长出来_正好停住_关上缩回去() {
        defer { Motion.debugReduced = nil }
        Motion.debugReduced = false
        let host = NSView(frame: CGRect(x: 0, y: 0, width: 600, height: 400))
        func open(at y: CGFloat, below: Bool) -> (menu: GlassMenu, button: CGRect) {
            let button = CGRect(x: 280, y: y, width: 52, height: 34), bar = CGRect(x: 100, y: y - 4, width: 400, height: 42)
            let menu = GlassMenu(items: [.init(id: "a", title: "马赛克", isSelected: true), .init(id: "b", title: "模糊", isSelected: false)],
                                 blending: .withinWindow) { _ in }
            menu.present(in: host, from: button, avoiding: bar, below: below)
            #expect(!menu.frame.intersects(bar) && host.bounds.contains(menu.frame))
            return (menu, button.offsetBy(dx: -menu.frame.minX, dy: -menu.frame.minY))
        }
        let (menu, button) = open(at: 200, below: true)
        #expect(menu.frame.maxY < 200 && menu.debugPanelFrame == button)   // 在下面；从按钮的大小开始
        var tallest: CGFloat = 0
        for _ in 0..<60 {
            menu.debugAdvance(1.0 / 60)
            tallest = max(tallest, menu.debugPanelFrame.height)
        }
        #expect(menu.debugPanelFrame == menu.bounds && tallest <= button.maxY + 0.01)   // 最多拉长到按钮的上边，不会冲过头
        menu.close()
        #expect(!menu.isOpen && menu.superview == nil)   // 不在窗口里：不等动画
        #expect(open(at: 20, below: true).menu.frame.minY > 58)    // 下面放不下：上面
        #expect(open(at: 340, below: false).menu.frame.maxY < 340)   // 上面放不下：下面
    }

    @Test func 马赛克和模糊合成一个按钮_记住上次用的() {
        let before = ToolStyleMemory.cover
        defer { ToolStyleMemory.cover = before }
        ToolStyleMemory.cover = .mosaic
        let host = NSView(frame: CGRect(x: 0, y: 0, width: 1200, height: 600)), toolbar = AnnotationToolbar()
        var tool: AnnotationTool? = .pen
        func refresh() { toolbar.update(tool: tool, style: AnnotationStyle(), canUndo: false, canRedo: false) }
        toolbar.onSelectTool = { tool = $0; refresh() }
        host.addSubview(toolbar)
        toolbar.setFrameOrigin(CGPoint(x: 100, y: 300))
        toolbar.debugTapCover()
        #expect(tool == .mosaic && toolbar.popover == nil)            // 点按钮：直接选中，不展开
        toolbar.debugTapCover()
        #expect(tool == nil)                                          // 和别的工具一样，再点一次就不用了
        toolbar.debugToggleCoverMenu()
        #expect(tool == nil && toolbar.popover?.isOpen == true)       // 点小箭头：只展开
        toolbar.debugToggleCoverMenu()
        #expect(tool == nil && toolbar.popover == nil)
        toolbar.debugToggleCoverMenu()
        (toolbar.popover as? GlassMenu)?.debugChoose(1)
        #expect(tool == .blur && ToolStyleMemory.cover == .blur && toolbar.popover == nil)
        tool = .pen; refresh()
        toolbar.debugTapCover()
        #expect(tool == .blur)
        toolbar.debugToggleCoverMenu()
        toolbar.removeFromSuperview()
        #expect(toolbar.popover == nil)
    }

    @Test func 设置侧栏的选中块从上往下数() throws {
        let list = SelectionListView(rows: Text("一"), rowHeight: 36, index: 0)
        list.frame = CGRect(x: 0, y: 0, width: 160, height: 216)
        list.layoutSubtreeIfNeeded()
        let block = try #require(list.subviews.compactMap { $0 as? SlidingSelection }.first)
        #expect(!list.isFlipped && block.frame == CGRect(x: 0, y: 181, width: 160, height: 34))   // 玻璃按从下往上的坐标画
        list.update(rows: Text("二"), index: 3)
        #expect(block.frame == CGRect(x: 0, y: 73, width: 160, height: 34))
    }

    @Test func 停着的选中块是透明的玻璃_开关的圆钮接近纯白() throws {
        guard let renderer = LiquidGlassRenderer.shared else { return }   // 没有 Metal 的机器
        func middle(frost: CGFloat) throws -> CGFloat {
            let glass = CGRect(x: 0, y: 0, width: 40, height: 34)
            let image = try #require(renderer.image(LiquidGlassUniforms(selection: glass, in: glass.insetBy(dx: -12, dy: -12), scale: 2, press: 0, frost: frost)))
            #expect(image.width == 128 && image.height == 116)
            return try #require(NSBitmapImageRep(cgImage: image).colorAt(x: 64, y: 58)).alphaComponent
        }
        let selected = try middle(frost: GlassBead.frost), knob = try middle(frost: 0.94)
        #expect(selected > 0.35 && selected < 0.6 && knob > 0.9, "\(selected) \(knob)")
    }

    @Test func 选中的按钮下面垫着玻璃_由滑块来标的不垫() {
        let button = ToolbarButton(symbol: "circle", help: "圆")
        var bead: GlassBead? { button.subviews.compactMap { $0 as? GlassBead }.first }
        #expect(bead?.isHidden == true)
        button.isSelected = true
        #expect(bead?.isHidden == false && button.subviews.first === bead)   // 在图标下面
        button.drawsSelection = false
        #expect(bead?.isHidden == true)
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
