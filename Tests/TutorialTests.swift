import XCTest
@testable import Midair

final class TutorialTests: XCTestCase {
    func testPointRequiresOpenHandOnTarget() {
        var progress = TutorialProgress()
        progress.consume(step: .point, position: TutorialProgress.pointTarget, state: .idle, isPointing: false, events: [])
        XCTAssertFalse(progress.complete)
        progress.consume(step: .point, position: TutorialProgress.pointTarget, state: .hover, isPointing: true, events: [])
        XCTAssertTrue(progress.complete)
    }

    func testDragRequiresGrabFromTitleBarAndReleaseAtTarget() {
        let grab = TutorialProgress.windowOrigin - SIMD2(0, 0.09)
        let drop = TutorialProgress.windowTarget - SIMD2(0, 0.09)
        var missed = TutorialProgress()
        missed.consume(step: .pinch, position: SIMD2(0.9, 0.3), state: .dragging, isPointing: false, events: [.dragBegan])
        missed.consume(step: .pinch, position: drop, state: .hover, isPointing: false, events: [.dragEnded])
        XCTAssertFalse(missed.complete)

        var progress = TutorialProgress()
        progress.consume(step: .pinch, position: grab, state: .dragging, isPointing: false, events: [.dragBegan])
        progress.consume(step: .pinch, position: drop, state: .dragging, isPointing: false, events: [])
        XCTAssertFalse(progress.complete)
        progress.consume(step: .pinch, position: drop, state: .hover, isPointing: false, events: [.dragEnded])
        XCTAssertTrue(progress.complete)
    }

    func testScrollRequiresFistMotionAndSendRequiresThumbsUp() {
        var progress = TutorialProgress()
        progress.consume(step: .fist, position: SIMD2(0.4, 0.4), state: .scrolling, isPointing: false, events: [.scrollBegan])
        XCTAssertFalse(progress.complete)
        progress.consume(step: .fist, position: SIMD2(0.4, 0.7), state: .scrolling, isPointing: false, events: [])
        XCTAssertTrue(progress.complete)

        var send = TutorialProgress()
        send.consume(step: .send, position: nil, state: .idle, isPointing: false, events: [.triggered(.thumbLeft)])
        XCTAssertFalse(send.complete)
        send.consume(step: .send, position: nil, state: .idle, isPointing: false, events: [.triggered(.thumbsUp)])
        XCTAssertTrue(send.complete)
    }

    func testSpeechRequiresRecognizedWordsAndRelease() {
        var progress = TutorialProgress()
        progress.consume(step: .speak, position: nil, state: .dictating, isPointing: false, events: [.dictationBegan])
        progress.receivedSpeech("Test message")
        XCTAssertFalse(progress.complete)
        progress.consume(step: .speak, position: nil, state: .hover, isPointing: false, events: [.dictationEnded])
        progress.receivedSpeech(" ")
        XCTAssertFalse(progress.complete)
        progress.receivedSpeech("Test message")
        XCTAssertTrue(progress.complete)
    }

    func testMockFieldUsesRealPinchWithoutSystemEvents() {
        let poster = RecordingEventPoster()
        let stage = TutorialStage(step: .speak)
        var config = PipelineConfig()
        // A tutorial marker always blocks system events even if the caller leaves driveInput on.
        config.tutorialStage = stage
        let pipeline = TrackingPipeline(config: config, poster: poster, textFieldProbe: { _ in
            XCTFail("Practice must not inspect another app's text fields")
            return false
        }) { _ in }
        let field = TutorialProgress.messageField
        let aim = SIMD2<Float>(Float(field.midX), Float(field.midY))
        let anchor = SIMD2(config.calibration.minX + aim.x * (config.calibration.maxX - config.calibration.minX),
                          config.calibration.minY + aim.y * (config.calibration.maxY - config.calibration.minY))
        var events: [GestureEvent] = []
        for index in 0..<42 {
            let time = Double(index) / 30
            let pose: HandParams = index < 10 || index > 32 ? .open : .pinch
            let hand = SyntheticHand.frame(SyntheticHand.with(pose, anchorAt: anchor), t: time)
            let output = pipeline.step(hands: [hand], timestamp: time)
            XCTAssertEqual(output.tutorialStage, stage)
            XCTAssertFalse(output.droveInput)
            events += output.events
        }
        XCTAssertEqual(events, [.dictationBegan, .dictationEnded])
        XCTAssertTrue(poster.events.isEmpty)
    }
}
