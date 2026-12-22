import AppKit

/// 不会动的玻璃：用着色器画一次，留成一张图，中间拉长就能用在任何大小上（跟着鼠标变大小时也不用重画）。
/// 选中块、开关和拉条的轨道、控制点是一块（pill），选区、录屏区域的边框是一圈（frame）
@MainActor
struct GlassImage {
    private let image: CGImage
    private let scale: CGFloat
    /// 玻璃外面给影子留的地方
    private let room: CGFloat
    /// 从图的边算起，左右、上下各有多宽不能拉长；0 表示整个方向都按原大小
    private let caps: CGSize

    /// 一块玻璃。cornerRadius 是 nil 时是胶囊形
    static func pill(_ size: CGSize, scale: CGFloat, color: NSColor = .white, frost: CGFloat, cornerRadius: CGFloat? = nil) -> GlassImage? {
        // 胶囊只画两头，中间拉长
        let short = size.height + 4 / scale, stretches = cornerRadius == nil && size.width > short
        let drawn = CGSize(width: stretches ? short : size.width, height: size.height)
        let room = ceil(min(size.height, GlassPanel.barHeight) * 0.35)
        return cached(Key(size: drawn, scale: scale, color: color, frost: frost, radius: cornerRadius, thickness: 0)) {
            let glass = CGRect(origin: .zero, size: drawn)
            let uniforms = LiquidGlassUniforms(selection: glass, in: glass.insetBy(dx: -room, dy: -room), scale: scale, press: 0,
                                               color: color, frost: frost, cornerRadius: cornerRadius)
            guard let image = LiquidGlassRenderer.shared?.image(uniforms) else { return nil }
            return GlassImage(image: image, scale: scale, room: room, caps: CGSize(width: stretches ? room + size.height / 2 + 1 / scale : 0, height: 0))
        }
    }

    /// 一圈玻璃管。radius 是外沿的圆角
    static func frame(_ thickness: CGFloat, radius: CGFloat = 0, scale: CGFloat, color: NSColor, frost: CGFloat = 0.55) -> GlassImage? {
        // 拉长的那一段和玻璃隔开两个像素：紧挨着的话，拉长时玻璃的颜色会一路晕进框里面
        let radius = (radius * 2).rounded() / 2, cap = max(thickness, radius) + 2 / scale, side = cap * 2 + 2 / scale
        return cached(Key(size: CGSize(width: side, height: side), scale: scale, color: color, frost: frost, radius: radius, thickness: thickness)) {
            guard let image = LiquidGlassRenderer.shared?.image(LiquidGlassUniforms(frame: thickness, side: side, radius: radius, scale: scale, color: color, frost: frost))
            else { return nil }
            return GlassImage(image: image, scale: scale, room: 0, caps: CGSize(width: cap, height: cap))
        }
    }

    private struct Key: Hashable {
        let size: CGSize, scale: CGFloat, color: NSColor, frost: CGFloat, radius: CGFloat?, thickness: CGFloat
    }
    private static var images: [Key: GlassImage] = [:]

    private static func cached(_ key: Key, _ make: () -> GlassImage?) -> GlassImage? {
        if let image = images[key] { return image }
        let image = make()
        if images.count > 200 { images = [:] }
        images[key] = image
        return image
    }

    // MARK: - 用

    /// 不带隐式动画的图层，给 show 用
    static func makeLayer() -> CALayer {
        let layer = CALayer()
        let off = NSNull()
        layer.actions = ["contents": off, "contentsCenter": off, "bounds": off, "position": off, "hidden": off, "backgroundColor": off, "cornerRadius": off,
                         "borderColor": off, "borderWidth": off]
        return layer
    }

    /// 在图层里显示一块玻璃，外沿正好是 rect（图层父级的坐标）
    static func showPill(in layer: CALayer, around rect: CGRect, scale: CGFloat, color: NSColor = .white, frost: CGFloat, cornerRadius: CGFloat? = nil) {
        if let glass = pill(rect.size, scale: scale, color: color, frost: frost, cornerRadius: cornerRadius) { return glass.show(in: layer, around: rect) }
        // 没有 Metal：一块平的颜色
        layer.frame = rect
        layer.backgroundColor = color.withAlphaComponent(max(frost, 0.85)).cgColor
        layer.cornerRadius = min(cornerRadius ?? .greatestFiniteMagnitude, rect.width / 2, rect.height / 2)
    }

