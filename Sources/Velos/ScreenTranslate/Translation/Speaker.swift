import AVFoundation
import VelosOCRKit

/// 朗读：AVSpeechSynthesizer，按语言自动选系统里最好的声音（优先「高品质」，其次「增强版」）。
/// 同一时间只朗读一段；再点一次同一个朗读按钮就停止。
@MainActor
final class Speaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()

    /// 正在朗读的那一段的标识（界面据此显示「停止」）
    @Published private(set) var speakingID: String?
    private lazy var synthesizer: AVSpeechSynthesizer = {
        let synthesizer = AVSpeechSynthesizer()
        synthesizer.delegate = self
        return synthesizer
    }()

    /// 朗读；如果正在读同一段就停止
    func toggle(_ text: String, language: TranslateLanguage?, id: String) {
        toggle(text, id: id) { Self.bestVoice(for: language) }
    }

    /// 按指定口音朗读（词典里的英式 / 美式发音），voiceLanguage 例如 en-GB、en-US、zh-CN
    func toggle(_ text: String, voiceLanguage: String, id: String) {
        toggle(text, id: id) { Self.bestVoice(languages: [voiceLanguage]) }
    }

    private func toggle(_ text: String, id: String, voice: () -> AVSpeechSynthesisVoice?) {
        let wasSpeakingThis = speakingID == id
        stop()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wasSpeakingThis, !trimmed.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = voice()
        utterance.rate = Float(Preferences.shared.speechRate)
        speakingID = id
        synthesizer.speak(utterance)
    }

    func stop() {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        speakingID = nil
    }

    /// 某种语言最好的声音
    static func bestVoice(for language: TranslateLanguage?) -> AVSpeechSynthesisVoice? {
        switch language {
        case nil: nil
        case .simplifiedChinese: bestVoice(languages: ["zh-CN"])
        case .traditionalChinese: bestVoice(languages: ["zh-TW", "zh-HK"])
        case let language?: bestVoice(languages: [language.rawValue])
        }
    }

    /// 这几种语言代码里质量最高的声音（系统声音的代码是 zh-CN、en-US 这样的，「en」也算上 en-US）；没有就让系统选
    private static func bestVoice(languages: [String]) -> AVSpeechSynthesisVoice? {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { voice in languages.contains { voice.language == $0 || voice.language.hasPrefix($0 + "-") } }
            .max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: languages[0])
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { ended() }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { ended() }

    /// 一段读完或停下了；这时可能已经开始读另一段，那就不动
    private nonisolated func ended() {
        Task { @MainActor in if !self.synthesizer.isSpeaking { self.speakingID = nil } }
    }
}
