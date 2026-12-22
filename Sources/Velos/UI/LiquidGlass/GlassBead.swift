import AppKit

/// 停着的选中块：一小块透明的玻璃，垫在图标和文字下面，看得到后面的玻璃条。
/// 工具栏按钮、分段选择、菜单、设置侧栏、开关共用。同样大小的只画一次，留着下次直接用
final class GlassBead: NSView {
    /// 玻璃里有多少白：越少越透
    static let frost: CGFloat = 0.42
    /// 玻璃外面留多少地方给影子（高度的几分之几）
    private static let margin: CGFloat = 0.35

    private let frost: CGFloat
    /// nil 表示胶囊形（圆角 = 高度的一半）
    private let cornerRadius: CGFloat?
    private let picture = CALayer()

    init(frost: CGFloat = GlassBead.frost, cornerRadius: CGFloat? = nil) {
        self.frost = frost
        self.cornerRadius = cornerRadius
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        picture.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "backgroundColor": NSNull(), "cornerRadius": NSNull()]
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
        let scale = window.backingScaleFactor
        let room = ceil(bounds.height * Self.margin)
        let canvas = bounds.insetBy(dx: -room, dy: -room)
        guard let image = Self.image(size: bounds.size, canvas: canvas, scale: scale, frost: frost, cornerRadius: cornerRadius) else {
            // 没有 Metal：一块平的白
            picture.frame = bounds
            picture.backgroundColor = NSColor(white: 1, alpha: 0.85).cgColor
            picture.cornerRadius = min(cornerRadius ?? .greatestFiniteMagnitude, bounds.height / 2)
            return
        }
        picture.contentsScale = scale
        picture.contents = image
        picture.frame = CGRect(origin: canvas.origin, size: CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale))
    }

    private struct Key: Hashable {
        let size: CGSize, scale: CGFloat, frost: CGFloat, cornerRadius: CGFloat?
    }
    private static var images: [Key: CGImage] = [:]

    private static func image(size: CGSize, canvas: CGRect, scale: CGFloat, frost: CGFloat, cornerRadius: CGFloat?) -> CGImage? {
        let key = Key(size: size, scale: scale, frost: frost, cornerRadius: cornerRadius)
        if let image = images[key] { return image }
        let uniforms = LiquidGlassUniforms(selection: CGRect(origin: .zero, size: size), in: canvas, scale: scale, press: 0,
                                           frost: frost, cornerRadius: cornerRadius)
        let image = LiquidGlassRenderer.shared?.image(uniforms)
        images[key] = image
        return image
    }
}

extension LiquidGlassUniforms {
    /// 选中块。glass 是它在 canvas 里的位置（都是从下往上的坐标）；
    /// press 是鼓起来多少：0 = 停着，淡淡的白、边上有光；1 = 滑动中，全透明，把经过的图标放大弯折
    init(selection glass: CGRect, in canvas: CGRect, scale: CGFloat, press: CGFloat, frost: CGFloat, cornerRadius: CGFloat? = nil) {
        let unit = glass.height / 120, strength = Float(press), optics: Float = 0.9
        func mix(_ rest: Float, _ moving: Float) -> Float { rest + (moving - rest) * strength }
        mode = 2
        color = SIMD4(1, 1, 1, 1)
        self.frost = Float(frost) * (1 - strength)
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
        caustic = mix(0.16, caustic)
        inner = mix(0.16 * (1 - Float(frost)), inner)   // 越白的里面越干净：开关的圆钮几乎是纯白
        topReflection = mix(0.12 * (1 - Float(frost)), topReflection)
        topBase = mix(0, topBase)
        shadow = mix(0.1, 0.12)
        shadowSoftness = mix(16, 34 * optics)
        shadowOffset = mix(7, 22 * optics)
    }
}
