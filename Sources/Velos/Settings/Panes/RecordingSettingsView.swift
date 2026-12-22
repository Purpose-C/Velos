import SwiftUI

/// 录屏：文件、画质、录制时。声音、麦克风、鼠标指针、帧率在录屏条上直接选，这里不重复
struct RecordingSettingsView: View {
    @ObservedObject private var prefs = Preferences.shared

    var body: some View {
        SettingsPane {
            SettingsSection {
                FolderRow(kind: .recording, path: $prefs.recordingDirectoryPath)
                SettingsRow(title: "画质") {
                    GlassSegmented(options: RecordingResolution.allCases.map { ($0, $0.title) }, selection: $prefs.recordingResolution)
                }
            }

            SettingsSection {
                SwitchRow(title: "3 秒倒计时", isOn: $prefs.recordingCountdown)
                SwitchRow(title: "标出鼠标点击", isOn: $prefs.highlightClicks)
            }
        }
    }
}
