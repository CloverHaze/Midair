import Foundation
import AVFoundation
import Speech

/// `SpeechAnalyzer` + `SpeechTranscriber` (macOS 26+): fully on-device, with phrases finalized
/// while you speak, so text appears as you go.
@available(macOS 26.0, *)
final class ModernTranscriber: SpeechTranscribing, @unchecked Sendable {
    let engineName = "On-device SpeechAnalyzer"

    private let audio = AudioCapture()
    private var transcriber: SpeechTranscriber?
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private var preparedLocale: Locale?

    private func makeTranscriber(_ locale: Locale) -> SpeechTranscriber {
        SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [])
    }

    func prepare(locale: Locale, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw DictationError.localeUnsupported(locale.identifier)
        }
        let t = makeTranscriber(supported)
        guard await AssetInventory.status(forModules: [t]) == .installed else {
            throw DictationError.modelNotInstalled(supported.identifier)
        }
        progress(1)
        transcriber = t
        preparedLocale = supported
    }

    func start(locale: Locale, onText: @escaping @Sendable (String) -> Void,
               onLevel: @escaping @Sendable (Float) -> Void) async throws {
        if transcriber == nil { try await prepare(locale: locale) { _ in } }
        // A transcriber can't be reused after its analyzer finished; make a fresh one per session.
        let t = makeTranscriber(preparedLocale ?? locale)
        transcriber = t
        let analyzer = SpeechAnalyzer(modules: [t])
        self.analyzer = analyzer
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]) else {
            throw DictationError.failed("no audio format for the speech model")
        }
        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        input = continuation

        resultsTask = Task {
            do {
                for try await result in t.results where result.isFinal {
                    onText(String(result.text.characters))
                }
            } catch {
                Log.app.error("Transcription ended: \(error.localizedDescription, privacy: .public)")
            }
        }
        try await analyzer.start(inputSequence: stream)

        let converter = ConverterBox()
        try audio.start(onBuffer: { buffer in
            if let converted = converter.convert(buffer, to: format) {
                continuation.yield(AnalyzerInput(buffer: converted))
            }
        }, onLevel: onLevel)
    }

    func finish() async {
        audio.stop()
        input?.finish()
        do { try await analyzer?.finalizeAndFinishThroughEndOfInput() } catch {
            Log.app.error("Finalize failed: \(error.localizedDescription, privacy: .public)")
        }
        await resultsTask?.value
        cleanup()
    }

    func cancel() async {
        audio.stop()
        input?.finish()
        await analyzer?.cancelAndFinishNow()
        resultsTask?.cancel()
        cleanup()
    }

    private func cleanup() {
        input = nil
        analyzer = nil
        resultsTask = nil
    }
}

/// Converts microphone buffers to the speech model's format. Used only on the audio thread.
final class ConverterBox: @unchecked Sendable {
    private var converter: AVAudioConverter?

    func convert(_ buffer: AVAudioPCMBuffer, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        if buffer.format == format { return buffer }
        if converter == nil || converter?.inputFormat != buffer.format || converter?.outputFormat != format {
            converter = AVAudioConverter(from: buffer.format, to: format)
        }
        guard let converter else { return nil }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 32)
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, outStatus in
            if supplied {
                outStatus.pointee = .noDataNow
                return nil
            }
            supplied = true
            outStatus.pointee = .haveData
            return buffer
        }
        return status == .error || out.frameLength == 0 ? nil : out
    }
}
