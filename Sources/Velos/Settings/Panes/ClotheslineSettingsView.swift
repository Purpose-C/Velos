import SwiftUI

/// 晾衣绳：开关，和绳上看不见的操作（小技巧）
struct ClotheslineSettingsView: View {
    @ObservedObject private var prefs = Preferences.shared

    var body: some View {
        SettingsPane {
            SettingsSection(title: "晾衣绳") {
                SwitchRow(title: "使用晾衣绳", isOn: $prefs.clotheslineEnabled)
                SwitchRow(title: "按住 ⌥ 把鼠标推到屏幕顶，放下绳子", isOn: $prefs.clotheslineHover)
                    .disabled(!prefs.clotheslineEnabled)
                SettingsRow(title: "保留最新") {
                    GlassSegmented(options: ScreenshotHistory.keepChoices.map { ($0, "\($0) 张") },
                                  selection: $prefs.clotheslineKeep, segmentWidth: 56)
                }
                .disabled(!prefs.clotheslineEnabled)
            }

            // 绳上看不见的操作：一条一行，左边做什么，右边怎么做
            SettingsSection(title: "小技巧") {
                tip("放下来", "⌥ + 推到屏幕顶，或 \(prefs.clotheslineHotkey.displayString)")
                tip("看更早的", "双指左右滑，或滚轮")
                tip("复制", "单击图片")
                tip("钉在绳上", "左上角图钉")
                tip("取下", "右上角 ✕，或 Delete")
                tip("放回刚取下的", "⌘Z")
                tip("预览", "按住空格")
                tip("一直开着预览", "点按空格，再点按关上")
                tip("翻看其他几张", "预览时 ← →")
                tip("多选", "⌘ 单击 / ⇧ 单击")
                tip("放进别的 App", "拖过去")
                tip("存文件、共享", "右键")
            }
        }
    }

    /// 一条小技巧：右边是怎么做，用小标签显示
    private func tip(_ title: String, _ how: String) -> some View {
        SettingsRow(title: title) {
            Text(how)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(Color.inkSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.warmTrack))
        }
    }

}
