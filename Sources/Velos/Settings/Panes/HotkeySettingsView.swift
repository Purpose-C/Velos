import SwiftUI
import Carbon.HIToolbox

/// 快捷键：一行一个功能，左边区域、右边全屏。点击录制框后按下新的组合键；设置前检查冲突，有冲突时保留原来的快捷键并在那一行显示原因
struct HotkeySettingsView: View {
    @ObservedObject private var prefs = Preferences.shared
    @ObservedObject private var model = HotkeySettingsModel.shared

    private static let recorderSize = CGSize(width: 126, height: 28)

    var body: some View {
        SettingsPane {
            VStack(spacing: 7) {
                HStack(spacing: 8) {
                    Spacer()
                    Text("区域").frame(width: Self.recorderSize.width)
                    Text("全屏").frame(width: Self.recorderSize.width)
                }
                .font(.system(size: 12))
                .foregroundStyle(Color.inkSecondary)
                .padding(.trailing, 13)
                SettingsSection {
                    row([.screenshot, .screenshotFull])
                    row([.recording, .recordingFull])
                    row([.translate, .translateFull])
                }
            }
            SettingsSection {
                row([.clothesline])
            }
        }
        .onDisappear { model.messages.removeAll() }
    }

    /// 一个功能的一两个快捷键；改过的话前面多一个恢复默认
    private func row(_ actions: [HotkeyManager.Action]) -> some View {
        let messages = actions.compactMap { model.messages[$0] }
        let changed = actions.filter { prefs[keyPath: $0.preferenceKeyPath] != $0.defaultHotkey }
        return SettingsRow(title: actions[0].title, caption: messages.isEmpty ? nil : "⚠️ " + messages.joined(separator: "\n")) {
            HStack(spacing: 8) {
                if !changed.isEmpty {
                    Button { changed.forEach { model.record($0.defaultHotkey, for: $0) } } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.inkSecondary)
                            .frame(width: 18, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("恢复默认")
                    .accessibilityLabel("恢复默认")
                }
                ForEach(actions, id: \.self) { action in
                    HotkeyRecorder(action: action, hotkey: prefs[keyPath: action.preferenceKeyPath])
                        .frame(width: Self.recorderSize.width, height: Self.recorderSize.height)
                }
            }
        }
    }
}

/// 快捷键设置的界面状态（命令行工具没有宏插件，不能用 @State）
@MainActor
final class HotkeySettingsModel: ObservableObject {
    static let shared = HotkeySettingsModel()
    /// 每个快捷键最近一次设置失败的原因
    @Published var messages: [HotkeyManager.Action: String] = [:]

    func record(_ hotkey: Hotkey, for action: HotkeyManager.Action) {
        messages[action] = CaptureCoordinator.shared.setHotkey(hotkey, for: action)
    }

    /// 按住修饰键按了键，但按键没有传到 Velos（被 macOS 系统快捷键或其他程序直接处理了）
    func swallowed(modifiers: NSEvent.ModifierFlags, for action: HotkeyManager.Action) {
        let symbols = Hotkey.modifierSymbols(modifiers)
        let taken = HotkeyConflicts.systemShortcuts(with: modifiers)
        var text = "\(symbols) 加这个键已被系统或其他 App 占用。"
        if !taken.isEmpty {
            let list = taken.prefix(6).map { item in item.name.map { "\(item.hotkey.displayString)（\($0)）" } ?? item.hotkey.displayString }
            text += "已占用：" + list.joined(separator: "、") + (taken.count > 6 ? " 等" : "") + "。"
        }
        messages[action] = text
    }
}

/// SwiftUI 包装
struct HotkeyRecorder: NSViewRepresentable {
    let action: HotkeyManager.Action
    let hotkey: Hotkey

