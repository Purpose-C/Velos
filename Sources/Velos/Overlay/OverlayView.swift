import AppKit

/// 遮罩窗口的内容：冻结的底图 + 暗色蒙版 + 区域边框 + 控制点 + 尺寸标签。
/// 全部用 Core Animation 图层绘制，状态变化时关闭隐式动画，切换模式即时生效。
final class OverlayView: NSView, GlassBackdrop {
    weak var handler: OverlayEventHandler?

    private let image: CGImage?
    private weak var annotationLayer: CALayer?
    private let imageLayer = CALayer()
    private let dimLayer = CAShapeLayer()
    private let borderLayer = GlassImage.makeLayer()
    /// 8 个控制点，和 RegionSelector.Handle.allCases 一一对应
    private let handleLayers = RegionSelector.Handle.allCases.map { _ in GlassImage.makeLayer() }
    private let accent: NSColor
    private let scale: CGFloat
    private let sizeLabel: PillLabel
    private var sizeLabelText = ""
    /// 放在尺寸标签右边的小控件（截图界面的圆角拉条）；随尺寸标签一起摆放、显示、隐藏
    var accessory: NSView? {
        didSet {
            if oldValue !== accessory { oldValue?.removeFromSuperview() }
            if let accessory, accessory.superview !== self { addSubview(accessory) }
            placeAccessory()
        }
    }
    private var trackingArea: NSTrackingArea?

    /// 边框多宽（点）：选区的画在外侧，窗口、整屏的画在内侧
    private static let selectionBorder: CGFloat = 4, windowBorder: CGFloat = 5, screenBorder: CGFloat = 7

    /// - Parameters:
    ///   - image: 冻结的整屏底图（原生像素）；录屏时为 nil，遮罩透明，下面是实时画面
    ///   - scale: 每点像素数，需与这块屏幕的 backingScaleFactor 一致
    init(frame: NSRect, image: CGImage?, scale: CGFloat, accent: NSColor) {
        // 截图界面虚化冻结的画面；录屏界面（没有底图）虚化后面实时的屏幕
        self.image = image
        self.accent = accent
        self.scale = scale
        sizeLabel = PillLabel(padding: NSSize(width: 9, height: 3), blending: image == nil ? .behindWindow : .withinWindow)
        super.init(frame: frame)
        wantsLayer = true
        guard let root = layer else { return }
        if image == nil {
            // 录屏选区下面是实时画面：铺一层肉眼不可见的底色（alpha 约 1/255），
            // 否则完全透明的地方鼠标会穿透到下面的窗口，选区内部无法拖动
            root.backgroundColor = NSColor(white: 0, alpha: 0.004).cgColor
        }

        // 底图：图层尺寸（点）× contentsScale 正好等于图像像素，一个像素对一个像素显示，不做任何插值
        imageLayer.frame = bounds
        imageLayer.contents = image
        imageLayer.contentsScale = scale
        imageLayer.contentsGravity = .resize
        imageLayer.magnificationFilter = .nearest
        imageLayer.minificationFilter = .nearest
        root.addSublayer(imageLayer)

        // 蒙版：奇偶填充规则，在区域处挖出一个洞
        dimLayer.frame = bounds
        dimLayer.fillRule = .evenOdd
        dimLayer.fillColor = NSColor.black.withAlphaComponent(0.35).cgColor
        root.addSublayer(dimLayer)

        borderLayer.isHidden = true
        root.addSublayer(borderLayer)
        for handle in handleLayers {
            handle.isHidden = true
            root.addSublayer(handle)
        }

        sizeLabel.isHidden = true
        addSubview(sizeLabel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 标注图层放在底图之上、蒙版之下：选区外的标注会和底图一起被压暗
    func installAnnotationLayer(_ annotationLayer: CALayer) {
        guard annotationLayer.superlayer !== layer else { return }
        self.annotationLayer = annotationLayer
        annotationLayer.removeFromSuperlayer()
        annotationLayer.frame = bounds
        layer?.insertSublayer(annotationLayer, above: imageLayer)
    }

    // MARK: - 玻璃后面的画面

    var glassColorSpace: CGColorSpace { image?.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)! }

    func drawGlassBackdrop(_ rect: CGRect, in context: CGContext) {
        guard let image else { return }
        let scale = CGFloat(image.width) / bounds.width
        let area = rect.intersection(bounds).insetBy(dx: -1, dy: -1).integral.intersection(bounds)
        let source = CGRect(x: area.minX * scale, y: (bounds.maxY - area.maxY) * scale, width: area.width * scale, height: area.height * scale)
        guard !area.isEmpty, let crop = image.cropping(to: source) else { return }
        context.draw(crop, in: area)
        if let annotationLayer {
            context.saveGState()
            context.clip(to: area)
            annotationLayer.render(in: context)
            context.restoreGState()
        }
        if let path = dimLayer.path, let color = dimLayer.fillColor {
            context.addPath(path)
            context.setFillColor(color)
            context.fillPath(using: .evenOdd)
        }
    }

    // MARK: - 状态

    func apply(_ state: OverlayState) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        switch state.mode {
        case .fullscreen:
            sizeLabel.isHidden = true
            showHandles(of: nil)
            // 整块屏幕高亮：不加蒙版，沿屏幕内侧画一圈粗边框
            dimLayer.path = state.isActiveScreen ? nil : CGPath(rect: bounds, transform: nil)
            showBorder(around: state.isActiveScreen ? bounds : nil, thickness: Self.screenBorder)

        case .region:
            let dim = CGMutablePath()
            dim.addRect(bounds)
            if let region = state.region {
                let radius = state.regionStyle == .selection ? min(state.cornerRadius, region.width / 2, region.height / 2) : 0
                dim.addPath(CGPath(roundedRect: region, cornerWidth: radius, cornerHeight: radius, transform: nil))
                switch state.regionStyle {
                case .selection:
                    // 边框画在选区外侧，不遮挡选中的内容；有圆角时跟着圆角
                    let thickness = Self.selectionBorder
                    showBorder(around: region.insetBy(dx: -thickness, dy: -thickness), thickness: thickness, radius: radius + thickness)
                    showHandles(of: region)
                case .window:
                    // 识别出的窗口：边框画在窗口内侧，不会被屏幕边缘裁掉
                    showBorder(around: region, thickness: Self.windowBorder)
                    showHandles(of: nil)
                }
                showSizeLabel(for: region, pixelSize: state.regionPixelSize)
            } else {
                showBorder(around: nil, thickness: 0)
                showHandles(of: nil)
                sizeLabel.isHidden = true
            }
            dimLayer.path = dim
        }
        placeAccessory()
        if image != nil { refreshGlass() }
    }

