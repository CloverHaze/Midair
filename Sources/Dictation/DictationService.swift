import Foundation
import AVFoundation
import Speech
import Observation

/// Runs one dictation per pinch-hold: permissions → model → listen → type finished phrases → stop.
/// Handles "let go before it even started" and every error without getting stuck.
@MainActor
@Observable
final class DictationService {
    enum Phase: Equatable {
        case idle
        case preparing(Double)
        case listening
        case finishing
    }

    static let shared = DictationService()
    static let levelCount = 12

    private(set) var phase: Phase = .idle
    private(set) var lastError: String?
    /// Recent input levels, oldest first, for the ring's waveform.
    private(set) var levels = [Float](repeating: 0, count: DictationService.levelCount)
    private(set) var insertedThisSession = ""
    private(set) var engineName = ""

    /// Shown near the ring (errors, model preparation progress).
    @ObservationIgnored var onMessage: ((String) -> Void)?
    @ObservationIgnored var onSettled: (() -> Void)?

    @ObservationIgnored private let makeTranscriber: () -> SpeechTranscribing
    @ObservationIgnored private let inserter: TextInserting
    @ObservationIgnored private let authorize: () async -> DictationError?
    @ObservationIgnored private var transcriber: SpeechTranscribing?
    @ObservationIgnored private var joiner = TextJoiner()
    @ObservationIgnored private var endRequested = false
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var onFirstText: (() -> Void)?

    init(makeTranscriber: @escaping () -> SpeechTranscribing = DictationService.defaultTranscriber,
         inserter: TextInserting = TextInserter(),
         authorize: @escaping () async -> DictationError? = DictationService.authorizeMicAndSpeech) {
        self.makeTranscriber = makeTranscriber
        self.inserter = inserter
        self.authorize = authorize
    }

    nonisolated static func defaultTranscriber() -> SpeechTranscribing {
        if #available(macOS 26.0, *) { return ModernTranscriber() }
        return LegacyTranscriber()
    }

    var isActive: Bool { phase != .idle }

    func begin(locale: Locale, mode: InsertionMode, onFirstText: (() -> Void)? = nil) {
        guard phase == .idle else { return }
        session += 1
        self.onFirstText = onFirstText
        let id = session
        endRequested = false
        joiner = TextJoiner()
        insertedThisSession = ""
        lastError = nil
        levels = Array(repeating: 0, count: Self.levelCount)
        phase = .preparing(0)
        Task { await run(id: id, locale: locale, mode: mode) }
    }

    /// Let go: finish typing what was said.
    func end() {
        switch phase {
        case .idle, .finishing: return
        case .preparing: endRequested = true // `run` finishes as soon as it can
        case .listening: Task { await finish(id: session) }
        }
    }

    /// Stop now and type nothing more (quit).
    func cancel() {
        // A finished engine may still have a phrase waiting in the main-actor mailbox.
        session += 1
        onFirstText = nil
        let t = transcriber
        transcriber = nil
        phase = .idle
        if let t { Task { await t.cancel() } }
    }

    private func run(id: Int, locale: Locale, mode: InsertionMode) async {
        if let problem = await authorize() { return fail(id: id, problem) }
        guard id == session else { return }
        // Let go while a permission prompt was up: don't start the microphone at all.
        if endRequested { return settle(id: id) }
        let t = makeTranscriber()
        transcriber = t
        engineName = t.engineName

        let progressBox = MainActorMailbox<Double> { [weak self] values in
            guard let self, id == self.session, let p = values.last, case .preparing = self.phase else { return }
            self.phase = .preparing(p)
            if p < 1 { self.onMessage?("Getting the speech model ready… \(Int(p * 100))%") }
        }
        let textBox = MainActorMailbox<String> { [weak self] phrases in
            guard let self, id == self.session else { return }
            for phrase in phrases { self.type(phrase, mode: mode) }
        }
        let levelBox = MainActorMailbox<Float> { [weak self] values in
            guard let self, id == self.session else { return }
            self.levels = Array((self.levels + values).suffix(Self.levelCount))
        }

        do {
            try await t.prepare(locale: locale) { progressBox.post($0) }
            guard id == session else { await t.cancel(); return }
            // Let go while checking the model: leave the microphone off.
            if endRequested { return settle(id: id) }
            try await t.start(locale: locale, onText: { textBox.post($0) }, onLevel: { levelBox.post($0) })
            guard id == session else { await t.cancel(); return }
            phase = .listening
            if endRequested { await finish(id: id) }
        } catch let e as DictationError {
            await t.cancel()
            fail(id: id, e)
        } catch {
            await t.cancel()
            fail(id: id, .failed(error.localizedDescription))
        }
    }

    private func finish(id: Int) async {
        guard id == session, phase == .listening, let t = transcriber else { return }
        phase = .finishing
        await t.finish()
        // Phrases delivered during finish() may still be in the mailbox; they're typed when it
        // drains, because they're matched by session id, not phase.
        settle(id: id)
    }

    private func settle(id: Int) {
        guard id == session else { return }
        transcriber = nil
        phase = .idle
        levels = Array(repeating: 0, count: Self.levelCount)
        onSettled?()
    }

    private func type(_ phrase: String, mode: InsertionMode) {
        let text = joiner.next(phrase)
        guard !text.isEmpty else { return }
        inserter.insert(text, mode: mode)
        insertedThisSession += text
        let notify = onFirstText
        onFirstText = nil
        notify?()
    }

    private func fail(id: Int, _ error: DictationError) {
        guard id == session else { return }
        let message = error.errorDescription ?? "Dictation failed."
        Log.app.error("Dictation: \(message, privacy: .public)")
        lastError = message
        onFirstText = nil
        transcriber = nil
        phase = .idle
        onMessage?(message)
    }

    /// Microphone and Speech Recognition: asks if undecided, otherwise reports what's missing.
    nonisolated static func authorizeMicAndSpeech() async -> DictationError? {
        var mic = AVCaptureDevice.authorizationStatus(for: .audio)
        if mic == .notDetermined { mic = await AVCaptureDevice.requestAccess(for: .audio) ? .authorized : .denied }
        guard mic == .authorized else { return .permissionMissing("Microphone") }
        var speech = SFSpeechRecognizer.authorizationStatus()
        if speech == .notDetermined {
            speech = await PermissionsCenter.requestSpeechAuthorization()
        }
        guard speech == .authorized else { return .permissionMissing("Speech Recognition") }
        await MainActor.run { PermissionsCenter.shared.refresh() }
        return nil
    }
}
