import AVFoundation
import Foundation
import Speech

@MainActor
final class SpeechController: NSObject {
    private let synthesizer = AVSpeechSynthesizer()
    private let audioEngine = AVAudioEngine()
    private var recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var silenceTask: Task<Void, Never>?
    var onPartial: ((String) -> Void)?
    var onFinal: ((String) -> Void)?
    private(set) var isListening = false

    func speak(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        synthesizer.speak(utterance)
    }

    func stopSpeaking() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    func startListening() throws {
        stopListening()
        guard let recognizer, recognizer.isAvailable else {
            throw NSError(domain: "Geleya", code: 3, userInfo: [NSLocalizedDescriptionKey: "Speech recognition is not available."])
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        self.request = request

        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.request?.append(buffer)
        }

        audioEngine.prepare()
        try audioEngine.start()
        isListening = true

        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                if let result {
                    let text = result.bestTranscription.formattedString
                    self.onPartial?(text)
                    self.scheduleSilenceSubmit(text)
                    if result.isFinal {
                        self.finish(with: text)
                    }
                }
                if error != nil, self.isListening {
                    self.stopListening()
                }
            }
        }
    }

    func stopListening() {
        silenceTask?.cancel()
        silenceTask = nil
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        isListening = false
    }

    private func scheduleSilenceSubmit(_ text: String) {
        silenceTask?.cancel()
        let snapshot = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard snapshot.count >= 2 else { return }
        silenceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self?.finish(with: snapshot)
            }
        }
    }

    private func finish(with text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        stopListening()
        if !trimmed.isEmpty {
            onFinal?(trimmed)
        }
    }
}