    /// 小控件放在尺寸标签右边、同一行；放不下时换到标签下面一行
    private func placeAccessory() {
        guard let accessory else { return }
        accessory.isHidden = sizeLabel.isHidden
        guard !sizeLabel.isHidden else { return }
        let label = sizeLabel.frame, size = accessory.frame.size
        var origin = CGPoint(x: label.maxX + 6, y: label.midY - size.height / 2)
        if origin.x + size.width > bounds.maxX - 2 { origin = CGPoint(x: label.minX, y: label.minY - 6 - size.height) }
        origin.x = min(max(origin.x, bounds.minX + 2), bounds.maxX - size.width - 2)
        accessory.setFrameOrigin(origin)
    }

    private func showBorder(around rect: CGRect?, thickness: CGFloat, radius: CGFloat = 0) {
        borderLayer.isHidden = rect == nil
        guard let rect else { return }
        GlassImage.showFrame(in: borderLayer, around: rect, thickness: thickness, radius: radius, scale: scale, color: accent)
    }

    private func showHandles(of region: CGRect?) {
        let size = GlassImage.handleSize
        for (layer, handle) in zip(handleLayers, RegionSelector.Handle.allCases) {
            layer.isHidden = region == nil
            guard let center = region.map(handle.point(in:)) else { continue }
            GlassImage.showPill(in: layer, around: CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size),
                                scale: scale, frost: GlassImage.handleFrost)
        }
    }

    /// 尺寸标签：默认在区域左上角外侧，放不下时移到区域内侧
    private func showSizeLabel(for region: CGRect, pixelSize: CGSize?) {
        guard let pixelSize else {
            sizeLabel.isHidden = true
            return
        }
        let text = "\(Int(pixelSize.width.rounded())) × \(Int(pixelSize.height.rounded()))"
        if text != sizeLabelText {
            sizeLabelText = text
            sizeLabel.setText(text)
        }
        let size = sizeLabel.frame.size
        var origin = CGPoint(x: region.minX, y: region.maxY + 8)
        if origin.y + size.height > bounds.maxY - 2 {
            origin = CGPoint(x: region.minX + 8, y: region.maxY - size.height - 8)
        }
        origin.x = min(max(origin.x, bounds.minX + 2), bounds.maxX - size.width - 2)
        sizeLabel.setFrameOrigin(origin)
        sizeLabel.isHidden = false
    }

    // MARK: - 鼠标

    /// 点击未成为焦点的遮罩（例如另一块屏幕上的）时，第一下点击也直接生效
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        // activeAlways：Velos 还没切到前台时也能收到鼠标移动事件
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseMoved, .cursorUpdate, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    private func globalPoint(_ event: NSEvent) -> NSPoint {
        window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
    }

    /// 指针随位置变化（控制点、选区内外），所以不用固定的 cursor rect，而是每次移动时设置
    private func updateCursor(_ point: NSPoint) {
        handler?.overlayCursor(at: point).set()
    }

    override func cursorUpdate(with event: NSEvent) {
        updateCursor(globalPoint(event))
    }

    override func mouseEntered(with event: NSEvent) {
        let point = globalPoint(event)
        handler?.overlayMouseMoved(to: point)
        updateCursor(point)
    }

    override func mouseMoved(with event: NSEvent) {
        let point = globalPoint(event)
        handler?.overlayMouseMoved(to: point)
        updateCursor(point)
    }

    override func mouseDown(with event: NSEvent) {
        let point = globalPoint(event)
        handler?.overlayMouseDown(at: point, clicks: event.clickCount)
        updateCursor(point)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = globalPoint(event)
        handler?.overlayMouseDragged(to: point)
        updateCursor(point)
    }

    override func mouseUp(with event: NSEvent) {
        let point = globalPoint(event)
        handler?.overlayMouseUp(at: point)
        updateCursor(point)
    }

    override func rightMouseDown(with event: NSEvent) {
        let point = globalPoint(event)
        handler?.overlayRightMouseDown(at: point)
        updateCursor(point)
    }
}
