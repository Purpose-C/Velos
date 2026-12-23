import AppKit

/// 按住哪个键推到屏幕顶，晾衣绳放下来（设置 › 晾衣绳 里选，默认 ⌥）
enum ClotheslineModifier: String, CaseIterable {
    case control, option, shift, command

    var symbol: String {
        switch self {
        case .control: "⌃"
        case .option: "⌥"
        case .shift: "⇧"
        case .command: "⌘"
        }
    }

    var flag: NSEvent.ModifierFlags {
        switch self {
        case .control: .control
        case .option: .option
        case .shift: .shift
        case .command: .command
        }
    }
}

/// 「按住键，把鼠标推到屏幕顶」的判断：每隔一小会儿告诉它鼠标在哪、键按着没有，推到顶的那一下返回是哪块屏幕。
/// 只算不读，方便单元测试
struct TopEdgePush {
    /// 先推到顶、再按键也行。但停着不动超过这么久就不算：鼠标碰巧停在最上面时，按 ⌥A 截图绳子不该掉下来
    static let patience: TimeInterval = 3

    private var last: CGPoint?
    private var movedAt: TimeInterval = 0
    /// 这一推已经算过的屏幕：松开键、或离开屏幕顶以后，才能再推一次
    private var reached: Int?

    /// - Parameters:
    ///   - dragging: 鼠标键按着（在拖窗口、拖文件）：拖到顶上不算，在顶上松开也不算
    ///   - now: 现在几秒，只用来算隔了多久
    /// - Returns: 刚推到顶的是第几块屏幕
    mutating func update(to point: CGPoint, held: Bool, dragging: Bool = false, at now: TimeInterval, screens: [CGRect]) -> Int? {
        let previous = last
        if point != previous { movedAt = now }
        last = point
        guard held, let top = Self.topEdge(from: previous, to: point, screens: screens) else {
            reached = nil
            return nil
        }
        if dragging { reached = top }
        guard top != reached, now - movedAt <= Self.patience else { return nil }
        reached = top
        return top
    }

    /// 鼠标在哪块屏幕的最上沿（3 点高）。鼠标顶在最上面一行时 y 正好等于屏幕的 maxY，所以两头都算进去。
    /// 上面还叠着一块屏幕时，上沿没有东西挡着，鼠标一下就冲过去了，很难正好停在这 3 点里：冲过去也算
    private static func topEdge(from last: CGPoint?, to point: CGPoint, screens: [CGRect]) -> Int? {
        if let index = screens.firstIndex(where: {
            $0.minX...$0.maxX ~= point.x && $0.maxY - 3...$0.maxY + 1 ~= point.y
        }) { return index }
        guard let last else { return nil }
        return screens.firstIndex {
            guard $0.minX...$0.maxX ~= last.x, $0.minY...$0.maxY ~= last.y, point.y > $0.maxY else { return false }
            let x = last.x + (point.x - last.x) * ($0.maxY - last.y) / (point.y - last.y)   // 从哪里穿过上沿
            return $0.minX...$0.maxX ~= x
        }
    }
}