    /// 在图层里显示一圈边框，外沿正好是 rect。radius 是外沿的圆角
    static func showFrame(in layer: CALayer, around rect: CGRect, thickness: CGFloat, radius: CGFloat = 0, scale: CGFloat, color: NSColor) {
        if let glass = frame(thickness, radius: radius, scale: scale, color: color) { return glass.show(in: layer, around: rect) }
        layer.frame = rect
        layer.borderColor = color.cgColor
        layer.borderWidth = thickness
        layer.cornerRadius = radius
    }

    /// 画一块玻璃，外沿正好是 rect
    static func drawPill(around rect: CGRect, color: NSColor = .white, frost: CGFloat, cornerRadius: CGFloat? = nil, in context: CGContext) {
        if let glass = pill(rect.size, scale: scale(of: context), color: color, frost: frost, cornerRadius: cornerRadius) {
            return glass.draw(around: rect, in: context)
        }
        let radius = min(cornerRadius ?? .greatestFiniteMagnitude, rect.width / 2, rect.height / 2)
        context.setFillColor(color.withAlphaComponent(max(frost, 0.4)).cgColor)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.fillPath()
    }

    /// 画一圈边框，外沿正好是 rect
    static func drawFrame(around rect: CGRect, thickness: CGFloat, color: NSColor, in context: CGContext) {
        if let glass = frame(thickness, scale: scale(of: context), color: color) { return glass.draw(around: rect, in: context) }
        context.setStrokeColor(color.cgColor)
        context.stroke(rect.insetBy(dx: thickness / 2, dy: thickness / 2), width: thickness)
    }

    /// 一点画几个像素；取整到半个，缩放时不会每一帧都画一张新的
    private static func scale(of context: CGContext) -> CGFloat {
        max((abs(context.userSpaceToDeviceSpaceTransform.a) * 2).rounded() / 2, 1)
    }

    /// 选区、标注的控制点：一颗小玻璃珠
    static let handleSize: CGFloat = 12
    static let handleFrost: CGFloat = 0.72

    private func show(in layer: CALayer, around rect: CGRect) {
        layer.contents = image
        layer.contentsScale = scale
        let width = CGFloat(image.width) / scale, height = CGFloat(image.height) / scale
        let x = caps.width / width, y = caps.height / height
        layer.contentsCenter = CGRect(x: x, y: y, width: 1 - 2 * x, height: 1 - 2 * y)
        layer.frame = rect.insetBy(dx: -room, dy: -room)
    }

    /// 画进 context，外沿正好是 rect
    private func draw(around rect: CGRect, in context: CGContext) {
        let target = rect.insetBy(dx: -room, dy: -room)
        /// 一个方向分成 1 段或 3 段：（图里从哪、多长，画到哪、多长）
        func parts(_ pixels: Int, _ cap: CGFloat, _ start: CGFloat, _ length: CGFloat) -> [(from: CGFloat, size: CGFloat, to: CGFloat, length: CGFloat)] {
            let total = CGFloat(pixels), edge = (cap * scale).rounded()
            guard edge > 0 else { return [(0, total, start, length)] }
            return [(0, edge, start, cap), (edge, total - edge * 2, start + cap, length - cap * 2), (total - edge, edge, start + length - cap, cap)]
        }
        context.saveGState()
        context.interpolationQuality = .low
        for column in parts(image.width, caps.width, target.minX, target.width) {
            for row in parts(image.height, caps.height, 0, target.height) where column.length > 0 && row.length > 0 {
                guard let part = image.cropping(to: CGRect(x: column.from, y: row.from, width: column.size, height: row.size)) else { continue }
                context.draw(part, in: CGRect(x: column.to, y: target.maxY - row.to - row.length, width: column.length, height: row.length))
            }
        }
        context.restoreGState()
    }
}

/// 停着的选中块：一小块透明的玻璃，垫在图标和文字下面，看得到后面的玻璃条。
/// 工具栏按钮、分段选择、菜单、设置侧栏、开关和拉条的圆钮共用；换成淡淡的灰就是输入框的底
final class GlassBead: NSView {
    /// 玻璃里有多少白：越少越透
    static let frost: CGFloat = 0.42
    /// 开关、拉条的圆钮：几乎是纯白，按住时才变透明
    static let knobFrost: CGFloat = 0.86
    /// 输入框、分段选择的轨道、小标签的底：灰色的玻璃，有多浓
    static let wellFrost: CGFloat = 0.12

    private let color: NSColor
    private let frost: CGFloat
    /// nil 表示胶囊形（圆角 = 高度的一半）
    private let cornerRadius: CGFloat?
    private let picture = GlassImage.makeLayer()

