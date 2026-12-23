import SwiftUI

/// 晾衣绳：开关，和绳上看不出来的操作（小技巧）
struct ClotheslineSettingsView: View {
    @ObservedObject private var prefs = Preferences.shared

    var body: some View {
        SettingsPane {
            SettingsSection {
                SwitchRow(title: "使用晾衣绳", isOn: $prefs.clotheslineEnabled)
                SettingsRow(title: "鼠标推到屏幕顶放下") {
                    GlassSegmented(options: pushKeys, selection: pushKey, segmentWidth: 168 / 5)   // 和下面一行一样宽
                }
                .disabled(!prefs.clotheslineEnabled)
                SettingsRow(title: "留住最近") {
                    GlassSegmented(options: ScreenshotHistory.keepChoices.map { ($0, "\($0) 张") },
                                  selection: $prefs.clotheslineKeep, segmentWidth: 56)
                }
                .disabled(!prefs.clotheslineEnabled)
            }

            // 只列绳上看不出来的操作：左边做什么，右边怎么做
            SettingsSection(title: "小技巧") {
                tip("复制", "单击")
                tip("看大图", "按住或点按空格")
                tip("多选", "⌘ / ⇧ 单击")
                tip("放回刚取下的", "⌘Z")
                tip("更多", "右键")
            }
        }
    }

    /// 推的时候按住哪个键；nil 是关
    private var pushKeys: [(value: ClotheslineModifier?, title: String)] {
        [(nil, "关")] + ClotheslineModifier.allCases.map { ($0, $0.symbol) }
    }

    private var pushKey: Binding<ClotheslineModifier?> {
        Binding(get: { prefs.clotheslineHover ? prefs.clotheslineModifier : nil },
                set: { key in
                    if let key { prefs.clotheslineModifier = key }
                    prefs.clotheslineHover = key != nil
                })
    }

    /// 一条小技巧：右边是怎么做，用小标签显示
    private func tip(_ title: String, _ how: String) -> some View {
        SettingsRow(title: title) {
            Text(how)
                .font(.system(size: 12))
                .foregroundStyle(Color.ink)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .glassWell()
        }
    }
}