    func makeNSView(context: Context) -> HotkeyRecorderField {
        let field = HotkeyRecorderField(hotkey: hotkey)
        field.onRecorded = { [action] hotkey in HotkeySettingsModel.shared.record(hotkey, for: action) }
        field.onSwallowed = { [action] modifiers in HotkeySettingsModel.shared.swallowed(modifiers: modifiers, for: action) }
        field.onStart = { [action] in HotkeySettingsModel.shared.messages[action] = nil }
        return field
    }

    func updateNSView(_ field: HotkeyRecorderField, context: Context) {
        field.hotkey = hotkey
    }
}

/// 快捷键录制框：显示当前快捷键；点击后进入录制状态，实时显示正按着的修饰键，按下组合键即完成。
/// 录制期间暂停 Velos 的全部全局快捷键，免得按下去直接触发截图 / 录屏。
///
/// macOS 的系统快捷键（⇧⌘3、⌘空格等）在系统层面就被处理掉了，按键根本不会传给 App。
/// 系统虽然提供了临时停用系统快捷键的接口（PushSymbolicHotKeyMode），但要求 App 有「辅助功能」权限，
/// Velos 不申请这个权限，所以这类组合键无法录制。为了不让人以为「按了没反应」，这里检测按键被吞掉的情况并说明原因：
/// - 只收到了按键松开、没收到按下：说明按下被拦截了，按完整组合键处理（冲突检测会指出是哪个系统快捷键）
/// - 按住修饰键期间一个按键都没收到就全部松开了
/// - 按住修饰键时窗口失去焦点（例如 ⇧⌘5 会弹出系统截屏工具栏）
final class HotkeyRecorderField: NSView {
    var hotkey: Hotkey { didSet { needsDisplay = true } }
    var onRecorded: ((Hotkey) -> Void)?
    /// 按键被系统吞掉时回调：参数是当时按着的修饰键
    var onSwallowed: ((NSEvent.ModifierFlags) -> Void)?
    /// 开始录制时回调（清除上一次的提示）
    var onStart: (() -> Void)?

    /// 这一轮按住修饰键期间按过的修饰键（取并集）、有没有收到过按键
    private var heldModifiers: NSEvent.ModifierFlags = []
    private var receivedKey = false
    private var resignObserver: NSObjectProtocol?
    private static let relevantModifiers: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    private(set) var isRecording = false {
        didSet { needsDisplay = true }
    }
    private var liveModifiers: NSEvent.ModifierFlags = []