    init(color: NSColor = .white, frost: CGFloat = GlassBead.frost, cornerRadius: CGFloat? = nil) {
        self.color = color
        self.frost = frost
        self.cornerRadius = cornerRadius
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.addSublayer(picture)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        needsLayout = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard bounds.width > 1, bounds.height > 1, let window else { return }
        GlassImage.showPill(in: picture, around: bounds, scale: window.backingScaleFactor, color: color, frost: frost, cornerRadius: cornerRadius)
    }
}

extension LiquidGlassUniforms {
    /// 选中块。glass 是它在 canvas 里的位置（都是从下往上的坐标）；
    /// press 是鼓起来多少：0 = 停着，淡淡的颜色、边上有光；1 = 滑动中，全透明，把经过的图标放大弯折
    init(selection glass: CGRect, in canvas: CGRect, scale: CGFloat, press: CGFloat, color: NSColor = .white, frost: CGFloat, cornerRadius: CGFloat? = nil) {
        let unit = min(glass.height, GlassPanel.barHeight) / 120, strength = Float(press), optics: Float = 0.9
        func mix(_ rest: Float, _ moving: Float) -> Float { rest + (moving - rest) * strength }
        paint(color, frost: frost * (1 - press))
        size = SIMD2(Float((canvas.width * scale).rounded()), Float((canvas.height * scale).rounded()))
        center = SIMD2(Float((glass.midX - canvas.minX) / unit), Float((canvas.maxY - glass.midY) / unit))
        half = SIMD2(Float(glass.width / 2 / unit), Float(glass.height / 2 / unit))
        self.unit = Float(unit * scale)
        radius = Float((min(cornerRadius ?? .greatestFiniteMagnitude, glass.width / 2, glass.height / 2) - 0.5) / unit)
        fieldRadius = radius
        bevel = mix(33.6, 62 * optics)
        refract = (6 + 31 * strength) * optics * strength
        magnify = 0.12 * strength
        dispersion = 0.12 * strength
        blurCenter = 0.35
        blurEdge = 2.2
        blurShift = Float(log2(max(unit * scale / 2.27, 1e-3)))
        rim = mix(1.1, rim)
        caustic = mix(0.16 + 0.24 * gather, caustic)
        inner = mix(0.16 * (1 - Float(frost)) * (1 - 0.5 * gather), inner)   // 越白的里面越干净：开关的圆钮几乎是纯白
        topReflection = mix(0.12 * (1 - Float(frost)), topReflection)
        topBase = mix(0, topBase)
        shadow = mix(0.1 + 0.18 * pow(Float(frost), 3), 0.12)   // 白的圆钮在白底上靠影子分出来
        shadowSoftness = mix(16, 34 * optics)
        shadowOffset = mix(7, 22 * optics)
    }

    /// 玻璃的颜色和浓淡。白的、灰的各处一样；有颜色的越靠边越浓
    mutating func paint(_ color: NSColor, frost: CGFloat) {
        self.color = color.glassVector
        self.frost = Float(frost)
        gather = color.isTinted ? 1 : 0
    }

    /// 一圈玻璃管，外沿是 side × side 的圆角方形
    init(frame thickness: CGFloat, side: CGFloat, radius: CGFloat, scale: CGFloat, color: NSColor, frost: CGFloat) {
        let unit = thickness / 120
        paint(color, frost: frost)
        size = SIMD2(repeating: Float((side * scale).rounded()))
        center = SIMD2(repeating: Float(side / 2 / unit))
        half = center
        self.unit = Float(unit * scale)
        self.radius = Float(radius / unit)
        fieldRadius = self.radius
        ring = Float((thickness - 1 / scale) / unit)   // 里沿退一个像素：抗锯齿的半透明边也不能落进框里
        bevel = 56
        rim = 0.9
        caustic = 0.3
        inner = 0.05
        topReflection = 0
        topBase = 0
        shadow = 0   // 框里面是要截的内容，一点影子都不能落进去
    }
}

extension NSColor {
    /// 不是白、灰、黑
    var isTinted: Bool { let c = glassVector; return c.x != c.y || c.y != c.z }

    /// 做成玻璃的颜色：提亮、变淡，透光；边上变浓由着色器管（gather）
    var glassy: NSColor {
        let c = glassVector, top = max(c.x, c.y, c.z, 0.01)
        func lift(_ part: Float) -> CGFloat { CGFloat(part / top) * 0.74 + 0.26 }
        return NSColor(srgbRed: lift(c.x), green: lift(c.y), blue: lift(c.z), alpha: 0.76)
    }

    /// 传给着色器的颜色
    var glassVector: SIMD4<Float> {
        let c = usingColorSpace(.sRGB) ?? .black
        return SIMD4(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent), Float(c.alphaComponent))
    }
}
