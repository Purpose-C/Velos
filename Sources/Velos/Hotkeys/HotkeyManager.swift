import AppKit
import Carbon.HIToolbox

/// 全局快捷键：用 Carbon 的 RegisterEventHotKey 注册。
/// - 系统会直接把按键交给 Velos，不会再传给当前输入框，所以不会打出 å ß 之类的字符
/// - Carbon 修饰键不区分左右，左右 Option 都能触发
/// - 不需要「辅助功能」权限，空闲时不占 CPU
@MainActor
final class HotkeyManager {
    static let shared = HotkeyManager()

    enum Action: UInt32, CaseIterable {
        case screenshot = 1
        case recording = 2
        case translate = 3
        /// 放下 / 收起晾衣绳
        case clothesline = 6
        /// 直接全屏：全屏截图、全屏录屏、全屏翻译
        case screenshotFull = 7
        case recordingFull = 8
        case translateFull = 9
    }

    /// 快捷键「真正按下」时回调（按住不放产生的重复事件已被过滤）
    var onPress: ((Action) -> Void)?

    /// 注册失败的快捷键（通常是被其他程序占用了）
    private(set) var failedActions: Set<Action> = []

    private var bindings: [Action: Hotkey] = [:]
    private var registered: [Action: EventHotKeyRef] = [:]
    private var suspended: Set<Action> = []
    /// 设置界面正在录制新快捷键：暂时注销全部快捷键，免得按下的组合键直接触发截图 / 录屏
    private var allPaused = false
    /// 已按下、尚未松开的快捷键：用来忽略按住不放时可能出现的重复按下事件
    private var held: Set<Action> = []
    private var handlerRef: EventHandlerRef?
    /// 借来的键（长截图期间的 Esc，晾衣绳上的空格、Delete、⌘Z）：编号从 100 开始，和固定动作区分开
    private struct Temporary {
        let hotkey: Hotkey
        let ref: EventHotKeyRef
        /// nil：已经不用了，等手指松开就还给系统
        var onPress: (() -> Void)?
        var onRelease: ((TimeInterval) -> Void)?
        var isDown = false
    }
    private var temporary: [UInt32: Temporary] = [:]
    private var nextTemporaryID: UInt32 = 100
    /// 借不到的键（记日志用：鼠标停在绳子上时会一直重试，同一个键只记一次）
    private var refused: Set<Hotkey> = []

    /// 'VELO'，用来区分是不是本程序注册的快捷键
    private static let signature: OSType = 0x5645_4C4F

    private init() {}

    /// 设置（或更换）某个动作的快捷键；传 nil 表示不注册
    /// - Returns: 注册是否成功（失败通常是被其他程序以独占方式占用了）
    @discardableResult
    func bind(_ action: Action, to hotkey: Hotkey?) -> Bool {
        installHandlerIfNeeded()
        unregister(action)
        bindings[action] = hotkey
        failedActions.remove(action)
        if !suspended.contains(action), !allPaused {
            register(action)
        }
        return !failedActions.contains(action)
    }

