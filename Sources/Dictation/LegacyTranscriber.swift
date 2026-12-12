import Foundation
import AVFoundation
import Speech

/// `SFSpeechRecognizer` with on-device recognition required (macOS 14–25, and the fallback).
/// Text arrives when you let go: this engine revises its whole transcript until the end.
final class LegacyTranscriber: SpeechTranscribing, @unchecked Sendable {
    let engineName = "On-device SFSpeechRecognizer"

    private let audio = AudioCapture()
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var onText: (@Sendable (String) -> Void)?
    private let lock = NSLock()
    private var latest = ""
    private var finalContinuation: CheckedContinuation<Void, Never>?
    private var isFinal = false

    func prepare(locale: Locale, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard let r = SFSpeechRecognizer(locale: locale) else { throw DictationError.localeUnsupported(locale.identifier) }
        guard r.supportsOnDeviceRecognition else { throw DictationError.onDeviceUnavailable }
        recognizer = r
        progress(1)
    }

    func start(locale: Locale, onText: @escaping @Sendable (String) -> Void,
               onLevel: @escaping @Sendable (Float) -> Void) async throws {
        if recognizer == nil { try await prepare(locale: locale) { _ in } }
        guard let recognizer, recognizer.isAvailable else { throw DictationError.onDeviceUnavailable }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true // never the server
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        self.request = request
        self.onText = onText
        lock.withLock { latest = ""; isFinal = false }

        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            if let result { self.lock.withLock { self.latest = result.bestTranscription.formattedString } }
            if result?.isFinal == true || error != nil { self.markFinal() }
        }
        // `append` is documented as safe to call from the audio thread; the type just isn't marked Sendable.
        nonisolated(unsafe) let sink = request
        try audio.start(onBuffer: { buffer in sink.append(buffer) }, onLevel: onLevel)
    }

    func finish() async {
        audio.stop()
        request?.endAudio()
        // Wait for the final transcript, but never forever.
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let done = lock.withLock { () -> Bool in
                if isFinal { return true }
                finalContinuation = c
                return false
            }
            if done { c.resume() }
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) { [weak self] in self?.markFinal() }
        }
        let text = lock.withLock { latest }
        if !text.isEmpty { onText?(text) }
        cleanup()
    }

    func cancel() async {
        audio.stop()
        task?.cancel()
        markFinal()
        cleanup()
    }

    private func markFinal() {
        let c = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            isFinal = true
            defer { finalContinuation = nil }
            return finalContinuation
        }
        c?.resume()
    }

    private func cleanup() {
        task = nil
        request = nil
        onText = nil
    }
}
