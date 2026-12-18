// 晾衣绳的界面移植自 Tendedero（https://github.com/alejandrobujan/tendedero）的 LineView、PeggedView，
// 以及它的修改分支 Picline（https://github.com/Xinguangcuican/Picline）。
// Copyright (c) 2026 Alejandro Buján，MIT 许可证（全文见仓库根目录 THIRD_PARTY_NOTICES.md）。
// 卡片的层次（窗口浮在玻璃框里、两层影子、照片边上的细线）照 Tendedero 的网站 https://tendedero.app 的 css/site.css。
// 改动：去掉了搜索、文字便签；选中只在右上角打勾；夹子是 Velos 的杏色；文字改成中文。

import SwiftUI

/// 绳子和卡片的尺寸（点）
enum ClotheslineLayout {
    nonisolated static let photoMaxHeight: CGFloat = 104
    nonisolated static let cardWidth: CGFloat = 150
    /// 照片最小多大：再小的话，左上角的图钉和右上角的 ✕ 会挤在一起、伸到卡片外面，点不准
    nonisolated static let photoMinSize = CGSize(width: 64, height: 44)
    /// 照片最大多大（卡片宽度减去两边留的空）
    nonisolated static let photoMaxSize = CGSize(width: cardWidth - 14, height: photoMaxHeight)

    /// 照片在卡片里多大：按比例放进最大尺寸。太扁、太长的图短边保持最小尺寸，多出来的裁掉不显示
    nonisolated static func photoSize(for size: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return photoMaxSize }
        let aspect = shownAspect(size.width / size.height)
        let width = min(photoMaxSize.width, photoMaxSize.height * aspect)
        return CGSize(width: width, height: width / aspect)
    }

    /// 显示出来的宽高比：限制在最小尺寸允许的范围里
    nonisolated private static func shownAspect(_ aspect: CGFloat) -> CGFloat {
        min(max(aspect, photoMinSize.width / photoMaxSize.height), photoMaxSize.width / photoMinSize.height)
    }

    /// 图里显示出来的那一块（像素，左上角为原点）：太长的从顶上开始，太扁的从左边开始；一般的图就是整张
    nonisolated static func shownRect(of size: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else { return .zero }
        let aspect = size.width / size.height, shown = shownAspect(aspect)
        return shown < aspect ? CGRect(x: 0, y: 0, width: (size.height * shown).rounded(), height: size.height)
            : shown > aspect ? CGRect(x: 0, y: 0, width: size.width, height: (size.width / shown).rounded())
            : CGRect(origin: .zero, size: size)
    }

    nonisolated static let spacing: CGFloat = cardWidth + 24
    nonisolated static let panelHeight: CGFloat = photoMaxHeight + 106
    static let ropeTop: CGFloat = 10
    static let pinAbove: CGFloat = 9.5

    /// 绳子从屏幕一边垂到另一边，中间往下坠一点（抛物线）
    static func sag(width: CGFloat) -> CGFloat { min(30, width * 0.018) }

    static func ropeY(x: CGFloat, width: CGFloat) -> CGFloat {
        guard width > 0 else { return ropeTop }
        let f = x / width
        return ropeTop + 4 * sag(width: width) * f * (1 - f)
    }

    /// 这么宽的屏幕一次放得下几张（3 ~ 12 张）
    nonisolated static func capacity(width: CGFloat) -> Int { max(3, min(12, Int((width - 200) / spacing))) }

    /// 量卡片位置用的坐标（绳子挂好时和窗口坐标一样，左上角为原点）
    static let space = "clothesline"

    /// 钉住的照片在能滚动的绳子上留在左头不动（钉住的太多、几乎占满时就不留，一起滚）
    static func anchorsPinned(_ pinned: Int, visible: Int) -> Bool { pinned > 0 && pinned < visible - 1 }

    /// 照片间隔 spacing 居中挂。比一屏多时：最新的停在最右边，左右滑（scroll）看更早的；
    /// 前 pinned 张是钉住的，留在左头不动，其余在它们后面滚
    static func x(index: Int, count: Int, width: CGFloat, visible: Int, scroll: CGFloat = 0, pinned: Int = 0) -> CGFloat {
        guard count > visible else { return width / 2 + (CGFloat(index) - CGFloat(count - 1) / 2) * spacing }
        let newest = width / 2 + CGFloat(visible - 1) * spacing / 2
        if anchorsPinned(pinned, visible: visible), index < pinned { return newest - CGFloat(visible - 1 - index) * spacing }
        return newest - CGFloat(count - 1 - index) * spacing + scroll
    }

    /// 最多能往右滑多远（看到最早的那张）
    static func maxScroll(count: Int, visible: Int) -> CGFloat { CGFloat(max(0, count - visible)) * spacing }

    /// 在能滚动的绳子上，这张露出多少：1 是完整露出来；滑到屏幕边上、钉住的那几张后面时慢慢变淡，提示那边还有
    static func visibility(x: CGFloat, index: Int, count: Int, width: CGFloat, visible: Int, pinned: Int) -> CGFloat {
        guard count > visible else { return 1 }
        let anchored = anchorsPinned(pinned, visible: visible)
        if anchored, index < pinned { return 1 }
        let firstSlot = width / 2 - CGFloat(visible - 1) * spacing / 2 + CGFloat(anchored ? pinned : 0) * spacing
        let lastSlot = width / 2 + CGFloat(visible - 1) * spacing / 2
        // 从最边上的位置再往外滑一格，正好淡完；左右都没有钉住的时候，多留一点在屏幕边上看得见
        let fade = anchored ? spacing * 0.6 : spacing * 1.35
        return min(1, max(0, 1 - max(firstSlot - x, 0) / fade), max(0, 1 - max(x - lastSlot, 0) / (spacing * 1.35)))
    }
}

