import SwiftUI

/// 截图：截完做什么、文件、画面
struct ScreenshotSettingsView: View {
    @ObservedObject private var prefs = Preferences.shared

    var body: some View {
        SettingsPane {
            SettingsSection {
                SwitchRow(title: "截完复制", isOn: $prefs.screenshotCopyToClipboard)
                SwitchRow(title: prefs.clotheslineEnabled ? "截完放下晾衣绳" : "截完显示缩略图",
                          caption: leavesNothing ? "⚠️ 截图后什么都不会留下" : nil,
                          isOn: $prefs.screenshotShowThumbnail)
                SwitchRow(title: "截完存成文件", isOn: $prefs.screenshotSaveToFile)
            }

            SettingsSection {
                FolderRow(kind: .screenshot, path: $prefs.screenshotDirectoryPath)
                SettingsRow(title: "格式") {
                    GlassSegmented(options: [(ImageFormat.png, "PNG"), (.heic, "HEIC"), (.jpeg, "JPEG")],
                                  selection: $prefs.imageFormat)
                }
            }

            SettingsSection {
                SwitchRow(title: "显示鼠标指针", isOn: $prefs.screenshotIncludesCursor)
                SwitchRow(title: "窗口加阴影", isOn: $prefs.windowShadow)
            }
        }
    }

    /// 开着晾衣绳时截图总会挂到绳上；没开时三项都关就什么都不留
    private var leavesNothing: Bool {
        !prefs.clotheslineEnabled && !prefs.screenshotCopyToClipboard && !prefs.screenshotSaveToFile && !prefs.screenshotShowThumbnail
    }
}
