import AppKit
import Synchronization

/// Velos 自己画的光标：和工具栏同一套的琥珀色玻璃。macOS 没有公开的「移动」光标，系统调整大小的小三角又是黑色的，所以自己画。
/// 透光的身子（能看到后面的画面，边上浓、中间淡）+ 左上的高光、右下聚起来的光 + 白边和影子（任何背景上都看得清）。
/// 用矢量绘制，Retina 屏上自动按像素重画，不会发虚。
///
/// - `NSCursor.snapMove`：四向移动（鼠标在能拖动的标注上）
/// - `NSCursor.warmResize(angle:outward:)`：一对背靠背的小三角（选区、标注的控制点，拉条的圆钮）
enum WarmCursor {
    /// 光标图的边长（点），热点在正中
    static let side: CGFloat = 30

    /// 一块玻璃：形状和颜色
    typealias Piece = (path: CGPath, color: NSColor)

    static func draw(_ pieces: [Piece], in ctx: CGContext) {
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        let space = ctx.userSpaceToDeviceSpaceTransform   // 影子按像素算，不跟着坐标放大、翻转
        func shadow(_ x: CGFloat, _ y: CGFloat, blur: CGFloat, _ color: NSColor) {
            ctx.setShadow(offset: CGSize(width: x * space.a, height: y * space.d), blur: blur * abs(space.a), color: color.cgColor)
        }
        func clipOutside(_ path: CGPath) {
            ctx.addRect(bounds)
            ctx.addPath(path)
            ctx.clip(using: .evenOdd)
        }
        ctx.setLineJoin(.round)
        let all = CGMutablePath()
        for piece in pieces { all.addPath(piece.path) }
        // 影子和一圈白边只画在外面：身子是透的，影子落在里面会发灰
        ctx.saveGState()
        clipOutside(all)
        shadow(0, -0.7, blur: 2, .black.withAlphaComponent(0.5))
        ctx.addPath(all)
        ctx.setLineWidth(1.5)
        ctx.setStrokeColor(.white)
        ctx.strokePath()
        ctx.restoreGState()

        for (path, color) in pieces {
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            ctx.setFillColor(color.glassy.withAlphaComponent(0.7).cgColor)
            ctx.fill(bounds)
            // 从边上往里晕：四周厚、颜色浓；光从左上穿过去，在右下聚成一片亮
            let outside = CGMutablePath()
            outside.addRect(bounds.insetBy(dx: -side, dy: -side))
            outside.addPath(path)
            for (x, y, blur, light) in [(0, 0, 2.6, color), (0.7, -0.7, 1.6, color.blended(withFraction: 0.25, of: Palette.accentInk) ?? color),
                                        (-0.8, 0.9, 1.4, NSColor.white.withAlphaComponent(0.9))] as [(CGFloat, CGFloat, CGFloat, NSColor)] {
                shadow(x, y, blur: blur, light)
                ctx.addPath(outside)
                ctx.setFillColor(light.withAlphaComponent(1).cgColor)
                ctx.fillPath(using: .evenOdd)
            }
            ctx.restoreGState()
        }
    }

    static func makeCursor(_ shape: @escaping @Sendable (CGPoint) -> [Piece]) -> NSCursor {
        let image = NSImage(size: CGSize(width: side, height: side), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            draw(shape(CGPoint(x: side / 2, y: side / 2)), in: ctx)
            return true
        }
        return NSCursor(image: image, hotSpot: CGPoint(x: side / 2, y: side / 2))
    }

    // MARK: - 形状