    /// 试注册一个快捷键，看系统是否允许（不影响现有绑定）
    func canRegister(_ hotkey: Hotkey) -> Bool {
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: 99)
        let status = RegisterEventHotKey(hotkey.keyCode, hotkey.carbonModifiers, id, GetApplicationEventTarget(), 0, &ref)
        if let ref { UnregisterEventHotKey(ref) }
        return status == noErr
    }

    /// 暂停 / 恢复全部快捷键（设置界面录制新快捷键期间）。
    /// 设置窗口在单独的进程里（见 SettingsProcess）：快捷键注册在 Velos 那边，请它暂停 / 恢复
    func pauseAll() {
        if SettingsProcess.isSettingsProcess { return SettingsProcess.post(.pauseHotkeys) }
        allPaused = true
        for action in Action.allCases { unregister(action) }
    }

    func resumeAll() {
        if SettingsProcess.isSettingsProcess { return SettingsProcess.post(.resumeHotkeys) }
        guard allPaused else { return }
        allPaused = false
        for action in Action.allCases where !suspended.contains(action) { register(action) }
    }

    func hotkey(for action: Action) -> Hotkey? {
        bindings[action]
    }

    /// 暂停全局快捷键：截图界面出现后由界面窗口自己处理按键，避免同一次按键被处理两次
    func suspend(_ action: Action) {
        suspended.insert(action)
        unregister(action)
    }

    func resume(_ action: Action) {
        guard suspended.remove(action) != nil, !allPaused else { return }
        register(action)
    }

    /// 借一个键（例如长截图期间按 Esc 取消）。借用期间这个按键只交给 Velos，不会传给当前 App。
    /// - Returns: 编号，用 removeTemporary 还回去；借不到（被别的程序占用）时返回 nil
    /// - Parameters:
    ///   - onRelease: 松开时，给出真正松开的时刻（系统启动后多少秒；例如按住空格预览、松开就关）
    ///   - handler: 按下时（按住不放只算一次）
    func addTemporary(keyCode: Int, modifiers: UInt32 = 0, onRelease: ((TimeInterval) -> Void)? = nil,
                      handler: @escaping () -> Void) -> UInt32? {
        installHandlerIfNeeded()
        let hotkey = Hotkey(keyCode: UInt32(keyCode), carbonModifiers: modifiers)
        // 上次借的还没松开：接着用（正按着的这一下不算新的按下）
        if let number = temporary.first(where: { $0.value.hotkey == hotkey && $0.value.onPress == nil })?.key {
            temporary[number]?.onPress = handler
            temporary[number]?.onRelease = onRelease
            return number
        }
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: nextTemporaryID)
        let status = RegisterEventHotKey(hotkey.keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else {
            if refused.insert(hotkey).inserted {
                Log.hotkey.error("借用 \(hotkey.displayString, privacy: .public) 失败：\(status)")
            }
            return nil
        }
        refused.remove(hotkey)
        defer { nextTemporaryID += 1 }
        temporary[nextTemporaryID] = Temporary(hotkey: hotkey, ref: ref, onPress: handler, onRelease: onRelease)
        return nextTemporaryID
    }

    /// 把键还给系统。手指还按着就等松开再还：马上还的话，按住不放产生的重复按键会漏给前面的 App
    /// （在绳上按 Delete 取下一张，手慢一点，聊天框里的字也跟着被删）
    func removeTemporary(_ number: UInt32) {
        guard temporary[number]?.isDown == true else { return giveBack(number) }
        temporary[number]?.onPress = nil
        temporary[number]?.onRelease = nil
        // 万一收不到松开（正按着时锁屏了）：最多再占 2 秒，不能一直扣着用户的键
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            if self?.temporary[number]?.onPress == nil { self?.giveBack(number) }
        }
    }

    private func giveBack(_ number: UInt32) {
        if let entry = temporary.removeValue(forKey: number) { UnregisterEventHotKey(entry.ref) }
    }

    #if DEBUG
    var debugAllPaused: Bool { allPaused }
    var debugRegisteredCount: Int { registered.count }
    var debugTemporaryCount: Int { temporary.count }
    /// 假装按下 / 松开借来的键
    func debugTemporary(_ number: UInt32, isPress: Bool, at time: TimeInterval = GetCurrentEventTime()) {
        handle(id: number, isPress: isPress, at: time)
    }
    #endif

    // MARK: - 注册

    private func register(_ action: Action) {
        guard let hotkey = bindings[action], registered[action] == nil else { return }
        held.remove(action)
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: action.rawValue)
        let status = RegisterEventHotKey(hotkey.keyCode, hotkey.carbonModifiers, id,
                                         GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref {
            registered[action] = ref
            failedActions.remove(action)
        } else {
            failedActions.insert(action)
            Log.hotkey.error("快捷键 \(hotkey.displayString, privacy: .public) 注册失败：\(status)")
        }
    }

    private func unregister(_ action: Action) {
        held.remove(action)
        if let ref = registered.removeValue(forKey: action) {
            UnregisterEventHotKey(ref)
        }
    }

    // MARK: - 事件处理

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var eventTypes = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        // C 回调不能捕获上下文，所以通过单例转发；应用事件目标上的回调总是在主线程执行
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard status == noErr, hotKeyID.signature == HotkeyManager.signature else {
                return OSStatus(eventNotHandledErr)
            }
            let isPress = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            // 按键自己带着真正按下、松开的时刻，Velos 忙着、处理得晚也不变；万一系统给的不像样就算现在
            let now = GetCurrentEventTime(), time = GetEventTime(event)
            MainActor.assumeIsolated {
                HotkeyManager.shared.handle(id: hotKeyID.id, isPress: isPress, at: (now - 10...now).contains(time) ? time : now)
            }
            return noErr
        }, eventTypes.count, &eventTypes, nil, &handlerRef)
    }

    private func handle(id: UInt32, isPress: Bool, at time: TimeInterval) {
        if let entry = temporary[id] {
            temporary[id]?.isDown = isPress
            if entry.onPress == nil {
                if !isPress { giveBack(id) }   // 早就不用了，等的就是松开
            } else if !isPress {
                entry.onRelease?(time)
            } else if !entry.isDown {
                entry.onPress?()
            }
            return
        }
        guard let action = Action(rawValue: id) else { return }
        if isPress {
            // 按住不放时只认第一次按下
            guard held.insert(action).inserted else { return }
            onPress?(action)
        } else {
            held.remove(action)
        }
    }
}

extension HotkeyManager.Action {
    var title: String {
        switch self {
        case .screenshot: "截图"
        case .recording: "录屏"
        case .translate: "截屏翻译"
        case .clothesline: "晾衣绳"
        case .screenshotFull: "全屏截图"
        case .recordingFull: "全屏录屏"
        case .translateFull: "全屏翻译"
        }
    }

    var defaultHotkey: Hotkey {
        switch self {
        case .screenshot: .defaultScreenshot
        case .recording: .defaultRecording
        case .translate: .defaultTranslate
        case .clothesline: .defaultClothesline
        case .screenshotFull: .defaultScreenshotFull
        case .recordingFull: .defaultRecordingFull
        case .translateFull: .defaultTranslateFull
        }
    }

    /// 全屏的动作对应的普通动作（全屏截图 → 截图）；其他的就是自己
    var base: HotkeyManager.Action {
        switch self {
        case .screenshotFull: .screenshot
        case .recordingFull: .recording
        case .translateFull: .translate
        default: self
        }
    }

    /// 普通动作对应的全屏动作（截图 → 全屏截图）；没有的是 nil
    var fullScreen: HotkeyManager.Action? {
        switch self {
        case .screenshot: .screenshotFull
        case .recording: .recordingFull
        case .translate: .translateFull
        default: nil
        }
    }

    /// 这个快捷键要的是全屏还是区域
    var mode: CaptureMode { self == base ? .region : .fullscreen }

    /// 这个动作的快捷键存在设置的哪一项
    @MainActor var preferenceKeyPath: ReferenceWritableKeyPath<Preferences, Hotkey> {
        switch self {
        case .screenshot: \.screenshotHotkey
        case .recording: \.recordingHotkey
        case .translate: \.translateHotkey
        case .clothesline: \.clotheslineHotkey
        case .screenshotFull: \.screenshotFullHotkey
        case .recordingFull: \.recordingFullHotkey
        case .translateFull: \.translateFullHotkey
        }
    }
}
