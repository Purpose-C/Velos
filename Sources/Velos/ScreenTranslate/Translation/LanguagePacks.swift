import SwiftUI
import Translation
import VelosOCRKit

/// Apple 翻译的离线语言包：在设置里提前下好，翻译时就不会弹出下载提示。
/// 下载由系统负责：每种语言要在系统的提示里点一次确认，App 不能替用户点，也不能悄悄下载
@MainActor
final class LanguagePacks: ObservableObject {
    static let shared = LanguagePacks()

    @Published private(set) var installed: [TranslateLanguage] = []
    @Published private(set) var missing: [TranslateLanguage] = []
    @Published private(set) var downloading: TranslateLanguage?
    /// 交给设置页的 .translationTask：有值时系统弹出下载提示。下完就清掉，不然每次打开这一页都会再来一遍
    @Published private(set) var configuration: TranslationSession.Configuration?

    private init() {}

    /// 设置里显示的：下好了哪几种
    var title: String {
        if let downloading { return "正在下载\(downloading.displayName)…" }
        return Self.title(installed: installed)
    }

    nonisolated static func title(installed: [TranslateLanguage]) -> String {
        switch installed.count {
        case 0: "下载"
        case 1...3: installed.map(\.displayName).joined(separator: "、")
        default: "\(installed.count) 种"
        }
    }

    /// 这种语言会译成什么（和截屏翻译同一套规则）：语言包是一对一对的
    private func target(for language: TranslateLanguage) -> TranslateLanguage {
        LanguageRules.target(for: language, preferred: TranslateLanguage(rawValue: Preferences.shared.defaultTargetLanguage))
    }

    /// 问系统哪些已经下好
    func refresh() async {
        let availability = LanguageAvailability()
        var installed: [TranslateLanguage] = [], missing: [TranslateLanguage] = []
        for language in LanguageRules.appleSupported {
            switch await availability.status(from: language.localeLanguage, to: target(for: language).localeLanguage) {
            case .installed: installed.append(language)
            case .supported: missing.append(language)
            default: break
            }
        }
        self.installed = installed
        self.missing = missing
    }

    func download(_ language: TranslateLanguage) {
        downloading = language
        configuration = .init(source: language.localeLanguage, target: target(for: language).localeLanguage)
    }

    /// 由设置页的 .translationTask 调用。用户取消、下载失败都不用另外提示：列表里它还在「下载」那一栏
    func perform(session: TranslationSession) async {
        do {
            try await session.prepareTranslation()
        } catch {
            Log.capture.notice("语言包：没有下载，\(String(describing: error), privacy: .public)")
        }
        await refresh()
        downloading = nil
        configuration = nil
    }
}
