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
    /// Longest a single listen can run, in seconds.
    var limit: Double = 20
    private var token = UUID()
    private var engine: AVAudioEngine?
    private var recognition: SFSpeechRecognitionTask?
    private var timeout: Task<Void, Never>?

    func begin() {
        guard !active else { return }
        guard let recognizer = SFSpeechRecognizer(), recognizer.supportsOnDeviceRecognition,
              recognizer.isAvailable else {
            message = "On-device recognition unavailable. Type a place instead."
            return
        }
        active = true
        transcript = ""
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
                let request = SFSpeechAudioBufferRecognitionRequest()
                request.requiresOnDeviceRecognition = true
                request.shouldReportPartialResults = true
                input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                    request.append(buffer)
                }
                engine = audio
                try audio.start()
                message = keepFullText ? "Listening… Tell me every stop, and what has to happen first." : "Listening… Say a place or “Take me to…”"
                recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
                    let words = result?.bestTranscription.formattedString
                    let final = result?.isFinal == true
                    Task { @MainActor in
                        guard let self, self.token == current else { return }
                        if let words { self.transcript = self.keepFullText ? words : SpokenStop.query(words) }
                        if final || error != nil { self.stop() }
                    }
                }
                timeout = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(self?.limit ?? 20))
                    if !Task.isCancelled { self?.stop() }
                }
            } catch {
                stop("Microphone unavailable. Type a place.")
            }
        }
    }

    func stop(_ reason: String? = nil) {
        guard active else { return }
        token = UUID()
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
