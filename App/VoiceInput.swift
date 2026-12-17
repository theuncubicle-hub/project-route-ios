import AVFoundation
import Speech
import SwiftUI
import RouteCore

@MainActor
final class VoiceInput: ObservableObject {
    @Published var active = false
    @Published var message: String?
    @Published var transcript = ""
    /// Keep every word (whole-trip planning) instead of trimming a single-place command.
    var keepFullText = false
    /// Longest a single listen can run, in seconds. `nil` listens until `stop()` (the Done button).
    var limit: Double? = 20
    private var token = UUID()
    private var engine: AVAudioEngine?
    private var recognition: SFSpeechRecognitionTask?
    private var timeout: Task<Void, Never>?
    private var joiner = TranscriptJoiner()
    /// Segments in a row that ended without any words; stops a restart loop if the mic hears nothing.
    private var emptySegments = 0
    private var segmentHeard = false
    private let feed = AudioFeed()

    /// Hands microphone audio to whichever recognition request is current, so a new request can
    /// take over after a pause without restarting the microphone.
    private final class AudioFeed: @unchecked Sendable {
        private let lock = NSLock()
        private var request: SFSpeechAudioBufferRecognitionRequest?
        func set(_ value: SFSpeechAudioBufferRecognitionRequest?) {
            lock.lock(); request?.endAudio(); request = value; lock.unlock()
        }
        func append(_ buffer: AVAudioPCMBuffer) {
            lock.lock(); request?.append(buffer); lock.unlock()
        }
    }

    func begin() {
        guard !active else { return }
        guard let recognizer = SFSpeechRecognizer(), recognizer.supportsOnDeviceRecognition,
              recognizer.isAvailable else {
            message = "On-device recognition unavailable. Type a place instead."
            return
        }
        active = true
        transcript = ""
        joiner.reset()
        emptySegments = 0
        message = "Preparing microphone…"
        let current = token
        Task {
            let permission = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
            guard token == current else { return }
            guard permission == .authorized, await AVAudioApplication.requestRecordPermission() else {
                if token == current { stop("Allow Speech and Microphone in Settings or type a place.") }
                return
            }
            guard token == current else { return }
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.record, mode: .measurement)
                try session.setActive(true)
                let audio = AVAudioEngine()
                let input = audio.inputNode
                let format = input.outputFormat(forBus: 0)
                guard format.sampleRate > 0, format.channelCount > 0 else {
                    stop("No microphone available. Type a place.")
                    return
                }
                let feed = self.feed
                input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                    feed.append(buffer)
                }
                engine = audio
                try audio.start()
                message = keepFullText ? "Listening… Take your time. Tap Done when you've said every stop." : "Listening… Say a place or “Take me to…”"
                listen(with: recognizer, token: current)
                if let limit {
                    timeout = Task { [weak self] in
                        try? await Task.sleep(for: .seconds(limit))
                        if !Task.isCancelled { self?.stop() }
                    }
                }
            } catch {
                stop("Microphone unavailable. Type a place.")
            }
        }
    }

    /// Starts one recognition segment. In whole-trip mode a finished segment (after a long pause, or
    /// the recognizer's own time limit) is kept and a new one starts, until the user taps Done.
    private func listen(with recognizer: SFSpeechRecognizer, token current: UUID) {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = false
        feed.set(request)
        segmentHeard = false
        recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let words = result?.bestTranscription.formattedString
            let final = result?.isFinal == true
            Task { @MainActor in
                guard let self, self.token == current else { return }
                if let words, !words.isEmpty {
                    self.segmentHeard = true
                    self.emptySegments = 0
                    self.joiner.update(words)
                    self.transcript = self.keepFullText ? self.joiner.text : SpokenStop.query(words)
                }
                guard final || error != nil else { return }
                if !self.segmentHeard { self.emptySegments += 1 }
                if self.keepFullText && self.active && self.emptySegments < 6 {
                    self.joiner.endSegment()
                    self.listen(with: recognizer, token: current)
                } else {
                    self.stop()
                }
            }
        }
    }

    func stop(_ reason: String? = nil) {
        guard active else { return }
        token = UUID()
        feed.set(nil)
        timeout?.cancel()
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        recognition?.cancel()
        recognition = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        active = false
        message = reason ?? (transcript.isEmpty ? "No speech recognized. Try typing." : "Review the text before searching.")
    }
}