struct ClotheslineView: View {
    @ObservedObject var model: ClotheslineModel

    private var items: [ClotheslineItem] { model.items }
    private var pinned: Int { model.pinnedLead }

    private func cardX(_ index: Int, width: CGFloat) -> CGFloat {
        ClotheslineLayout.x(index: index, count: items.count, width: width, visible: model.visibleCount, scroll: model.scroll, pinned: pinned)
    }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .topLeading) {
                Rope(width: width)

                // 空绳子：一句提示；第一次使用：多写一句怎么把绳子叫下来（有照片时写在照片下面）
                if let coaching = model.coachingText {
                    Text(coaching)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(.regularMaterial, in: Capsule())
                        .position(x: width / 2, y: items.isEmpty ? ClotheslineLayout.ropeY(x: width / 2, width: width) + 40
                                                                 : ClotheslineLayout.panelHeight + 18)
                        .transition(.opacity)
                } else if items.isEmpty {
                    Text("截一张图，它就会挂在这里")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.regularMaterial, in: Capsule())
                        .position(x: width / 2, y: ClotheslineLayout.ropeY(x: width / 2, width: width) + 34)
                        .transition(.opacity)
                }

                if let x = knotX(width: width) {
                    Knot()
                        .position(x: x, y: ClotheslineLayout.ropeY(x: x, width: width) + 0.5)
                        .transition(.opacity)
                }

                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let x = cardX(index, width: width)
                    let shown = ClotheslineLayout.visibility(x: x, index: index, count: items.count, width: width,
                                                             visible: model.visibleCount, pinned: pinned)
                    let ropeY = ClotheslineLayout.ropeY(x: x, width: width)
                    PeggedView(item: item, model: model, isShown: shown > 0)
                        .frame(width: ClotheslineLayout.cardWidth, height: ClotheslineLayout.panelHeight - ropeY, alignment: .top)
                        .opacity(shown)
                        .allowsHitTesting(shown > 0.5)
                        .zIndex(index < pinned ? 1 : 0)   // 别的从钉住的后面滑过去
                        // 挂上来：从上面落下；拿走（拖走、取下）：缩小淡出
                        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: -30)),
                                                removal: .scale(scale: 0.4, anchor: .top).combined(with: .opacity)))
                        .position(x: x, y: ropeY - ClotheslineLayout.pinAbove + (ClotheslineLayout.panelHeight - ropeY) / 2)
                }
            }
            // 卡片的位置在这个坐标里量：不跟着绳子滑下来 / 收上去的那段动画走，量到的始终是挂好时的位置
            // （截图飞过来时绳子还在往下滑，量窗口坐标会量到半空中，飞过头）
            .coordinateSpace(name: ClotheslineLayout.space)
            .animation(.spring(response: 0.55, dampingFraction: 0.78), value: items.map(\.id))
            .animation(.spring(response: 0.55, dampingFraction: 0.78), value: items.map(\.pinned))
            .animation(.easeInOut(duration: 0.3), value: items.isEmpty)
            // 收起时整条绳子藏在屏幕顶上，从菜单栏下面滑出来，就像自动隐藏的程序坞
            .offset(y: model.revealed ? 0 : -(ClotheslineLayout.panelHeight + 12))
            .animation(model.revealed ? .spring(response: 0.42, dampingFraction: 0.82) : .easeIn(duration: 0.22),
                       value: model.revealed)
        }
        .onPreferenceChange(HitRectsKey.self) { rects in
            MainActor.assumeIsolated { model.hitRects = rects }
        }
    }

    /// 绳结：钉住的那几张右边打一个结，结左边的都是钉住的
    private func knotX(width: CGFloat) -> CGFloat? {
        guard pinned > 0 else { return nil }
        let last = cardX(pinned - 1, width: width)
        // 能滚动时结跟着钉住的留在原地，后面的从结那里滑进去
        if items.count > model.visibleCount || pinned == items.count { return last + ClotheslineLayout.spacing / 2 }
        return (last + cardX(pinned, width: width)) / 2
    }
}

