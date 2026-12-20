import AVFoundation
import Observation

/// Spoken turns. Music and podcasts get quieter while it talks, then come back.
@MainActor
@Observable
final class DriveVoice: NSObject, @preconcurrency AVSpeechSynthesizerDelegate {
    private(set) var muted = UserDefaults.standard.bool(forKey: AppSettings.mutedKey)
    /// The last thing said, or that would have been said with the voice on.
    private(set) var last = ""
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private lazy var voice: AVSpeechSynthesisVoice? = {
        // The best English voice on this iPhone, in the user's own accent when there is one.
        let mine = AVSpeechSynthesisVoice.currentLanguageCode()
        let english = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") && !$0.voiceTraits.contains(.isNoveltyVoice) }
        let local = english.filter { $0.language == mine }
        return (local.isEmpty ? english.filter { $0.language == "en-US" } : local).max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: "en-US")
    }()

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func toggle() {
        muted.toggle()
        UserDefaults.standard.set(muted, forKey: AppSettings.mutedKey)
        if muted { stop() } else { say("Voice on.") }
    }

    func say(_ text: String) {
        last = text
        guard !muted else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? session.setActive(true)
        // A newer direction replaces one still being read.
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .word) }
        let words = AVSpeechUtterance(string: text)
        words.voice = voice
        synthesizer.speak(words)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        release()
    }

    private func release() {
        guard !synthesizer.isSpeaking else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { release() }
}
