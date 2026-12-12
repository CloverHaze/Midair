import XCTest
@testable import Midair

final class TextHandlingTests: XCTestCase {
    func testJoinerSpacing() {
        var j = TextJoiner()
        XCTAssertEqual(j.next("  Hello there "), "Hello there")
        XCTAssertEqual(j.next("how are you"), " how are you")
        XCTAssertEqual(j.next("?"), "?", "punctuation attaches")
        XCTAssertEqual(j.next(""), "")
        XCTAssertEqual(j.next("Fine."), " Fine.")
    }

    func testChunksNeverSplitCharacters() {
        XCTAssertEqual(TextInserter.chunks(""), [])
        XCTAssertEqual(TextInserter.chunks("abc", size: 2), ["ab", "c"])
        let emoji = "👋🏽👋🏽👋🏽" // each is 4 UTF-16 units
        let parts = TextInserter.chunks(emoji, size: 5)
        XCTAssertEqual(parts.joined(), emoji)
        XCTAssertTrue(parts.allSatisfy { $0.utf16.count <= 5 || $0.count == 1 })
        XCTAssertEqual(parts.count, 3)
        let long = String(repeating: "é", count: 45)
        XCTAssertEqual(TextInserter.chunks(long).map(\.utf16.count), [20, 20, 5])
    }

    func testTextFieldClassification() {
        XCTAssertTrue(AXFocus.isTextInput(role: "AXTextField", subrole: nil, valueSettable: false, valueIsString: false))
        XCTAssertTrue(AXFocus.isTextInput(role: "AXTextArea", subrole: nil, valueSettable: true, valueIsString: true))
        XCTAssertTrue(AXFocus.isTextInput(role: "AXGroup", subrole: "AXSearchField", valueSettable: false, valueIsString: false))
        XCTAssertTrue(AXFocus.isTextInput(role: "AXSomethingNew", subrole: nil, valueSettable: true, valueIsString: true),
                      "unknown roles with an editable string value count")
        XCTAssertFalse(AXFocus.isTextInput(role: "AXSlider", subrole: nil, valueSettable: true, valueIsString: true))
        XCTAssertFalse(AXFocus.isTextInput(role: "AXStaticText", subrole: nil, valueSettable: false, valueIsString: true))
        XCTAssertFalse(AXFocus.isTextInput(role: "AXButton", subrole: nil, valueSettable: false, valueIsString: false))
        XCTAssertFalse(AXFocus.isTextInput(role: nil, subrole: nil, valueSettable: false, valueIsString: true))
    }

    func testAudioLevel() {
        XCTAssertEqual(AudioCapture.level(rms: 0), 0)
        XCTAssertEqual(AudioCapture.level(rms: 1), 1, accuracy: 1e-6)
        XCTAssertEqual(AudioCapture.level(rms: 0.0031623), 0, accuracy: 1e-3, "-50 dBFS is silence")
        XCTAssertEqual(AudioCapture.level(rms: 0.0562), 0.5, accuracy: 0.01, "-25 dBFS is half")
    }

    func testErrorsNeverMentionServersAsAnOption() {
        let msg = DictationError.onDeviceUnavailable.errorDescription ?? ""
        XCTAssertTrue(msg.contains("never"), msg)
    }
}

/// State machine + pipeline: a held pinch over a text field dictates instead of dragging.
final class DictationGestureTests: XCTestCase {
    typealias K = SyntheticHand.Key
    private let holdKeys = [K(t: 0, params: .open), K(t: 0.2, params: .pinch), K(t: 1.0, params: .pinch),
                            K(t: 1.05, params: .open), K(t: 1.3, params: .open)]

    private func pipeline(_ poster: RecordingEventPoster, overText: Bool, enabled: Bool = true,
                          probes: OSAllocatedUnfairLockBox<Int>? = nil) -> TrackingPipeline {
        var cfg = PipelineConfig()
        cfg.screens = .fromCocoa([CGRect(x: 0, y: 0, width: 1500, height: 1000)])
        cfg.dictationEnabled = enabled
        return TrackingPipeline(config: cfg, poster: poster, textFieldProbe: { _ in
            if let probes { probes.value += 1 }
            return overText
        }) { _ in }
    }

    private func events(_ p: TrackingPipeline, _ keys: [K]) -> [GestureEvent] {
        SyntheticHand.sequence(keys).flatMap { p.step(hands: $0.frame.map { [$0] } ?? [], timestamp: $0.t).events }
    }

