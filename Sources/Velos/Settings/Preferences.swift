import Foundation
import Combine

// MARK: - 选项枚举

/// 截图保存格式
enum ImageFormat: String, CaseIterable, Identifiable {
    case png, heic, jpeg
    var id: Self { self }
    var title: String {
        switch self {
        case .png: "PNG（无损）"
        case .heic: "HEIC"
        case .jpeg: "JPEG"
        }
    }
    var fileExtension: String { self == .jpeg ? "jpg" : rawValue }
}

/// 录屏画质：按分辨率分档。编码和码率跟着分辨率定，不另外给选项
enum RecordingResolution: String, CaseIterable, Identifiable {
    case p1080, p1440, native
    var id: Self { self }
    var title: String {
        switch self {
        case .p1080: "1080p"
        case .p1440: "2K"
        case .native: "原始"
        }
    }

    /// 1080p 用 H.264（多半是发给别人看的，什么设备都能放）；更大的用 HEVC（同样清楚，文件小一半）
    var usesHEVC: Bool { self != .p1080 }
    /// 每像素每帧多少比特。偏高，保证文字和代码的边缘清楚
    var bitsPerPixel: Double { usesHEVC ? 0.14 : 0.11 }

    /// 录多大（像素，偶数）：超过这一档的按比例缩小，不放大。竖着的区域按竖着的 1080×1920 算
    func size(fitting width: Int, _ height: Int) -> (width: Int, height: Int) {
        let limit: (long: Double, short: Double)? = switch self {
        case .p1080: (1920, 1080)
        case .p1440: (2560, 1440)
        case .native: nil
        }
        var factor = 1.0
        if let limit { factor = min(1, limit.long / Double(max(width, height)), limit.short / Double(min(width, height))) }
        func even(_ value: Int) -> Int { max(Int((Double(value) * factor).rounded()) & ~1, 2) }
        return (even(width), even(height))
    }
}

/// 录屏帧率
enum RecordingFrameRate: Int, CaseIterable, Identifiable {
    case fps60 = 60, fps30 = 30
    var id: Self { self }
    var title: String { "\(rawValue) fps" }
}

// MARK: - 设置

