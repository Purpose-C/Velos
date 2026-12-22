import AppKit
import SwiftUI

// 设置窗口的样子：和截图工具栏同一套浅色的玻璃（见 GlassStyle.swift）。
// - 整扇窗是一块浅色玻璃，设置分组是上面半透明的圆角卡片，按钮、开关、分段选择是小块的玻璃
// - 选中的是一小块透明的玻璃 + 杏色的图标和字，换位置时变成透镜滑过去，不回弹；开着的开关、主按钮是杏色
// - 每行左边标题、右边控件，不写说明文字（看不懂就改布局）
// 注意：只装了命令行工具时没有 SwiftUI 的宏插件，不能用 @State，界面状态一律放在 ObservableObject 里。

// MARK: - 配色

/// 设置窗口、翻译结果窗口（SwiftUI）的配色，和 AppKit 界面共用 Palette
extension Color {
    /// 杏色：开着的开关、主按钮
    static let accent = Color(nsColor: Palette.accent)
    /// 深一点的杏色：选中的图标和文字
    static let accentInk = Color(nsColor: Palette.accentInk)
    /// 珊瑚红：有问题的状态
    static let hot = Color(nsColor: Palette.hot)
    /// 文字和图标
    static let ink = Color(nsColor: Palette.ink)
    static let inkSecondary = Color(nsColor: Palette.secondaryInk)
    static let hover = Color(nsColor: Palette.hover)
    /// 卡片底色，卡片的细边和里面的分隔线
    static let card = Color(white: 1, opacity: 0.72)
    static let hairline = Color(white: 0, opacity: 0.07)
    /// 还没译好时占位的灰条
    static let track = Color(white: 0, opacity: 0.07)
}

// MARK: - 玻璃

extension View {
    /// 按钮的底：一块带颜色的胶囊玻璃，悬停、按下时会鼓起来、亮起来
    func glassButton(_ color: NSColor, isPressed: Bool, isEnabled: Bool) -> some View {
        background(CapsulePlate(color: color, isPressed: isPressed, isEnabled: isEnabled))
    }

    /// 按钮的底：选中时是一小块玻璃（和工具栏里选中的一样），平时淡淡的
    @ViewBuilder func selectable(_ selected: Bool, cornerRadius: CGFloat) -> some View {
        if selected {
            background(SelectedGlass(cornerRadius: cornerRadius))
        } else {
            glassWell(cornerRadius: cornerRadius)
        }
    }

    /// 输入框、分段选择的轨道、小标签的底：淡淡的灰色玻璃。cornerRadius 是 nil 时是胶囊形
    func glassWell(cornerRadius: CGFloat? = nil) -> some View { background(WellGlass(cornerRadius: cornerRadius)) }
}

private struct WellGlass: NSViewRepresentable {
    let cornerRadius: CGFloat?
    func makeNSView(context: Context) -> GlassBead { GlassBead(color: GlassTrack.gray, frost: GlassBead.wellFrost, cornerRadius: cornerRadius) }
    func updateNSView(_ view: GlassBead, context: Context) {}
}

private struct SelectedGlass: NSViewRepresentable {
    let cornerRadius: CGFloat
    func makeNSView(context: Context) -> GlassBead { GlassBead(cornerRadius: cornerRadius) }
    func updateNSView(_ view: GlassBead, context: Context) {}
}

private struct CapsulePlate: NSViewRepresentable {
    let color: NSColor, isPressed: Bool, isEnabled: Bool
    func makeNSView(context: Context) -> GlassPlate { GlassPlate(color: color, blending: .withinWindow) }
    func updateNSView(_ view: GlassPlate, context: Context) {
        view.color = color
        view.isButton = isEnabled
        view.isPressed = isPressed
    }
}

/// 从上往下一行行、选中一行的列表：选中的那行下面垫着和工具栏一样的滑块（SlidingSelection）
struct SelectionList<Rows: View>: NSViewRepresentable {
    let rowHeight: CGFloat
    let index: Int
    @ViewBuilder let rows: Rows

    func makeNSView(context: Context) -> SelectionListView<Rows> { SelectionListView(rows: rows, rowHeight: rowHeight, index: index) }
    func updateNSView(_ view: SelectionListView<Rows>, context: Context) { view.update(rows: rows, index: index) }
}

final class SelectionListView<Rows: View>: NSView {
    private let host: NSHostingView<Rows>
    private let selection = SlidingSelection()
    private let rowHeight: CGFloat
    private var index: Int

    init(rows: Rows, rowHeight: CGFloat, index: Int) {
        host = NSHostingView(rootView: rows)
        self.rowHeight = rowHeight
        self.index = index
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        addSubview(selection)
        addSubview(host)
        selection.contents = { [weak self] in self.map { [$0.host] } ?? [] }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 从上往下第 index 行（滑块要求父视图的坐标是从下往上的）
    private var slot: CGRect {
        CGRect(x: 0, y: bounds.maxY - CGFloat(index + 1) * rowHeight, width: bounds.width, height: rowHeight).insetBy(dx: 0, dy: 1)
    }

    func update(rows: Rows, index: Int) {
        host.rootView = rows
        guard index != self.index else { return }
        self.index = index
        host.layoutSubtreeIfNeeded()   // 滑块经过时放大的是换好颜色的字
        selection.move(to: slot)
    }

    override func layout() {
        super.layout()
        guard host.frame != bounds else { return }
        host.frame = bounds
        selection.move(to: slot, animated: false)
    }
}

// MARK: - 面板骨架

/// 所有设置面板的统一外观：一列分组卡片，放在设置窗口右侧（可滚动）
struct SettingsPane<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            content
        }
        .padding(.horizontal, 24)
        .padding(.top, 2)
        .padding(.bottom, 24)
    }
}

