import AppKit
import SwiftUI

/// 自己画的图标（系统图标里没有合适的）。都是模板图：颜色由按钮决定，和系统图标一致
enum VelosIcons {
    /// 长截图：上面一个开口的框（一整页），下面一把剪刀（剪下来）
    static let longCapture = template("长截图", side: 18, draw: drawLongCapture)

    /// 荧光笔：斜头的粗笔，下面一道半透明的宽笔迹
    static let highlighter = template("荧光笔", side: 18, draw: drawHighlighter)

    /// 马赛克：大块的格子
    static let mosaic = template("马赛克", side: 18, draw: drawMosaic)

    /// 模糊：一团点，越往外越小越淡
    static let blur = template("模糊", side: 18, draw: drawBlur)

    /// 系统图标，工具栏上统一的大小和粗细
    /// 点了展开菜单的小箭头
    static var menuArrow: NSImage? { symbol("chevron.down", size: 10, weight: .bold) }

    static func symbol(_ name: String, size: CGFloat = 14, weight: NSFont.Weight = .medium) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: weight))
    }

    /// 晾衣绳：一根微微下垂的绳子，上面用两个夹子夹着一件 T 恤
    static func clothesline(side: CGFloat) -> NSImage { template("晾衣绳", side: side, draw: drawClothesline) }

    /// 图形都按 18 × 18 的坐标写，直接画在要显示的大小里（不是画好再拉伸），边缘始终清楚
    private static func template(_ description: String, side: CGFloat, draw: @escaping () -> Void) -> NSImage {
        let image = NSImage(size: CGSize(width: side, height: side), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.scaleBy(x: side / 18, y: side / 18)
            draw()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = description
        return image
    }

    /// 在 18 × 18 的坐标里画（y 轴向下）。线条图，和系统的线条图标一样轻：
    /// 一根往下垂的绳子，中间挂一件 T 恤（只画轮廓），两个肩膀各一个实心的小夹子
    private static func drawClothesline() {
        NSColor.black.set()
        let rope = NSBezierPath()
        rope.lineWidth = 1.1
        rope.lineCapStyle = .round
        rope.move(to: CGPoint(x: 1, y: 3))
        rope.curve(to: CGPoint(x: 17, y: 3), controlPoint1: CGPoint(x: 6, y: 4.8), controlPoint2: CGPoint(x: 12, y: 4.8))
        rope.stroke()

        // T 恤：领口一道弧，两只短袖，方方的身子
        let shirt = NSBezierPath()
        shirt.lineWidth = 1.1
        shirt.lineJoinStyle = .round
        shirt.move(to: CGPoint(x: 7.3, y: 6.0))
        shirt.curve(to: CGPoint(x: 10.7, y: 6.0), controlPoint1: CGPoint(x: 7.8, y: 7.6), controlPoint2: CGPoint(x: 10.2, y: 7.6))
        shirt.line(to: CGPoint(x: 12.7, y: 6.3))
        shirt.line(to: CGPoint(x: 15.6, y: 9.0))
        shirt.line(to: CGPoint(x: 14.0, y: 10.6))
        shirt.line(to: CGPoint(x: 12.7, y: 9.6))
        shirt.line(to: CGPoint(x: 12.7, y: 15.8))
        shirt.line(to: CGPoint(x: 5.3, y: 15.8))
        shirt.line(to: CGPoint(x: 5.3, y: 9.6))
        shirt.line(to: CGPoint(x: 4.0, y: 10.6))
        shirt.line(to: CGPoint(x: 2.4, y: 9.0))
        shirt.line(to: CGPoint(x: 5.3, y: 6.3))
        shirt.close()
        shirt.stroke()

        // 夹子：跨在绳子和肩膀上
        for x in [6.2, 11.8] {
            NSBezierPath(roundedRect: CGRect(x: x - 0.7, y: 3.2, width: 1.4, height: 3.4), xRadius: 0.6, yRadius: 0.6).fill()
        }
    }

    private static func drawHighlighter() {
        NSColor.black.withAlphaComponent(0.34).setFill()
        NSBezierPath(roundedRect: CGRect(x: 1, y: 13, width: 16, height: 4), xRadius: 2, yRadius: 2).fill()
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        // 笔身竖着画（笔尖朝下），再转 45 度
        context.saveGState()
        context.translateBy(x: 9.6, y: 7.2)
        context.rotate(by: .pi / 4)
        NSColor.black.set()
        let body = NSBezierPath(roundedRect: CGRect(x: -2.9, y: -7.8, width: 5.8, height: 8), xRadius: 1.4, yRadius: 1.4)
        body.lineWidth = 1.4
        body.stroke()
        let neck = NSBezierPath()
        neck.lineWidth = 1.4
        neck.lineJoinStyle = .round
        neck.move(to: CGPoint(x: -2.9, y: 0.2))
        neck.line(to: CGPoint(x: -1.8, y: 3))
        neck.line(to: CGPoint(x: 1.8, y: 3))
        neck.line(to: CGPoint(x: 2.9, y: 0.2))
        neck.close()
        neck.stroke()
        let tip = NSBezierPath()
        tip.move(to: CGPoint(x: -1.7, y: 3.2))
        tip.line(to: CGPoint(x: 1.7, y: 3.2))
        tip.line(to: CGPoint(x: 1.7, y: 4.6))
        tip.line(to: CGPoint(x: -1.7, y: 6.4))
        tip.close()
        tip.fill()
        context.restoreGState()
    }

    /// 格子的边都在整点上，普通屏幕上也是清楚的
    private static func drawMosaic() {
        NSColor.black.setFill()
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: CGRect(x: 2, y: 3, width: 15, height: 12), xRadius: 3, yRadius: 3).addClip()
        for row in 0..<4 {
            for column in 0..<5 where (row + column).isMultiple(of: 2) {
                CGRect(x: 2 + column * 3, y: 3 + row * 3, width: 3, height: 3).fill()
            }
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func drawBlur() {
        for row in -2...2 {
            for column in -2...2 {
                let distance = hypot(CGFloat(row), CGFloat(column))
                guard distance < 2.7 else { continue }
                let radius: CGFloat = distance < 0.5 ? 1.5 : distance < 1.2 ? 1.4 : distance < 1.6 ? 1.2 : distance < 2.1 ? 0.9 : 0.65
                NSColor.black.withAlphaComponent(distance < 1.6 ? 1 : 0.75).setFill()
                let center = CGPoint(x: 9 + CGFloat(column) * 3.5, y: 9 + CGFloat(row) * 3.5)
                NSBezierPath(ovalIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)).fill()
            }
        }
    }

    /// 在 18 × 18 的坐标里画（y 轴向下）
    private static func drawLongCapture() {
        NSColor.black.setStroke()
        let frame = NSBezierPath()
        frame.lineWidth = 1.5
        frame.lineCapStyle = .round
        frame.lineJoinStyle = .round
        // 开口的框：左边、上边（圆角）、右边，底边留空
        frame.move(to: CGPoint(x: 3.25, y: 9.6))
        frame.line(to: CGPoint(x: 3.25, y: 4.5))
        frame.appendArc(withCenter: CGPoint(x: 5, y: 4.5), radius: 1.75, startAngle: 180, endAngle: 270, clockwise: false)
        frame.line(to: CGPoint(x: 13, y: 2.75))
        frame.appendArc(withCenter: CGPoint(x: 13, y: 4.5), radius: 1.75, startAngle: 270, endAngle: 360, clockwise: false)
        frame.line(to: CGPoint(x: 14.75, y: 9.6))
        frame.stroke()

        // 剪刀：两条刀刃在框的下沿交叉，下面两个圆形把手
        let blades = NSBezierPath()
        blades.lineWidth = 1.5
        blades.lineCapStyle = .round
        blades.move(to: CGPoint(x: 6.6, y: 6.4))
        blades.line(to: CGPoint(x: 11.3, y: 13.2))
        blades.move(to: CGPoint(x: 11.4, y: 6.4))
        blades.line(to: CGPoint(x: 6.7, y: 13.2))
        blades.stroke()
        for center in [CGPoint(x: 5.7, y: 14.9), CGPoint(x: 12.3, y: 14.9)] {
            let handle = NSBezierPath(ovalIn: CGRect(x: center.x - 1.9, y: center.y - 1.9, width: 3.8, height: 3.8))
            handle.lineWidth = 1.5
            handle.stroke()
        }
    }
}