/// 绳结：结左边挂着的都是钉住的
private struct Knot: View {
    var body: some View {
        ZStack {
            Ellipse()
                .fill(Color(white: 0.5))
                .frame(width: 7, height: 5.5)
                .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
            Path { p in
                p.move(to: CGPoint(x: 3.5, y: 3))
                p.addQuadCurve(to: CGPoint(x: 1.5, y: 11), control: CGPoint(x: 3.8, y: 7))
                p.move(to: CGPoint(x: 4, y: 3))
                p.addQuadCurve(to: CGPoint(x: 6.5, y: 10), control: CGPoint(x: 4.5, y: 7))
            }
            .stroke(Color(white: 0.55), style: StrokeStyle(lineWidth: 1, lineCap: .round))
            .frame(width: 8, height: 12)
            .offset(y: 5)
        }
        .allowsHitTesting(false)
    }
}

/// 一张照片和它的夹子：挂上去时荡一下，有风时轻轻晃
struct PeggedView: View {
    let item: ClotheslineItem
    @ObservedObject var model: ClotheslineModel
    /// 滑到看不见的地方了：只占位、不画（挂 100 张时放下绳子、滑动都不卡）
    var isShown = true

    /// 卡片自己的动画状态（命令行工具没有 SwiftUI 的宏插件，不能用 @State，改用一个小的 ObservableObject）
    @StateObject private var motion = CardMotion()
    private var swing: Double { motion.swing }
    private var arrived: Bool { motion.arrived }
    private var hovering: Bool { motion.hovering }

    private var copied: Bool { model.doneIDs.contains(item.id) }
    private var selected: Bool { model.selectedIDs.contains(item.id) }
    private var dragging: Bool { model.draggingID == item.id }
    /// 浮起来：鼠标停在上面，或正被拖着（拖的时候鼠标已经不在卡片上，但不要因此缩回去）
    private var lifted: Bool { hovering || dragging }

    var body: some View {
        Group {
            if isShown {
                VStack(spacing: -12) {
                    Clothespin(pinned: item.pinned).zIndex(1)
                    card
                }
            } else {
                Color.clear.frame(width: photoSize.width, height: photoSize.height)
            }
        }
        .rotationEffect(.degrees(swing + item.tilt), anchor: .top)
        .offset(y: arrived ? 0 : -46)
        // 截图还在飞过来：先藏着，飞到了直接出现（飞过来的那张和它一模一样，正好盖在上面，再在上面淡掉）
        .opacity(arrived && model.flyingID != item.id ? 1 : 0)
        .transaction { if model.flyingID == item.id { $0.animation = nil } }
        .onChange(of: model.flyingID == item.id) { was, now in if was && !now { land() } }
        .onAppear(perform: arrive)
        .onChange(of: model.gust) { _, _ in breeze() }
        .onChange(of: copied) { _, isCopied in if isCopied { nudge(3) } }
    }