/// 所有用户设置，持久化在 UserDefaults（~/Library/Preferences/local.velos.Velos.plist）。
/// VelosSettings 读写的也是这一份（见 AppIdentity.defaults）。
/// SwiftUI 设置界面直接绑定这些属性；其他模块读取它们，或通过 `$属性` 订阅变化。
@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()

    private enum Key: String {
        case autoCheckUpdates, soundEffects
        case showMenuBarIcon, showDockIcon, screenshotDirectoryPath, recordingDirectoryPath, hasCompletedOnboarding
        case hasOfferedLanguagePacks
        case imageFormat, screenshotIncludesCursor, screenshotCornerRadius
        case screenshotCopyToClipboard, screenshotSaveToFile, screenshotShowThumbnail
        case recordingResolution, recordingFrameRate
        case recordSystemAudio, recordMicrophone, microphoneDeviceID, recordingShowsCursor
        case recordingCountdown, highlightClicks
        case screenshotHotkey, recordingHotkey, translateHotkey
        case screenshotFullHotkey, recordingFullHotkey, translateFullHotkey
        case windowShadow
        case clotheslineHotkey, clotheslineEnabled, clotheslineHover, clotheslineModifier, clotheslineKeep
        case defaultEngine, defaultTargetLanguage, translateAutoCopy
    }

    // MARK: 通用
    @Published var showMenuBarIcon: Bool { didSet { Self.save(showMenuBarIcon, .showMenuBarIcon) } }
    /// 自动检查更新（默认关：Velos 默认不联网；打开后每天去 GitHub 问一次最新版本号）
    @Published var autoCheckUpdates: Bool { didSet { Self.save(autoCheckUpdates, .autoCheckUpdates) } }
    /// 截图「咔嚓」、挂上 / 取下晾衣绳、删除文件时的小声音
    @Published var soundEffects: Bool { didSet { Self.save(soundEffects, .soundEffects) } }
    /// 在程序坞显示图标（默认不显示：Velos 是菜单栏工具）
    @Published var showDockIcon: Bool { didSet { Self.save(showDockIcon, .showDockIcon) } }
    /// 截图的保存文件夹（绝对路径），默认 ~/Pictures/ScreenShots
    @Published var screenshotDirectoryPath: String { didSet { Self.save(screenshotDirectoryPath, .screenshotDirectoryPath) } }
    /// 录屏的保存文件夹（绝对路径），默认 ~/Movies/ScreenRecordings
    @Published var recordingDirectoryPath: String { didSet { Self.save(recordingDirectoryPath, .recordingDirectoryPath) } }

    // MARK: 截图
    @Published var imageFormat: ImageFormat { didSet { Self.save(imageFormat.rawValue, .imageFormat) } }
    @Published var screenshotIncludesCursor: Bool { didSet { Self.save(screenshotIncludesCursor, .screenshotIncludesCursor) } }
    /// 截图的圆角（点，0 是直角）：在截图界面选区左上角的拉条上调，记住上次的大小
    @Published var screenshotCornerRadius: Double { didSet { Self.save(screenshotCornerRadius, .screenshotCornerRadius) } }
    @Published var screenshotCopyToClipboard: Bool { didSet { Self.save(screenshotCopyToClipboard, .screenshotCopyToClipboard) } }
    @Published var screenshotSaveToFile: Bool { didSet { Self.save(screenshotSaveToFile, .screenshotSaveToFile) } }
    @Published var screenshotShowThumbnail: Bool { didSet { Self.save(screenshotShowThumbnail, .screenshotShowThumbnail) } }
    /// 单击（或悬停）选中整个窗口截图时，保留窗口的圆角和阴影（和系统截图一样，四周透明）
    @Published var windowShadow: Bool { didSet { Self.save(windowShadow, .windowShadow) } }
    /// 保留最近的截图（晾衣绳上挂的东西）：就是「使用晾衣绳」，关掉晾衣绳时清空
    var historyEnabled: Bool { clotheslineEnabled }
    /// 晾衣绳：最近的截图挂在屏幕顶上（数据就是「最近截图」）
    @Published var clotheslineEnabled: Bool { didSet { Self.save(clotheslineEnabled, .clotheslineEnabled) } }
    /// 按住一个键把鼠标推到屏幕顶时放下晾衣绳
    @Published var clotheslineHover: Bool { didSet { Self.save(clotheslineHover, .clotheslineHover) } }
    /// 按住哪个键
    @Published var clotheslineModifier: ClotheslineModifier { didSet { Self.save(clotheslineModifier.rawValue, .clotheslineModifier) } }
    /// 绳上保留最新几张（ScreenshotHistory.keepChoices），钉住的不算
    @Published var clotheslineKeep: Int { didSet { Self.save(clotheslineKeep, .clotheslineKeep) } }

    // MARK: 录屏
    @Published var recordingResolution: RecordingResolution { didSet { Self.save(recordingResolution.rawValue, .recordingResolution) } }
    @Published var recordingFrameRate: RecordingFrameRate { didSet { Self.save(recordingFrameRate.rawValue, .recordingFrameRate) } }
    /// 以下几项同时也是录制选项条的「上次选择」
    @Published var recordSystemAudio: Bool { didSet { Self.save(recordSystemAudio, .recordSystemAudio) } }
    @Published var recordMicrophone: Bool { didSet { Self.save(recordMicrophone, .recordMicrophone) } }
    /// 麦克风设备 uniqueID，空字符串表示系统默认输入设备
    @Published var microphoneDeviceID: String { didSet { Self.save(microphoneDeviceID, .microphoneDeviceID) } }
    @Published var recordingShowsCursor: Bool { didSet { Self.save(recordingShowsCursor, .recordingShowsCursor) } }
    @Published var recordingCountdown: Bool { didSet { Self.save(recordingCountdown, .recordingCountdown) } }
    @Published var highlightClicks: Bool { didSet { Self.save(highlightClicks, .highlightClicks) } }

    // MARK: 截屏翻译
    /// 翻译引擎（EngineID 的 rawValue，默认 Apple 翻译）。在线的引擎要在这里选了、又填了 Key 才会用到
    @Published var defaultEngine: String { didSet { Self.save(defaultEngine, .defaultEngine) } }
    /// 默认目标语言（TranslateLanguage 的 rawValue）；空字符串表示自动：中文 → 英文，其他 → 简体中文
    @Published var defaultTargetLanguage: String { didSet { Self.save(defaultTargetLanguage, .defaultTargetLanguage) } }
    /// 翻译完成后自动复制译文（默认关闭）
    @Published var translateAutoCopy: Bool { didSet { Self.save(translateAutoCopy, .translateAutoCopy) } }

    // MARK: 快捷键（存成 [键码, 修饰键]）
    @Published var screenshotHotkey: Hotkey { didSet { Self.save(screenshotHotkey.stored, .screenshotHotkey) } }
    @Published var recordingHotkey: Hotkey { didSet { Self.save(recordingHotkey.stored, .recordingHotkey) } }
    @Published var translateHotkey: Hotkey { didSet { Self.save(translateHotkey.stored, .translateHotkey) } }
    @Published var clotheslineHotkey: Hotkey { didSet { Self.save(clotheslineHotkey.stored, .clotheslineHotkey) } }
    @Published var screenshotFullHotkey: Hotkey { didSet { Self.save(screenshotFullHotkey.stored, .screenshotFullHotkey) } }
    @Published var recordingFullHotkey: Hotkey { didSet { Self.save(recordingFullHotkey.stored, .recordingFullHotkey) } }
    @Published var translateFullHotkey: Hotkey { didSet { Self.save(translateFullHotkey.stored, .translateFullHotkey) } }

    /// 是否已经过了第一次运行（第一次没有屏幕录制权限时会打开设置 › 通用；界面不需要监听它，所以不用 @Published）
    var hasCompletedOnboarding: Bool {
        get { Self.load(.hasCompletedOnboarding, false) }
        set { Self.save(newValue, .hasCompletedOnboarding) }
    }
    /// 已经主动请系统下载过中英文语言包（只问一次，见 LanguagePacks）
    var hasOfferedLanguagePacks: Bool {
        get { Self.load(.hasOfferedLanguagePacks, false) }
        set { Self.save(newValue, .hasOfferedLanguagePacks) }
    }

    private init() {
        showMenuBarIcon = Self.load(.showMenuBarIcon, true)
        showDockIcon = Self.load(.showDockIcon, false)
        autoCheckUpdates = Self.load(.autoCheckUpdates, false)
        soundEffects = Self.load(.soundEffects, true)
        screenshotDirectoryPath = Self.load(.screenshotDirectoryPath, SaveLocation.defaultDirectory(for: .screenshot).path)
        recordingDirectoryPath = Self.load(.recordingDirectoryPath, SaveLocation.defaultDirectory(for: .recording).path)

        imageFormat = Self.loadEnum(.imageFormat, ImageFormat.png)
        screenshotIncludesCursor = Self.load(.screenshotIncludesCursor, false)
        screenshotCornerRadius = Self.load(.screenshotCornerRadius, 0)
        screenshotCopyToClipboard = Self.load(.screenshotCopyToClipboard, true)
        // 默认不自动保存：按 Enter 只复制，需要时在缩略图上点「保存」或按 ⌘S
        screenshotSaveToFile = Self.load(.screenshotSaveToFile, false)
        screenshotShowThumbnail = Self.load(.screenshotShowThumbnail, true)
        windowShadow = Self.load(.windowShadow, false)
        clotheslineEnabled = Self.load(.clotheslineEnabled, true)
        clotheslineHover = Self.load(.clotheslineHover, true)
        clotheslineModifier = Self.loadEnum(.clotheslineModifier, ClotheslineModifier.option)
        clotheslineKeep = ScreenshotHistory.keep(Self.load(.clotheslineKeep, 0))

        recordingResolution = Self.loadEnum(.recordingResolution, RecordingResolution.native)
        recordingFrameRate = Self.loadEnum(.recordingFrameRate, RecordingFrameRate.fps60)
        recordSystemAudio = Self.load(.recordSystemAudio, true)
        recordMicrophone = Self.load(.recordMicrophone, false)
        microphoneDeviceID = Self.load(.microphoneDeviceID, "")
        recordingShowsCursor = Self.load(.recordingShowsCursor, true)
        recordingCountdown = Self.load(.recordingCountdown, true)
        highlightClicks = Self.load(.highlightClicks, false)

        defaultEngine = Self.load(.defaultEngine, "apple")
        defaultTargetLanguage = Self.load(.defaultTargetLanguage, "")
        translateAutoCopy = Self.load(.translateAutoCopy, false)

        screenshotHotkey = Hotkey(stored: Self.load(.screenshotHotkey, [Int]())) ?? .defaultScreenshot
        recordingHotkey = Hotkey(stored: Self.load(.recordingHotkey, [Int]())) ?? .defaultRecording
        translateHotkey = Hotkey(stored: Self.load(.translateHotkey, [Int]())) ?? .defaultTranslate
        clotheslineHotkey = Hotkey(stored: Self.load(.clotheslineHotkey, [Int]())) ?? .defaultClothesline
        screenshotFullHotkey = Hotkey(stored: Self.load(.screenshotFullHotkey, [Int]())) ?? .defaultScreenshotFull
        recordingFullHotkey = Hotkey(stored: Self.load(.recordingFullHotkey, [Int]())) ?? .defaultRecordingFull
        translateFullHotkey = Hotkey(stored: Self.load(.translateFullHotkey, [Int]())) ?? .defaultTranslateFull
        // 默认快捷键从 ⌥1 / ⌥2 / ⌥3 改成 ⌥A / ⌥S / ⌥D：还在用旧默认值的一次性换成新的（只做一次，之后自己改回 ⌥1 也会保留）
        if !AppIdentity.defaults.bool(forKey: "hotkeysMigratedToASD") {
            if screenshotHotkey == Hotkey.legacyDefaults[0] { screenshotHotkey = .defaultScreenshot }
            if recordingHotkey == Hotkey.legacyDefaults[1] { recordingHotkey = .defaultRecording }
            if translateHotkey == Hotkey.legacyDefaults[2] { translateHotkey = .defaultTranslate }
            AppIdentity.defaults.set(true, forKey: "hotkeysMigratedToASD")
        }
    }

    // MARK: 设置进程改了设置之后

    /// 重新从设置文件读一遍（设置窗口在单独的进程里改了设置，见 SettingsProcess）。
    /// 只更新变了的项：订阅了某项的地方（菜单栏图标、快捷键……）只在它真的变了时才收到通知
    func reloadFromStore() {
        let stored = Preferences()
        func sync<T: Equatable>(_ keyPath: ReferenceWritableKeyPath<Preferences, T>) {
            if self[keyPath: keyPath] != stored[keyPath: keyPath] { self[keyPath: keyPath] = stored[keyPath: keyPath] }
        }
        sync(\.showMenuBarIcon); sync(\.showDockIcon); sync(\.autoCheckUpdates); sync(\.soundEffects); sync(\.screenshotDirectoryPath); sync(\.recordingDirectoryPath)
        sync(\.imageFormat); sync(\.screenshotIncludesCursor)
        sync(\.screenshotCornerRadius); sync(\.screenshotCopyToClipboard); sync(\.screenshotSaveToFile)
        sync(\.screenshotShowThumbnail); sync(\.windowShadow)
        sync(\.clotheslineEnabled); sync(\.clotheslineHover); sync(\.clotheslineModifier); sync(\.clotheslineKeep)
        sync(\.recordingResolution); sync(\.recordingFrameRate)
        sync(\.recordSystemAudio); sync(\.recordMicrophone); sync(\.microphoneDeviceID); sync(\.recordingShowsCursor)
        sync(\.recordingCountdown); sync(\.highlightClicks)
        sync(\.defaultEngine); sync(\.defaultTargetLanguage); sync(\.translateAutoCopy)
        for action in HotkeyManager.Action.allCases { sync(action.preferenceKeyPath) }
    }

    // MARK: 读写辅助

    private static func load<T>(_ key: Key, _ defaultValue: T) -> T {
        AppIdentity.defaults.object(forKey: key.rawValue) as? T ?? defaultValue
    }

    private static func loadEnum<E: RawRepresentable>(_ key: Key, _ defaultValue: E) -> E {
        guard let raw = AppIdentity.defaults.object(forKey: key.rawValue) as? E.RawValue else { return defaultValue }
        return E(rawValue: raw) ?? defaultValue
    }

    private static func save(_ value: Any, _ key: Key) {
        AppIdentity.defaults.set(value, forKey: key.rawValue)
        SettingsProcess.notePreferencesChanged()   // 在设置进程里改的：告诉 Velos
    }
}