    func testHeldPinchOverTextFieldDictates() {
        let poster = RecordingEventPoster()
        let probes = OSAllocatedUnfairLockBox(0)
        let e = events(pipeline(poster, overText: true, probes: probes), holdKeys)
        XCTAssertEqual(e, [.dictationBegan, .dictationEnded])
        XCTAssertEqual(probes.value, 1, "Accessibility is asked once per pinch, not every frame")
        // A focus click, then nothing held.
        XCTAssertEqual(poster.buttons.map(\.down), [true, false])
        XCTAssertTrue(poster.buttonsBalanced)
        XCTAssertFalse(poster.events.contains { if case .move(_, true) = $0 { true } else { false } }, "no drag")
    }

    func testHeldPinchElsewhereDrags() {
        let poster = RecordingEventPoster()
        XCTAssertEqual(events(pipeline(poster, overText: false), holdKeys), [.dragBegan, .dragEnded])
    }

    func testQuickTapOnTextFieldIsJustAClick() {
        let poster = RecordingEventPoster()
        let e = events(pipeline(poster, overText: true), [K(t: 0, params: .open), K(t: 0.2, params: .pinch),
                                                          K(t: 0.33, params: .pinch), K(t: 0.36, params: .open), K(t: 0.6, params: .open)])
        XCTAssertEqual(e, [.click])
    }

    func testDictationOffMeansDragAndNoProbe() {
        let poster = RecordingEventPoster()
        let probes = OSAllocatedUnfairLockBox(0)
        XCTAssertEqual(events(pipeline(poster, overText: true, enabled: false, probes: probes), holdKeys), [.dragBegan, .dragEnded])
        XCTAssertEqual(probes.value, 0)
    }

    func testHandLostWhileDictatingEndsIt() {
        var r = GestureRun()
        var frames = SyntheticHand.sequence([K(t: 0, params: .open), K(t: 0.2, params: .pinch), K(t: 0.8, params: .pinch),
                                             K(t: 0.82, params: nil), K(t: 1.2, params: nil)])
        // Feed with the text-field flag set, as the pipeline would.
        for i in frames.indices {
            let (t, f) = frames[i]
            let feats = f.flatMap(FeatureExtractor.extract)
            let e = r.machine.step(GestureInput(timestamp: t, features: feats, scores: feats.map(RuleClassifier.scores), overTextField: true),
                                   settings: r.settings)
            r.events += e.map { (t, $0) }
        }
        frames.removeAll()
        XCTAssertEqual(r.kinds, [.dictationBegan, .dictationEnded])
    }

    func testReleaseAllEndsDictation() {
        var m = GestureStateMachine()
        for (t, f) in SyntheticHand.sequence([K(t: 0, params: .open), K(t: 0.2, params: .pinch), K(t: 0.8, params: .pinch)]) {
            let feats = f.flatMap(FeatureExtractor.extract)
            _ = m.step(GestureInput(timestamp: t, features: feats, scores: feats.map(RuleClassifier.scores), overTextField: true),
                       settings: GestureSettings())
        }
        XCTAssertEqual(m.state, .dictating)
        XCTAssertTrue(m.cursorFrozen)
        XCTAssertEqual(m.releaseAll(), [.dictationEnded])
    }
}

// MARK: - DictationService with fakes

@MainActor
final class RecordingInserter: TextInserting {
    var inserted: [String] = []
    func insert(_ text: String, mode: InsertionMode) { inserted.append(text) }
}

/// Scripted speech engine.
final class FakeTranscriber: SpeechTranscribing, @unchecked Sendable {
    let engineName = "Fake"
    var phrasesOnStart: [String] = []
    var phrasesOnFinish: [String] = []
    var prepareError: DictationError?
    var prepareDelay: Duration = .zero
    private(set) var started = false
    private(set) var finished = false
    private(set) var cancelled = false
    private var onText: (@Sendable (String) -> Void)?

    func prepare(locale: Locale, progress: @escaping @Sendable (Double) -> Void) async throws {
        if prepareDelay > .zero { try? await Task.sleep(for: prepareDelay) }
        if let prepareError { throw prepareError }
        progress(1)
    }

    func start(locale: Locale, onText: @escaping @Sendable (String) -> Void, onLevel: @escaping @Sendable (Float) -> Void) async throws {
        started = true
        self.onText = onText
        onLevel(0.5)
        phrasesOnStart.forEach(onText)
    }

    func finish() async {
        finished = true
        phrasesOnFinish.forEach { onText?($0) }
    }

    func cancel() async { cancelled = true }
}