    private var photoSize: CGSize { ClotheslineLayout.photoSize(for: item.thumb.size) }

    /// 窗口截图（四角透明）浮在玻璃框里，四周留一点边、下面有影子，像一扇小窗口；其他截图铺满
    @ViewBuilder private var photo: some View {
        let image = Image(nsImage: item.thumb).resizable().interpolation(.high)
        if item.floats {
            image
                .scaledToFit()
                .shadow(color: .black.opacity(0.22), radius: 5, y: 3)
                .padding(CardFrame.floatInsets)
                .frame(width: photoSize.width, height: photoSize.height)
        } else {
            image
                .aspectRatio(contentMode: .fill)
                .frame(width: photoSize.width, height: photoSize.height, alignment: .topLeading)
        }
    }

    private var card: some View {
        photo
            // 同心圆角：照片的圆角 = 框的圆角 − 内边距
            .clipShape(RoundedRectangle(cornerRadius: CardFrame.radius - CardFrame.inset, style: .continuous))
            .overlay(PhotoEdge(cornerRadius: CardFrame.radius - CardFrame.inset))
            .padding(CardFrame.inset)
            .glassFrame(cornerRadius: CardFrame.radius)
            // 选中只在右上角打个勾（不加边框）
            .overlay(alignment: .bottom) {
                // 选中：下边中间打个勾（四个角是按钮）
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color(nsColor: WarmPalette.accent))
                        .font(.system(size: 17, weight: .semibold))
                        .padding(5)
                        .allowsHitTesting(false)
                }
            }
            // 鼠标停在上面：稍微浮起来。按下、开始拖时大小不变（不再缩一下又弹回来，那样看着像闪了两下），
            // 拖走时只平滑地变淡一次，表示它被拿起来了
            .background(CardShadow(cornerRadius: CardFrame.radius, lifted: lifted))
            .scaleEffect(lifted ? 1.035 : 1, anchor: .top)
            .opacity(dragging ? 0.45 : 1)
            .animation(.easeOut(duration: 0.2), value: dragging)
            .overlay {
                // 卡片上的按钮：画在这里，点击由盖在上面的 GrabView 按同样的位置处理（见 CardButton）
                GeometryReader { geo in
                    ForEach(CardButton.allCases, id: \.self) { button in
                        let frame = button.frame(in: geo.size)
                        let on = button == .pinOnLine && item.pinned
                        Glyph(button.symbol, size: button == .remove ? 11 : 13, weight: .bold)
                        .foregroundStyle(on ? Color.white : Color.primary)
                        .frame(width: frame.width, height: frame.height)
                        .background(on ? Circle().fill(Color(nsColor: WarmPalette.accent)) : nil)
                        .glassFrame(circle: true)
                        .position(x: frame.midX, y: frame.midY)
                        .opacity(hovering && !dragging ? 1 : 0)
                        .scaleEffect(hovering ? 1 : 0.6)
                    }
                }
                .allowsHitTesting(false)
            }
            .overlay(ClotheslineGrabArea(item: item, model: model))
            .overlay(alignment: .bottom) {
                if copied {
                    Label(model.doneText, systemImage: "checkmark")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .glassFrame(capsule: true)
                        .offset(y: 16)
                        .transition(.opacity.combined(with: .offset(y: -4)))
                }
            }
            .animation(.easeOut(duration: 0.18), value: hovering)
            .animation(.easeOut(duration: 0.2), value: copied)
            .onHover { motion.hovering = $0 }
            .background(
                GeometryReader { g in
                    Color.clear.preference(key: HitRectsKey.self, value: [item.id: g.frame(in: .named(ClotheslineLayout.space))])
                }
            )
    }

    private func arrive() {
        // 飞过来的那张：飞的过程中它先静止挂好，飞的图正好落在它上面（晃着的话落下时对不上）；落下后自己晃一下
        if model.flyingID == item.id {
            motion.swing = 0
            motion.arrived = true
            return
        }
        motion.swing = 16
        withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) { motion.arrived = true }
        withAnimation(.interpolatingSpring(stiffness: 46, damping: 2.6)) { motion.swing = 0 }
    }

    /// 飞到了：不跳，从静止轻轻晃一下（和 Picline 一样 2.2°）
    private func land() {
        nudge(2.2)
    }

    private func breeze() {
        guard model.flyingID != item.id else { return }   // 还在飞过来的那张不晃，落下时才对得上
        let delay = Double.random(in: 0...0.35)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard model.revealed else { return }
            nudge(Double.random(in: 1.6...3.4))
        }
    }

    private func nudge(_ degrees: Double) {
        guard model.revealed else { return }
        withAnimation(.easeOut(duration: 0.3)) { motion.swing = degrees }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            withAnimation(.interpolatingSpring(stiffness: 38, damping: 2.4)) { motion.swing = 0 }
        }
    }
}

