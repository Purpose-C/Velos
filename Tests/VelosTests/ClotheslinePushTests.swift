import CoreGraphics
import Testing
@testable import Velos

/// 按住键把鼠标推到屏幕顶，晾衣绳放下来：什么时候算推到顶了
@Suite struct ClotheslinePushTests {
    private let screen = CGRect(x: 0, y: 0, width: 1710, height: 1107)
    private let middle = CGPoint(x: 800, y: 500), top = CGPoint(x: 800, y: 1107)

    @Test func 按着键推到顶才放下来() {
        var push = TopEdgePush()
        #expect(push.update(to: middle, held: true, at: 0, screens: [screen]) == nil)
        #expect(push.update(to: CGPoint(x: 800, y: 1060), held: true, at: 0.1, screens: [screen]) == nil)   // 差一点没到
        #expect(push.update(to: top, held: false, at: 0.2, screens: [screen]) == nil)                       // 没按键
        #expect(push.update(to: middle, held: true, at: 0.3, screens: [screen]) == nil)
        #expect(push.update(to: top, held: true, at: 0.4, screens: [screen]) == 0)
    }

    /// 顶在最上面不动、不松开键：只算一次，不然绳子收起来又会马上掉下来
    @Test func 推一次只算一次() {
        var push = TopEdgePush()
        #expect(push.update(to: top, held: true, at: 0, screens: [screen]) == 0)
        #expect(push.update(to: top, held: true, at: 0.1, screens: [screen]) == nil)
        #expect(push.update(to: CGPoint(x: 900, y: 1106), held: true, at: 0.2, screens: [screen]) == nil)   // 沿着上沿挪
        #expect(push.update(to: middle, held: true, at: 0.3, screens: [screen]) == nil)
        #expect(push.update(to: top, held: true, at: 0.4, screens: [screen]) == 0)                          // 离开再推
    }

    /// 先推到顶再按键也行；但鼠标早就停在那里了，这时按 ⌥A 截图，绳子不该掉下来
    @Test func 先到顶再按键() {
        var push = TopEdgePush()
        #expect(push.update(to: top, held: false, at: 0, screens: [screen]) == nil)
        #expect(push.update(to: top, held: true, at: TopEdgePush.patience - 0.1, screens: [screen]) == 0)
        #expect(push.update(to: top, held: false, at: 10, screens: [screen]) == nil)
        #expect(push.update(to: top, held: true, at: 11, screens: [screen]) == nil)
        #expect(push.update(to: CGPoint(x: 805, y: 1107), held: true, at: 11.1, screens: [screen]) == 0)    // 又动了：是在推
    }

    @Test func 拖着东西到顶不算_松开也不算() {
        var push = TopEdgePush()
        #expect(push.update(to: top, held: true, dragging: true, at: 0, screens: [screen]) == nil)
        #expect(push.update(to: top, held: true, at: 0.1, screens: [screen]) == nil)
        #expect(push.update(to: middle, held: true, at: 0.2, screens: [screen]) == nil)
        #expect(push.update(to: top, held: true, at: 0.3, screens: [screen]) == 0)
    }

    /// 两块屏幕左右并排、高低不一样（外接的在左边、高一些）：推到哪块的顶，就放在哪块
    @Test func 左右并排_各算各的() {
        let screens = [screen, CGRect(x: -2560, y: 162, width: 2560, height: 1440)]
        var push = TopEdgePush()
        #expect(push.update(to: CGPoint(x: -100, y: 1602), held: true, at: 0, screens: screens) == 1)
        #expect(push.update(to: CGPoint(x: -100, y: 1107), held: true, at: 0.1, screens: screens) == nil)   // 和右边那块的顶一样高，但不在它上面
        #expect(push.update(to: top, held: true, at: 0.2, screens: screens) == 0)
    }

    /// 上下叠着：下面那块的顶上没有东西挡着，鼠标一下就冲到上面那块去了，也算推到了下面那块的顶
    @Test func 上下叠着_冲过去也算() {
        let screens = [screen, CGRect(x: -400, y: 1107, width: 2560, height: 1440)]
        var push = TopEdgePush()
        #expect(push.update(to: middle, held: true, at: 0, screens: screens) == nil)
        #expect(push.update(to: CGPoint(x: 820, y: 1400), held: true, at: 0.1, screens: screens) == 0)
        #expect(push.update(to: CGPoint(x: 820, y: 1800), held: true, at: 0.2, screens: screens) == nil)    // 在上面那块里走动
        #expect(push.update(to: middle, held: true, at: 0.3, screens: screens) == nil)                      // 往下回来
        // 从下面那块的侧面出去，没有经过它的顶
        #expect(push.update(to: CGPoint(x: 1700, y: 500), held: true, at: 0.4, screens: screens) == nil)
        #expect(push.update(to: CGPoint(x: 2100, y: 1200), held: true, at: 0.5, screens: screens) == nil)
    }

    /// 存在设置文件里的名字不能改：2.8 以前选过的键要认得
    @Test func 四个键() {
        #expect(ClotheslineModifier.allCases.map(\.rawValue) == ["control", "option", "shift", "command"])
        #expect(ClotheslineModifier.allCases.map(\.symbol) == ["⌃", "⌥", "⇧", "⌘"])
        #expect(Set(ClotheslineModifier.allCases.map(\.flag.rawValue)).count == 4)
    }
}
