import XCTest
@testable import Midair

final class PerformanceSettingsTests: XCTestCase {
    func testDetectionPacingCapsSixtyHertzToTwentyWithoutCatchup() {
        var pacer = FramePacer(framesPerSecond: 20)
        let accepted = (0..<120).map { Double($0) / 60 }.filter { pacer.accepts($0) }
        XCTAssertEqual(accepted.count, 40)
        XCTAssertTrue(pacer.accepts(5))
        XCTAssertFalse(pacer.accepts(5.01))
        XCTAssertTrue(pacer.accepts(5.05))
    }

    func testPacerAcceptsMatchingCameraRateAndClockReset() {
        var pacer = FramePacer(framesPerSecond: 30)
        let accepted = (0..<30).map { Double($0) / 29.97 }.filter { pacer.accepts($0) }
        XCTAssertEqual(accepted.count, 30)
        XCTAssertTrue(pacer.accepts(0))
        XCTAssertFalse(pacer.accepts(0.001))
    }

    func testSelectedHandAndMinimumConfidenceFilterPipelineInput() {
        let poster = RecordingEventPoster()
        let pipeline = TrackingPipeline(config: PipelineConfig(minimumHandConfidence: 0.75, handPreference: .left),
                                        poster: poster) { _ in }
        let wrongHand = SyntheticHand.frame(.open)
        XCTAssertNil(pipeline.step(hands: [wrongHand], timestamp: 0).hand)
        var left = wrongHand
        left.chirality = .left
        left.confidence = 0.70
        XCTAssertNil(pipeline.step(hands: [left], timestamp: 0.03).hand)
        left.confidence = 0.90
        XCTAssertNotNil(pipeline.step(hands: [left], timestamp: 0.06).hand)
        XCTAssertEqual(poster.moves.count, 1)
    }

    func testDisablingMomentumEndsCoastingAndPreventsNewMomentum() {
        let poster = RecordingEventPoster()
        let scroller = ScrollController(poster: poster)
        let start = SIMD2<Float>(0.5, 0.5)
        let end = SIMD2<Float>(0.5, 0.6)
        scroller.begin(anchor: start, time: 0)
        scroller.update(anchor: end, time: 0.03)
        scroller.end(time: 0.06)
        scroller.tick(time: 0.09)
        XCTAssertTrue(scroller.isCoasting)
        scroller.momentumEnabled = false
        XCTAssertFalse(scroller.isCoasting)
        scroller.begin(anchor: start, time: 0.12)
        scroller.update(anchor: end, time: 0.15)
        scroller.end(time: 0.18)
        XCTAssertFalse(scroller.isCoasting)
    }

    @MainActor
    func testLightweightSettingsAndAdvancedResetPersist() throws {
        let suite = "Midair-performance-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SettingsStore(defaults: defaults)
        XCTAssertEqual(settings.lightweightMode, SettingsStore.lightweightDefault)
        settings.lightweightMode = true
        settings.captureQuality = .high
        settings.targetFrameRate = 24
        settings.trackingHand = .right
        settings.setEnabled(.fist, false)
        settings.setGestureTuning(\.holdPeace, to: 1.1)
        settings.minimumHandConfidence = 0.65
        settings.scrollMomentumEnabled = false
        let reloaded = SettingsStore(defaults: defaults)
        XCTAssertEqual(reloaded.captureConfig, CaptureConfig(quality: .standard, frameRate: 20))
        XCTAssertEqual(reloaded.trackingHand, .right)
        XCTAssertEqual(reloaded.gestureSettings.holdPeace, 1.1)
        XCTAssertFalse(reloaded.scrollMomentumEnabled)
        reloaded.resetAdvanced()
        XCTAssertEqual(reloaded.gestureSettings.holdPeace, GestureSettings().holdPeace)
        XCTAssertFalse(reloaded.isEnabled(.fist))
        XCTAssertEqual(reloaded.minimumHandConfidence, 0.5)
        XCTAssertTrue(reloaded.scrollMomentumEnabled)
        XCTAssertEqual(reloaded.captureConfig.frameRate, 20)
    }
}