/// 一张卡片的晃动、出现、悬停状态
@MainActor
final class CardMotion: ObservableObject {
    @Published var swing: Double = 0
    @Published var arrived = false
    @Published var hovering = false
}

enum CardFrame {
    static let radius: CGFloat = 16
    static let inset: CGFloat = 4
    /// 窗口截图四周留的边：下面多留一点，给影子
    static let floatInsets = EdgeInsets(top: 4, leading: 6, bottom: 7, trailing: 6)

    /// 这张图要不要浮在框里：四个角都透明（按窗口圆角截的、拉了圆角的），而且自己不带阴影和留边。
    /// 太扁、太长、在卡片上只显示一部分的不浮：切断的那一边留着空，看着像没截全
    static func floats(_ image: CGImage) -> Bool {
        let w = image.width, h = image.height
        let shown = ClotheslineLayout.shownRect(of: CGSize(width: w, height: h))
        guard w - Int(shown.width) <= 1, h - Int(shown.height) <= 1 else { return false }
        func isClear(_ x: Int, _ y: Int) -> Bool {
            image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)).map(ImageEncoder.hasTransparentCorner) ?? false
        }
        // 上边正中间也是透明的：截的时候已经带了阴影、留了边，原样放就好
        return isClear(0, 0) && isClear(w - 1, 0) && isClear(0, h - 1) && isClear(w - 1, h - 1) && !isClear(w / 2, 0)
    }

    /// 玻璃的底色：浅色外观偏白、深色外观偏深，后面的壁纸再花也干净
    static let glassTint = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 58 / 255, green: 56 / 255, blue: 70 / 255, alpha: 0.45)
            : NSColor(srgbRed: 247 / 255, green: 247 / 255, blue: 249 / 255, alpha: 0.6)
    })
}

/// 照片边上的细线：一圈极淡的深色线，浅色的图不会和框糊在一起；里面再一道亮边
struct PhotoEdge: View {
    let cornerRadius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape.strokeBorder(Color.black.opacity(0.06), lineWidth: 1)
            shape.strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
        }
        .allowsHitTesting(false)
    }
}

/// 卡片的影子：近处一层实一点、远处一层散一点。只画在卡片外面——玻璃是半透明的，影子垫在下面会透上来发灰
struct CardShadow: View {
    let cornerRadius: CGFloat
    var lifted = false
    /// 四周留出画影子的地方
    private static let room: CGFloat = 50

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape
            .fill(Color.black)
            .shadow(color: .black.opacity(lifted ? 0.20 : 0.16), radius: lifted ? 7 : 5, y: lifted ? 7 : 4)
            .shadow(color: .black.opacity(lifted ? 0.18 : 0.14), radius: lifted ? 16 : 12, y: lifted ? 10 : 6)
            .padding(Self.room)
            .mask {
                Rectangle()
                    .overlay(shape.padding(Self.room).blendMode(.destinationOut))
                    .compositingGroup()
            }
            .drawingGroup()   // 画成一张图：卡片一直在晃，不用每一帧重算影子
            .padding(-Self.room)
            .allowsHitTesting(false)
    }
}