/// 设置栏目的图标：系统图标（SF Symbols）的名字，或自己画的晾衣绳
struct Glyph: View {
    static let clothesline = "velos.clothesline"

    let name: String
    /// 和系统图标的字号一样大
    let size: CGFloat

    var body: some View {
        if name == Self.clothesline {
            // 取整到整点，边缘对齐像素
            Image(nsImage: VelosIcons.clothesline(side: (size * 1.35).rounded())).renderingMode(.template)
        } else {
            Image(systemName: name).font(.system(size: size, weight: .medium))
        }
    }
}

/// 菜单栏图标：和 App 图标同一个前倾的「V」（Velos 在希腊语里是「箭」）——左刃细且淡、右刃粗。
/// （18pt 里放不下扫描线，加上会像一个划掉的 V，所以菜单栏只留两片刃）
/// 模板图：颜色跟着菜单栏走（浅色 / 深色自动适配）。形状和 scripts/make-icon.swift 里的是同一组坐标。
enum VelosMark {
    static let menuBar: NSImage = {
        let image = NSImage(size: CGSize(width: 18, height: 18), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            // App 图标里 V 的范围约是 1024 坐标的 (250…800, 230…830)，放进 18pt
            context.translateBy(x: 9, y: 9)
            context.scaleBy(x: 0.0265, y: 0.0265)
            context.translateBy(x: -530, y: -525)
            let rotate = CGAffineTransform(translationX: 512, y: 512).rotated(by: -0.10).translatedBy(x: -512, y: -512)
            let tip = CGPoint(x: 486, y: 246)
            func blade(_ points: [CGPoint]) {
                let path = CGMutablePath()
                path.addLines(between: points, transform: rotate)
                path.closeSubpath()
                context.addPath(path)
                context.fillPath()
            }
            // 菜单栏里刃加宽一些，小尺寸也看得清；左刃淡一点，和右刃区分开
            context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.7))   // 用 sRGB（和其他界面同一种色彩空间）：灰度黑要系统另外生成一套颜色转换表，多占约 1.6 MB
            blade([CGPoint(x: 252, y: 760), CGPoint(x: 372, y: 760), CGPoint(x: tip.x + 50, y: tip.y + 14), tip])
            context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
            blade([CGPoint(x: 660, y: 806), CGPoint(x: 812, y: 806), CGPoint(x: tip.x + 66, y: tip.y + 4), tip])
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Velos"
        return image
    }()
}