    /// 尖朝 angle 方向的圆角三角形，底边离中心 gap
    private static func triangle(_ c: CGPoint, angle: CGFloat, gap: CGFloat, length: CGFloat, halfWidth: CGFloat) -> CGPath {
        let turn = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: angle)
        let corners = [CGPoint(x: gap + length, y: 0), CGPoint(x: gap, y: -halfWidth), CGPoint(x: gap, y: halfWidth)]
        let path = CGMutablePath()
        path.move(to: CGPoint(x: gap, y: 0), transform: turn)
        for i in [2, 0, 1] { path.addArc(tangent1End: corners[i], tangent2End: corners[(i + 1) % 3], radius: 1.1, transform: turn) }
        path.closeSubpath()
        return path
    }

    /// 四个朝外的三角，中心一颗小珠子
    static func move(center c: CGPoint) -> [Piece] {
        let arrows = CGMutablePath()
        for k in 0..<4 { arrows.addPath(triangle(c, angle: CGFloat(k) * .pi / 2, gap: 5, length: 6.4, halfWidth: 4)) }
        arrows.addEllipse(in: CGRect(x: c.x - 2.2, y: c.y - 2.2, width: 4.4, height: 4.4))
        return [(arrows, Palette.accent)]
    }

    /// 两个背靠背的三角：沿 angle 方向一前一后，中间留一点空隙。
    /// outward 时朝外的是琥珀色、朝里的是白玻璃（往外拖是放大，一眼看出来）；否则两个一样
    static func resize(center c: CGPoint, angle: CGFloat, outward: Bool) -> [Piece] {
        func one(_ angle: CGFloat) -> CGPath { triangle(c, angle: angle, gap: 2.2, length: 8.4, halfWidth: 4.6) }
        return [(one(angle), Palette.accent), (one(angle + .pi), outward ? Palette.accent.blended(withFraction: 0.6, of: .white) ?? .white : Palette.accent)]
    }

    #if DEBUG
    /// 自测：把几种光标放大画在浅色、深色、杏色、蓝色背景上，方便看效果（每行一种背景，每列一种光标）
    static func debugRenderPreview(to url: URL) {
        let scale: CGFloat = 5
        let backgrounds: [NSColor] = [.white, NSColor(white: 0.18, alpha: 1), Palette.accent,
                                      NSColor(srgbRed: 0.13, green: 0.27, blue: 0.53, alpha: 1)]
        let shapes: [(CGPoint) -> [Piece]] = [
            move(center:),
            { resize(center: $0, angle: .pi, outward: true) },
            { resize(center: $0, angle: .pi / 2, outward: true) },
            { resize(center: $0, angle: .pi / 4, outward: true) },
            { resize(center: $0, angle: 0, outward: false) },
        ]
        let tile = side * scale
        guard let ctx = CGContext(data: nil, width: Int(tile) * shapes.count, height: Int(tile) * backgrounds.count,
                                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        for (row, background) in backgrounds.enumerated() {
            for (column, shape) in shapes.enumerated() {
                ctx.saveGState()
                ctx.translateBy(x: CGFloat(column) * tile, y: CGFloat(row) * tile)
                ctx.setFillColor(background.cgColor)
                ctx.fill(CGRect(x: 0, y: 0, width: tile, height: tile))
                ctx.scaleBy(x: scale, y: scale)
                draw(shape(CGPoint(x: side / 2, y: side / 2)), in: ctx)
                ctx.restoreGState()
            }
        }
        guard let image = ctx.makeImage() else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }
    #endif
}

extension NSCursor {
    /// 四向移动光标：鼠标在能拖动的标注上时显示
    static let snapMove = WarmCursor.makeCursor { WarmCursor.move(center: $0) }

    /// 调整大小的光标（一对背靠背的小三角）。
    /// - Parameters:
    ///   - angle: 「往外」的方向（弧度，0 向右、π/2 向上），取最接近的 45° 方向
    ///   - outward: true：朝外的三角深、朝里的浅（选区、标注的控制点）；false：两个一样（拉条的圆钮）
    static func warmResize(angle: CGFloat, outward: Bool) -> NSCursor {
        let octant = (Int((angle / (.pi / 4)).rounded()) % 8 + 8) % 8
        let key = octant * 2 + (outward ? 1 : 0)
        return resizeCursors.withLock { cache in
            if let cached = cache[key] { return cached }
            let cursor = WarmCursor.makeCursor { WarmCursor.resize(center: $0, angle: CGFloat(octant) * .pi / 4, outward: outward) }
            cache[key] = cursor
            return cursor
        }
    }

    /// 16 种（8 个方向 × 深浅两种）用到时才画，画一次就留着
    private static let resizeCursors = Mutex<[Int: NSCursor]>([:])
}
