import AppKit
import SwiftUI

/// 系统设置里打开「减弱动态效果」时：不弹、不晃、不飞，只淡入淡出或直接到位
@MainActor
enum Motion {
    static var isReduced: Bool {
        #if DEBUG
        if let debugReduced { return debugReduced }
        #endif
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// 平时用 animation（多半带回弹）；减弱动态效果时换成平滑的一小段
    static func animation(_ animation: Animation) -> Animation {
        isReduced ? .easeOut(duration: 0.2) : animation
    }

    /// 选中块滑到新位置：一下子出发、慢慢停下，不回弹（工具栏、设置窗口共用）
    static let slideDuration = 0.32
    static let slideCurve = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
    static var slide: Animation? { isReduced ? nil : .timingCurve(0.2, 0.9, 0.3, 1, duration: slideDuration) }

    #if DEBUG
    /// 自测：不改系统设置，假装打开（关闭）了「减弱动态效果」
    static var debugReduced: Bool?
    #endif
}