/// 设置窗口左上角的字标：「Velos」用 App 图标里 V 的配色（浅杏 → 珊瑚 → 绯红的渐变），
/// 一道带辉光的扫描线横穿字的中部，周围散着白色和珊瑚色的光点（和 App 图标的光点同一种画法）
struct VelosWordmark: View {
    var fontSize: CGFloat = 30

    private static func hex(_ value: UInt32, _ alpha: Double = 1) -> Color {
        Color(.sRGB, red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
              blue: Double(value & 0xFF) / 255, opacity: alpha)
    }
    private static let fill = LinearGradient(
        colors: [hex(0xFDB083), hex(0xF88E63), hex(0xF7784F), hex(0xE8544D), hex(0xC93A4E)],
        startPoint: UnitPoint(x: 0, y: 0), endPoint: UnitPoint(x: 1, y: 1))

    /// 固定种子的光点：位置用 0…1 的比例表示（相对整个字标），每次画出来一样
    private struct Dot { let x, y, r, alpha: Double; let white: Bool }
    private static let dots: [Dot] = {
        var state: UInt64 = 20261109
        func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double((state >> 33) & 0xFFFFFF) / Double(0xFFFFFF)
        }
        var dots: [Dot] = []
        for _ in 0..<9 {   // 沿扫描线
            dots.append(Dot(x: 0.02 + next() * 0.96, y: 0.55 + (next() - 0.5) * 0.5 * (0.3 + next()),
                            r: 0.5 + next() * 0.9, alpha: 0.35 + next() * 0.55, white: next() < 0.5))
        }
        for i in 0..<8 {   // 从右上角（字尾）往外散开，越远越小越淡
            let d = 0.02 + Double(i) * 0.014 + next() * 0.03
            let angle = -0.6 + (next() - 0.5) * 1.3
            let fade = max(0.15, 1 - d / 0.2)
            dots.append(Dot(x: 0.93 + cos(angle) * d, y: 0.3 + sin(angle) * d * 2.2,
                            r: (0.5 + next() * 0.9) * (0.5 + fade), alpha: fade * (0.5 + next() * 0.5), white: next() < 0.6))
        }
        return dots
    }()

    private static let margin: CGFloat = 14

    private var word: some View {
        Text("Velos")
            .font(.system(size: fontSize, weight: .heavy, design: .rounded))
            .tracking(0.5)
            .fixedSize()
            // 圆体没有斜体字形，用错切往前倾（和图标里前倾的 V 一个方向）
            .transformEffect(CGAffineTransform(a: 1, b: 0, c: -0.16, d: 1, tx: fontSize * 0.08, ty: 0))
    }

    var body: some View {
        word.hidden()
            .overlay {
                ZStack {
                    // 字后面一层同色柔光
                    word.foregroundStyle(Self.fill).blur(radius: 3).opacity(0.3)
                    word.foregroundStyle(Self.fill)
                    // 扫描线：中间亮、两头淡出，再加一层虚光
                    GeometryReader { geo in
                        let y = geo.size.height * 0.55
                        let line = LinearGradient(stops: [.init(color: Self.hex(0xE2673F, 0), location: 0),
                                                          .init(color: Self.hex(0xE2673F, 0.9), location: 0.35),
                                                          .init(color: Self.hex(0xFFF4EA), location: 0.6),
                                                          .init(color: Self.hex(0xE2673F, 0.85), location: 0.8),
                                                          .init(color: Self.hex(0xE2673F, 0), location: 1)],
                                                  startPoint: .leading, endPoint: .trailing)
                        Rectangle().fill(line).frame(height: 4).blur(radius: 2.5).opacity(0.7)
                            .position(x: geo.size.width / 2, y: y)
                        Rectangle().fill(line).frame(width: geo.size.width + 16, height: 1.2)
                            .position(x: geo.size.width / 2, y: y)
                    }
                    // 画布比字大一圈：散到字外面的光点不会被切掉
                    Canvas { context, canvas in
                        context.translateBy(x: Self.margin, y: Self.margin)
                        let size = CGSize(width: canvas.width - Self.margin * 2, height: canvas.height - Self.margin * 2)
                        for dot in Self.dots {
                            let center = CGPoint(x: dot.x * size.width, y: dot.y * size.height)
                            let color = dot.white ? Self.hex(0xFFFFFF, dot.alpha) : Self.hex(0xF58A5E, dot.alpha)
                            if dot.r > 1.2 {   // 大的几颗带一点虚光
                                var glow = context
                                glow.addFilter(.blur(radius: 1.5))
                                glow.fill(Path(ellipseIn: CGRect(x: center.x - dot.r * 2, y: center.y - dot.r * 2,
                                                                 width: dot.r * 4, height: dot.r * 4)), with: .color(color.opacity(0.5)))
                            }
                            context.fill(Path(ellipseIn: CGRect(x: center.x - dot.r, y: center.y - dot.r, width: dot.r * 2, height: dot.r * 2)),
                                         with: .color(color))
                        }
                    }
                    .padding(-12)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Velos")
    }
}