/// 一组设置：小标题 + 圆角卡片。行与行之间的分隔线自动画（第一行上面不画）
struct SettingsSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.inkSecondary)
                .padding(.leading, 8)
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        if index > 0 {
                            // 1 点宽：在 1x 屏上也对齐像素，不会时有时无
                            Rectangle().fill(Color.hairline).frame(height: 1).padding(.horizontal, 13)
                        }
                        row
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.hairline, lineWidth: 0.5))
        }
    }
}

/// 卡片里的一行：左边标题，右边控件。caption 只用来显示状态或出错原因，不写说明
struct SettingsRow<Accessory: View>: View {
    let title: String
    var caption: String? = nil
    /// 从属于上一行的选项：往里缩一点
    var indented = false
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.ink)
                if let caption {
                    Text(caption)
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(Color.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            accessory
        }
        .padding(.leading, indented ? 30 : 14)
        .padding(.trailing, 13)
        .padding(.vertical, 9)
        .frame(minHeight: 44)
    }
}

// MARK: - 控件

/// 开关（LiquidSwitch）
struct GlassSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        GlassSwitch(isOn: configuration.$isOn)
    }
}

private struct GlassSwitch: NSViewRepresentable {
    @Binding var isOn: Bool

    func makeNSView(context: Context) -> LiquidSwitch {
        let view = LiquidSwitch()
        view.set(isOn, animated: false)
        return view
    }

    func updateNSView(_ view: LiquidSwitch, context: Context) {
        view.action = { isOn.toggle() }
        view.isEnabled = context.environment.isEnabled
        view.set(isOn, animated: view.window != nil)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: LiquidSwitch, context: Context) -> CGSize? { LiquidSwitch.size }
}

/// 一行里只有开关
struct SwitchRow: View {
    let title: String
    var caption: String? = nil
    var indented = false
    @Binding var isOn: Bool

    var body: some View {
        SettingsRow(title: title, caption: caption, indented: indented) {
            Toggle("", isOn: $isOn).toggleStyle(GlassSwitchStyle()).labelsHidden()
        }
    }
}

/// 分段选择：凹下去的轨道上，选中的那一段是会滑动的玻璃 + 杏色的字（和工具栏里选中的工具一样）
struct GlassSegmented<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    /// 每一段的宽度（让同一页里的分段控件对齐）
    var segmentWidth: CGFloat = 62

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Segments(titles: options.map(\.title), index: options.firstIndex { $0.value == selection } ?? 0) { selection = options[$0].value }
            .frame(width: segmentWidth * CGFloat(options.count) - 4, height: 22)
            .padding(2)
            .glassWell()
            .opacity(isEnabled ? 1 : 0.45)
    }
}

private struct Segments: NSViewRepresentable {
    let titles: [String]
    let index: Int
    let onSelect: (Int) -> Void

    func makeNSView(context: Context) -> SegmentedPill {
        let view = SegmentedPill(titles: titles, help: nil, fontSize: 12)
        view.selectedIndex = index
        return view
    }

    func updateNSView(_ view: SegmentedPill, context: Context) {
        view.onSelect = onSelect
        view.isEnabled = context.environment.isEnabled
        view.selectedIndex = index
    }
}

/// 玻璃胶囊按钮；prominent 为杏色
struct CapsuleButtonStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .foregroundStyle(prominent ? Color.white : Color.ink)
            .padding(.horizontal, 12)
            .frame(height: 24)
            .glassButton(prominent ? Palette.accent : Palette.button, isPressed: configuration.isPressed, isEnabled: isEnabled)
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Capsule())
    }
}

/// 下拉选择：玻璃胶囊上写着现在选的，点开是系统菜单
struct GlassPopup<Items: View>: View {
    let title: String
    @ViewBuilder var items: Items

    var body: some View {
        Menu {
            items
        } label: {
            HStack(spacing: 5) {
                Text(title).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Color.inkSecondary)
            }
        }
        .menuStyle(.button)
        .buttonStyle(CapsuleButtonStyle())
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

// MARK: - 窗口

/// 窗口背景：一整块浅色玻璃（设置窗口、翻译结果窗口共用）
struct GlassWindowBackground: View {
    var body: some View {
        WindowPlate()
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

private struct WindowPlate: NSViewRepresentable {
    func makeNSView(context: Context) -> GlassPlate {
        // 比工具栏白：窗口里字多。不用圆角：窗口自己会裁（全屏时窗口也没有圆角）
        GlassPlate(color: NSColor(srgbRed: 0.965, green: 0.965, blue: 0.975, alpha: 0.82), cornerRadius: 0, blending: .behindWindow)
    }

    func updateNSView(_ view: GlassPlate, context: Context) {}
}

/// 放在滚动内容的背景里：滚动条只在滚动时浮出来一根细条。
/// 接着鼠标时系统默认一直显示一条带底色的粗滚动条，压在玻璃上很突兀
struct OverlayScrollers: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Probe() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard window != nil else { return }
            apply()
            // 插拔鼠标、窗口刚打开时系统会改回粗的：等它改完再设一次
            NotificationCenter.default.addObserver(self, selector: #selector(applyLater),
                                                   name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
            applyLater()
        }

        @objc private func applyLater() { DispatchQueue.main.async { [weak self] in self?.apply() } }
        private func apply() { enclosingScrollView?.scrollerStyle = .overlay }
    }
}