    init(hotkey: Hotkey) {
        self.hotkey = hotkey
        super.init(frame: CGRect(x: 0, y: 0, width: 126, height: 28))
        toolTip = "点击后按下新的快捷键"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { true }
    /// 设置窗口不是焦点时，第一下点击也直接进入录制
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 126, height: 28) }

    override func mouseDown(with event: NSEvent) {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    func startRecording() {
        guard let window, window.makeFirstResponder(self) else { return }
        liveModifiers = []
        heldModifiers = []
        receivedKey = false
        isRecording = true
        onStart?()
        MainActor.assumeIsolated { HotkeyManager.shared.pauseAll() }
        // 按住修饰键时窗口失去焦点：多半是系统快捷键弹出了自己的界面（例如 ⇧⌘5）
        resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window,
                                                                queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isRecording else { return }
                let held = self.heldModifiers.union(self.liveModifiers).intersection(Self.relevantModifiers)
                self.stopRecording()
                if !self.receivedKey, Self.isStrong(held) { self.onSwallowed?(held) }
            }
        }
    }

    func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        liveModifiers = []
        heldModifiers = []
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        MainActor.assumeIsolated { HotkeyManager.shared.resumeAll() }
    }

    /// 带 ⌘ / ⌥ / ⌃ 之一（只按 ⇧ 不算组合键）
    private static func isStrong(_ modifiers: NSEvent.ModifierFlags) -> Bool {
        !modifiers.intersection([.control, .option, .command]).isEmpty
    }

    override func resignFirstResponder() -> Bool {
        stopRecording()
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { stopRecording() }
        super.viewWillMove(toWindow: newWindow)
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else { return super.keyDown(with: event) }
        guard !event.isARepeat else { return }
        receivedKey = true
        let modifiers = event.modifierFlags.intersection([.control, .option, .shift, .command])
        if Int(event.keyCode) == kVK_Escape && modifiers.isEmpty {
            stopRecording()
            return
        }
        let recorded = Hotkey(event: event)
        stopRecording()
        onRecorded?(recorded)
    }

    /// ⌘ 组合键会先走 performKeyEquivalent（例如 ⌘W 本来会关闭窗口），录制期间全部截下来
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording, event.type == .keyDown else { return super.performKeyEquivalent(with: event) }
        keyDown(with: event)
        return true
    }

    /// 只收到松开、没收到按下：按下被系统拦截了。按完整组合键交给冲突检测，由它说明被哪个系统快捷键占用
    override func keyUp(with event: NSEvent) {
        guard isRecording, !receivedKey else { return super.keyUp(with: event) }
        let modifiers = event.modifierFlags.intersection(Self.relevantModifiers)
        guard Self.isStrong(modifiers) || Hotkey(event: event).isFunctionKey else { return }
        receivedKey = true
        let recorded = Hotkey(event: event)
        stopRecording()
        onRecorded?(recorded)
    }

    override func flagsChanged(with event: NSEvent) {
        guard isRecording else { return super.flagsChanged(with: event) }
        let modifiers = event.modifierFlags.intersection(Self.relevantModifiers)
        liveModifiers = modifiers
        if modifiers.isEmpty {
            // 修饰键全部松开：期间一个按键都没收到，说明按下的组合被系统吞掉了（或者只按了修饰键）
            if !receivedKey, Self.isStrong(heldModifiers) { onSwallowed?(heldModifiers) }
            heldModifiers = []
            receivedKey = false
        } else {
            heldModifiers.formUnion(modifiers)
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        // 一条灰色的玻璃；录制中是杏色的
        GlassImage.drawPill(around: bounds.insetBy(dx: 1, dy: 1), color: isRecording ? Palette.accent.glassy : GlassTrack.gray,
                            frost: isRecording ? 0.42 : GlassBead.wellFrost, in: context)

        if isRecording {
            let symbols = Hotkey.modifierSymbols(liveModifiers)
            if symbols.isEmpty {
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 12),
                    .foregroundColor: Palette.secondaryInk,
                ]
                let text = "按下快捷键…" as NSString
                let size = text.size(withAttributes: attributes)
                text.draw(at: CGPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2),
                          withAttributes: attributes)
            } else {
                drawKeycaps(symbols.map(String.init) + ["…"], in: context)
            }
        } else {
            drawKeycaps(hotkey.spacedDisplayString.split(separator: " ").map(String.init), in: context)
        }
    }

    /// 每个键画成一个小键帽；「…」是还没按下的那个键，只写字
    private func drawKeycaps(_ keys: [String], in context: CGContext) {
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        let capHeight: CGFloat = 18, gap: CGFloat = 4
        let widths = keys.map { max(capHeight, ceil(($0 as NSString).size(withAttributes: [.font: font]).width) + 10) }
        var x = (bounds.width - widths.reduce(0, +) - gap * CGFloat(keys.count - 1)) / 2
        for (key, width) in zip(keys, widths) {
            let cap = CGRect(x: x, y: (bounds.height - capHeight) / 2, width: width, height: capHeight)
            if key != "…" {
                GlassImage.drawPill(around: cap, frost: 0.72, cornerRadius: 6, in: context)
            }
            let text = NSAttributedString(string: key, attributes: [
                .font: font, .foregroundColor: key == "…" ? Palette.secondaryInk : Palette.ink,
            ])
            let size = text.size()
            text.draw(at: CGPoint(x: cap.midX - size.width / 2, y: cap.midY - size.height / 2 + 0.5))
            x += width + gap
        }
    }

    #if DEBUG
    func debugPress(_ event: NSEvent) { keyDown(with: event) }
    #endif
}
