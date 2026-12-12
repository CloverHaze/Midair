import Foundation
import AVFoundation

enum DictationError: LocalizedError, Equatable {
    case permissionMissing(String)
    case noMicrophone
    case localeUnsupported(String)
    case modelNotInstalled(String)
    /// On-device recognition isn't available. Midair never falls back to a server.
    case onDeviceUnavailable
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .permissionMissing(let what): "Dictation needs \(what) permission. Allow it in System Settings → Privacy & Security."
        case .noMicrophone: "No microphone is available."
        case .localeUnsupported(let id): "On-device dictation doesn't support \(id) on this Mac."
        case .modelNotInstalled(let id): "The on-device speech model for \(id) is missing. Choose an installed language in Midair Settings."
        case .onDeviceUnavailable: "On-device speech recognition isn't available on this Mac, and Midair never sends audio to a server."
        case .failed(let why): "Dictation failed: \(why)"
        }
    }
}

/// One speech engine. All text it reports is final (never revised), so it can be typed right away.
protocol SpeechTranscribing: AnyObject, Sendable {
    var engineName: String { get }
    /// Checks and prepares an installed on-device model, reporting 0…1.
    func prepare(locale: Locale, progress: @escaping @Sendable (Double) -> Void) async throws
    /// Starts listening. `onText` gets finished phrases; `onLevel` gets input level 0…1 (~20 Hz).
    func start(locale: Locale, onText: @escaping @Sendable (String) -> Void,
               onLevel: @escaping @Sendable (Float) -> Void) async throws
    /// Stops listening and delivers any remaining text through `onText` before returning.
    func finish() async
    /// Stops at once and drops anything not yet delivered.
    func cancel() async
}

/// Microphone input via AVAudioEngine, with a level meter. Audio stays in memory.
final class AudioCapture: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private var running = false

    /// Starts the microphone. `onBuffer` runs on the audio thread. Returns the input format.
    @discardableResult
    func start(onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void,
               onLevel: @escaping @Sendable (Float) -> Void) throws -> AVAudioFormat {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw DictationError.noMicrophone }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            onLevel(AudioCapture.level(buffer))
            onBuffer(buffer)
        }
        engine.prepare()
        do { try engine.start() } catch {
            input.removeTap(onBus: 0)
            throw DictationError.failed(error.localizedDescription)
        }
        running = true
        return format
    }

    func stop() {
        guard running else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        running = false
    }

    /// RMS of the first channel mapped from -50…0 dBFS to 0…1.
    static func level(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(buffer.frameLength) { sum += data[i] * data[i] }
        return level(rms: (sum / Float(buffer.frameLength)).squareRoot())
    }

    static func level(rms: Float) -> Float {
        guard rms > 0 else { return 0 }
        let db = 20 * log10(rms)
        return max(0, min(1, (db + 50) / 50))
    }
}