extension View {
    /// 晾衣绳卡片（和卡片上的按钮、飞过来的那张）的玻璃：静止的透明玻璃——磨砂 + 一层干净的底色 + 上亮下淡的清楚亮边。
    /// 不用系统的液态玻璃：卡片一直在晃、在飞、被拖动，液态玻璃会跟着不停地折射、流动，
    /// 靠得近的几块还会融到一起，看着像在冒泡；静止的玻璃动起来也是干净的
    func glassFrame(cornerRadius: CGFloat = 0, circle: Bool = false, capsule: Bool = false) -> some View {
        let shape: AnyShape = circle ? AnyShape(Circle())
            : capsule ? AnyShape(Capsule())
            : AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        return background(CardFrame.glassTint, in: shape)
            .background(.ultraThinMaterial, in: shape)
            .overlay(
                shape.stroke(LinearGradient(colors: [Color.white.opacity(0.75), Color.white.opacity(0.18)],
                                            startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
            )
            .overlay(shape.stroke(Color.black.opacity(0.10), lineWidth: 0.5).padding(-0.5))
    }
}

/// 夹子：杏色的小金属夹，夹住绳子的地方有一道缝；钉住的是深灰色（一眼看出哪些不会被挤掉）
struct Clothespin: View {
    var pinned = false

    private let spaceGrey = LinearGradient(
        stops: [
            .init(color: Color(white: 0.30), location: 0),
            .init(color: Color(white: 0.47), location: 0.35),
            .init(color: Color(white: 0.38), location: 0.65),
            .init(color: Color(white: 0.24), location: 1),
        ],
        startPoint: .leading, endPoint: .trailing)

    private let metal = LinearGradient(
        stops: [
            // 铝色的夹子（像 Mac 的机身）
            .init(color: Color(red: 0.93, green: 0.70, blue: 0.52), location: 0),
            .init(color: Color(red: 1.00, green: 0.88, blue: 0.76), location: 0.35),
            .init(color: Color(red: 0.96, green: 0.78, blue: 0.62), location: 0.65),
            .init(color: Color(red: 0.85, green: 0.60, blue: 0.43), location: 1),
        ],
        startPoint: .leading, endPoint: .trailing)

    var body: some View {
        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
            .fill(pinned ? spaceGrey : metal)
            .frame(width: 9, height: 26)
            .overlay(
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .stroke(LinearGradient(colors: [Color.white.opacity(pinned ? 0.45 : 0.9), Color.black.opacity(0.18)],
                                           startPoint: .top, endPoint: .bottom), lineWidth: 0.6)
            )
            .overlay(alignment: .top) {
                Capsule().fill(Color.black.opacity(pinned ? 0.55 : 0.32)).frame(width: 5, height: 1.4).padding(.top, 8.5)
            }
            .shadow(color: .black.opacity(0.30), radius: 2, y: 1.5)
            .allowsHitTesting(false)
    }
}

/// 一根细细的中灰色绳子：浅色、深色背景上都看得清；两头淡出，像是从屏幕外面拉过来的
struct Rope: View {
    let width: CGFloat

    private var path: Path {
        Path { p in
            let top = ClotheslineLayout.ropeTop
            p.move(to: CGPoint(x: -20, y: top))
            p.addQuadCurve(to: CGPoint(x: width + 20, y: top),
                           control: CGPoint(x: width / 2, y: top + 2 * ClotheslineLayout.sag(width: width)))
        }
    }

    var body: some View {
        ZStack {
            path.stroke(Color.black.opacity(0.22), lineWidth: 1.4).offset(y: 1.2).blur(radius: 1.2)
            path.stroke(Color(white: 0.55), lineWidth: 1.2)
            path.stroke(Color.white.opacity(0.45), lineWidth: 0.4).offset(y: -0.35)
        }
        .mask(
            LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: 0.08),
                .init(color: .black, location: 0.92),
                .init(color: .clear, location: 1),
            ], startPoint: .leading, endPoint: .trailing)
        )
        .allowsHitTesting(false)
    }
}

struct HitRectsKey: PreferenceKey {
    static let defaultValue: [URL: CGRect] = [:]
    static func reduce(value: inout [URL: CGRect], nextValue: () -> [URL: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}