@MainActor
final class DictationServiceTests: XCTestCase {
    private func until(_ condition: @autoclosure () -> Bool, timeout: Double = 2) async {
        let end = Date().addingTimeInterval(timeout)
        while !condition() && Date() < end { try? await Task.sleep(for: .milliseconds(10)) }
    }

    func testTypesPhrasesWithSpacingThenStops() async {
        let fake = FakeTranscriber()
        fake.phrasesOnStart = ["Hello there"]
        fake.phrasesOnFinish = ["how are you?"]
        let inserter = RecordingInserter()
        let svc = DictationService(makeTranscriber: { fake }, inserter: inserter, authorize: { nil })
        svc.begin(locale: Locale(identifier: "en_US"), mode: .type)
        await until(svc.phase == .listening)
        await until(inserter.inserted.count == 1)
        svc.end()
        await until(svc.phase == .idle && inserter.inserted.count == 2)
        XCTAssertEqual(inserter.inserted, ["Hello there", " how are you?"])
        XCTAssertTrue(fake.finished)
        XCTAssertNil(svc.lastError)
    }

    func testLettingGoDuringPrepareNeverListens() async {
        let fake = FakeTranscriber()
        fake.prepareDelay = .milliseconds(150)
        let svc = DictationService(makeTranscriber: { fake }, inserter: RecordingInserter(), authorize: { nil })
        svc.begin(locale: .current, mode: .type)
        svc.end() // still preparing
        await until(svc.phase == .idle)
        try? await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(svc.phase, .idle)
        XCTAssertFalse(fake.started, "the microphone never starts")
    }

    func testMissingPermissionReportsAndNeverStarts() async {
        let fake = FakeTranscriber()
        var messages: [String] = []
        let svc = DictationService(makeTranscriber: { fake }, inserter: RecordingInserter(),
                                   authorize: { .permissionMissing("Microphone") })
        svc.onMessage = { messages.append($0) }
        svc.begin(locale: .current, mode: .type)
        await until(svc.lastError != nil)
        XCTAssertEqual(svc.phase, .idle)
        XCTAssertFalse(fake.started)
        XCTAssertTrue(messages.first?.contains("Microphone") == true)
    }

    func testPrepareFailureReturnsToIdle() async {
        let fake = FakeTranscriber()
        fake.prepareError = .onDeviceUnavailable
        let svc = DictationService(makeTranscriber: { fake }, inserter: RecordingInserter(), authorize: { nil })
        svc.begin(locale: .current, mode: .type)
        await until(svc.lastError != nil)
        XCTAssertEqual(svc.phase, .idle)
        XCTAssertFalse(fake.started)
        // And it works again afterwards.
        fake.prepareError = nil
        svc.begin(locale: .current, mode: .type)
        await until(svc.phase == .listening)
        XCTAssertTrue(fake.started)
    }

    func testCancelDropsPendingText() async {
        let fake = FakeTranscriber()
        fake.phrasesOnFinish = ["should not appear"]
        let inserter = RecordingInserter()
        let svc = DictationService(makeTranscriber: { fake }, inserter: inserter, authorize: { nil })
        svc.begin(locale: .current, mode: .type)
        await until(svc.phase == .listening)
        svc.cancel()
        await until(fake.cancelled)
        XCTAssertEqual(svc.phase, .idle)
        XCTAssertTrue(inserter.inserted.isEmpty)
    }

    func testLevelsFeedTheWaveform() async {
        let fake = FakeTranscriber()
        let svc = DictationService(makeTranscriber: { fake }, inserter: RecordingInserter(), authorize: { nil })
        svc.begin(locale: .current, mode: .type)
        await until(svc.levels.last == 0.5)
        XCTAssertEqual(svc.levels.count, DictationService.levelCount)
        XCTAssertEqual(svc.levels.last, 0.5)
    }
}

/// The SFSpeechRecognizer fallback can't listen in unit tests (no microphone grant), but its setup
/// must either succeed on-device or refuse with "on-device unavailable", never anything else.
final class LegacyTranscriberSmokeTests: XCTestCase {
    func testPrepareIsOnDeviceOrRefuses() async {
        let t = LegacyTranscriber()
        do {
            try await t.prepare(locale: Locale(identifier: "en_US")) { _ in }
        } catch let e as DictationError {
            XCTAssertTrue(e == .onDeviceUnavailable || e == .localeUnsupported("en_US"), "\(e)")
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testUnknownLocaleIsRejected() async {
        do {
            try await LegacyTranscriber().prepare(locale: Locale(identifier: "xx_XX")) { _ in }
            XCTFail("should refuse")
        } catch {
            XCTAssertNotNil(error as? DictationError)
        }
    }
}
