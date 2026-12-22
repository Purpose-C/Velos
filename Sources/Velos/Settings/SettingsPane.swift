import AppKit
import SwiftUI

// 设置窗口的样子：和截图工具栏同一套深色的系统玻璃（见 GlassStyle.swift）。
// - 整扇窗是一块深色玻璃，设置分组是上面半透明的圆角卡片，按钮、开关、分段选择是小块的玻璃
// - 选中的是暗的圆角块 + 杏色的图标和字，换位置时滑过去，不回弹；开着的开关、主按钮是杏色
// - 每行左边标题、右边控件，不写说明文字（看不懂就改布局）
// 注意：只装了命令行工具时没有 SwiftUI 的宏插件，不能用 @State，界面状态一律放在 ObservableObject 里。

// MARK: - 配色

/// 设置窗口、翻译结果窗口（SwiftUI）的配色，和 AppKit 界面共用 Palette
extension Color {
    /// 杏色：开着的开关、主按钮
    static let accent = Color(nsColor: Palette.accent)
    /// 亮一点的杏色：选中的图标和文字
    static let accentInk = Color(nsColor: Palette.accentInk)
    /// 珊瑚红：有问题的状态
    static let hot = Color(nsColor: Palette.hot)
    /// 文字和图标
    static let ink = Color(nsColor: Palette.ink)
    static let inkSecondary = Color(nsColor: Palette.secondaryInk)
    static let selection = Color(nsColor: Palette.selection)
    static let selectionEdge = Color(nsColor: Palette.selectionEdge)
    static let hover = Color(nsColor: Palette.hover)
    /// 卡片底色，卡片的细边和里面的分隔线
    static let card = Color(white: 1, opacity: 0.06)
    static let hairline = Color(white: 1, opacity: 0.09)
    /// 按钮、关着的开关、分段选择、输入框的底色
    static let track = Color(white: 1, opacity: 0.10)
}

// MARK: - 玻璃

extension View {
    /// 垫一块带颜色的玻璃在下面（macOS 26 以前只有颜色和一圈细边）。
    /// 颜色给两遍，原因见 GlassPlate
    func glass(_ color: Color, in shape: some InsettableShape) -> some View {
        background {
            ZStack {
                shape.fill(color)
                if #available(macOS 26, *) {
                    Color.clear.glassEffect(.regular.tint(color), in: shape)
                } else {
                    shape.strokeBorder(Color.hairline)
                }
            }
        }
    }
}

/// 标出选中项的圆角块，换位置时滑过去（和工具栏的 SlidingSelection 同一个动作）
struct SelectionBlock: View {
    /// 选中块的位置（在这一层里的坐标）
    let rect: CGRect
    var cornerRadius = SlidingSelection.cornerRadius

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.selection)
            .strokeBorder(Color.selectionEdge)
            .frame(width: rect.width, height: rect.height)
            .offset(x: rect.minX, y: rect.minY)
            .animation(Motion.slide, value: rect.origin)   // 只有换了位置才滑，窗口改大小时不跟着动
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

/// 开关：玻璃的轨道（开着是杏色），上面一颗白色滑块
struct GlassSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        GlassSwitch(isOn: configuration.$isOn)
    }
}

private struct GlassSwitch: View {
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var isEnabled

    private static let size = CGSize(width: 40, height: 22)
    /// 滑块：比轨道矮一点、宽一点（胶囊形），留 2 点边
    private static let knob = CGSize(width: 24, height: 18)
    private static let inset: CGFloat = 2

    var body: some View {
        let size = Self.size, knob = Self.knob, inset = Self.inset
        Button { isOn.toggle() } label: {
            Capsule()
                .fill(Color(white: 1, opacity: 0.95))
                .shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
                .frame(width: knob.width, height: knob.height)
                .offset(x: isOn ? size.width - inset - knob.width : inset)
                .animation(Motion.slide, value: isOn)
                .frame(width: size.width, height: size.height, alignment: .leading)
                .glass(isOn ? .accent : .track, in: Capsule())
                .animation(.easeOut(duration: 0.2), value: isOn)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? "开" : "关")
    }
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

/// 分段选择：玻璃胶囊上，选中的那一段是会滑动的圆角块 + 杏色的字（和工具栏里选中的工具一样）
struct GlassSegmented<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    /// 每一段的宽度（让同一页里的分段控件对齐）
    var segmentWidth: CGFloat = 62

    @Environment(\.isEnabled) private var isEnabled
    private let height: CGFloat = 26
    /// 选中块和轨道边缘之间留的空
    private let inset: CGFloat = 2

    var body: some View {
        let index = CGFloat(options.firstIndex { $0.value == selection } ?? 0)
        ZStack(alignment: .topLeading) {
            SelectionBlock(rect: CGRect(x: index * segmentWidth + inset, y: inset,
                                        width: segmentWidth - inset * 2, height: height - inset * 2),
                           cornerRadius: (height - inset * 2) / 2)
            HStack(spacing: 0) {
                ForEach(options.indices, id: \.self) { i in
                    let selected = options[i].value == selection
                    Button { selection = options[i].value } label: {
                        Text(options[i].title)
                            .font(.system(size: 12, weight: selected ? .semibold : .medium, design: .rounded))
                            .foregroundStyle(selected ? Color.accentInk : Color.ink)
                            .lineLimit(1)
                            .frame(width: segmentWidth, height: height)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .frame(width: segmentWidth * CGFloat(options.count), height: height)
        .glass(.track, in: Capsule())
        .opacity(isEnabled ? 1 : 0.45)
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
            .glass(prominent ? .accent : .track, in: Capsule())
            .brightness(configuration.isPressed ? 0.12 : 0)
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

/// 窗口背景：一整块深色玻璃（设置窗口、翻译结果窗口共用）
struct GlassWindowBackground: View {
    var body: some View {
        WindowPlate()
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

private struct WindowPlate: NSViewRepresentable {
    func makeNSView(context: Context) -> GlassPlate {
        // 比工具栏暗：窗口里字多。不用圆角：窗口自己会裁（全屏时窗口也没有圆角）
        GlassPlate(color: NSColor(white: 0, alpha: 0.84), cornerRadius: 0, blending: .behindWindow)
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
            enclosingScrollView?.scrollerStyle = .overlay
        }
    }
}
