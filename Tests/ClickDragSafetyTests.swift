import XCTest
@testable import Midair

/// Actions through the real pipeline with a recording poster: the mouse is never stuck down.
final class ClickDragSafetyTests: XCTestCase {
    typealias K = SyntheticHand.Key

    private func pipeline(_ poster: RecordingEventPoster, configure: (inout PipelineConfig) -> Void = { _ in }) -> TrackingPipeline {
        var cfg = PipelineConfig()
        cfg.screens = .fromCocoa([CGRect(x: 0, y: 0, width: 1500, height: 1000)])
        configure(&cfg)
        return TrackingPipeline(config: cfg, poster: poster) { _ in }
    }

    @discardableResult
    private func feed(_ p: TrackingPipeline, _ keys: [K]) -> [PipelineOutput] {
        SyntheticHand.sequence(keys).map { p.step(hands: $0.frame.map { [$0] } ?? [], timestamp: $0.t) }
    }

    func testTapClicksWhereThePinchBegan() {
        let poster = RecordingEventPoster()
        let p = pipeline(poster)
        feed(p, [K(t: 0, params: .open), K(t: 0.3, params: .open), K(t: 0.36, params: .pinch),
                 K(t: 0.5, params: .pinch), K(t: 0.53, params: .open), K(t: 0.8, params: .open)])
        let b = poster.buttons
        XCTAssertEqual(b.count, 2)
        XCTAssertEqual(b.map(\.down), [true, false])
        XCTAssertEqual(b[0].point, b[1].point)
        XCTAssertEqual(b[0].count, 1)
        // The cursor was frozen during the pinch: the click is at the last move before it.
        let movesBeforeClick = poster.events.prefix { if case .button = $0 { false } else { true } }
            .compactMap { if case .move(let pt, _) = $0 { pt } else { nil } }
        XCTAssertEqual(b[0].point, movesBeforeClick.last)
        XCTAssertTrue(poster.buttonsBalanced)
    }

    func testDoubleTapSendsClickCountTwo() {
        let poster = RecordingEventPoster()
        let p = pipeline(poster)
        feed(p, [K(t: 0, params: .open), K(t: 0.2, params: .pinch), K(t: 0.33, params: .pinch), K(t: 0.36, params: .open),
                 K(t: 0.5, params: .open), K(t: 0.53, params: .pinch), K(t: 0.66, params: .pinch), K(t: 0.7, params: .open),
                 K(t: 0.9, params: .open)])
        XCTAssertEqual(poster.buttons.map(\.count), [1, 1, 2, 2])
    }

    func testDragPostsDownDraggedMovesUp() {
        let poster = RecordingEventPoster()
        let p = pipeline(poster)
        var moved = HandParams.pinch
        moved.wrist.x += 0.15
        feed(p, [K(t: 0, params: .open), K(t: 0.2, params: .pinch), K(t: 0.5, params: .pinch), K(t: 1.0, params: moved),
                 K(t: 1.05, params: .open), K(t: 1.2, params: .open)])
        XCTAssertEqual(poster.buttons.map(\.down), [true, false])
        let draggedMoves = poster.events.filter { if case .move(_, true) = $0 { true } else { false } }
        XCTAssertGreaterThan(draggedMoves.count, 5, "moves while the button is down are drag events")
        XCTAssertTrue(poster.buttonsBalanced)
    }

    func testHandLostDuringDragReleasesButton() {
        let poster = RecordingEventPoster()
        let p = pipeline(poster)
        feed(p, [K(t: 0, params: .open), K(t: 0.1, params: .pinch), K(t: 0.6, params: .pinch), K(t: 0.62, params: nil), K(t: 1.0, params: nil)])
        XCTAssertTrue(poster.buttonsBalanced)
    }

    func testCameraFrameGapReleasesDragBeforeRecognitionResumes() {
        let poster = RecordingEventPoster()
        let p = pipeline(poster)
        feed(p, [K(t: 0, params: .open), K(t: 0.2, params: .pinch), K(t: 0.65, params: .pinch)])
        XCTAssertEqual(poster.buttons.map(\.down), [true])
        let resumed = SyntheticHand.frame(.pinch, t: 1.45)
        _ = p.step(hands: [resumed], timestamp: 1.45)
        XCTAssertEqual(poster.buttons.map(\.down), [true, false])
    }

    func testReleaseAllFromAnotherThreadReleasesButton() {
        let poster = RecordingEventPoster()
        let p = pipeline(poster)
        feed(p, [K(t: 0, params: .open), K(t: 0.1, params: .pinch), K(t: 0.6, params: .pinch)])
        XCTAssertEqual(poster.buttons.last?.down, true, "dragging")
        let done = expectation(description: "released")
        DispatchQueue.global().async { p.releaseAll(); done.fulfill() }
        wait(for: [done], timeout: 2)
        XCTAssertTrue(poster.buttonsBalanced)
    }

    func testTurningInputOffMidDragReleases() {
        let poster = RecordingEventPoster()
        let p = pipeline(poster)
        feed(p, [K(t: 0, params: .open), K(t: 0.1, params: .pinch), K(t: 0.6, params: .pinch)])
        p.config.driveInput = false
        feed(p, [K(t: 0.63, params: .pinch), K(t: 0.8, params: .pinch), K(t: 0.85, params: .open)])
        XCTAssertTrue(poster.buttonsBalanced)
        XCTAssertEqual(poster.buttons.count, 2)
    }

    func testTestModeRecognizesButPostsNothing() {
        let poster = RecordingEventPoster()
        let p = pipeline(poster) { $0.driveInput = false }
        let outputs = feed(p, [K(t: 0, params: .open), K(t: 0.2, params: .pinch), K(t: 0.33, params: .pinch), K(t: 0.36, params: .open),
                               K(t: 0.5, params: .thumbLeft), K(t: 1.2, params: .thumbLeft)])
        let events = outputs.flatMap(\.events)
        XCTAssertTrue(events.contains(.click))
        XCTAssertTrue(events.contains(.triggered(.thumbLeft)))
        XCTAssertTrue(poster.events.isEmpty, "\(poster.events)")
    }

    /// Fuzz: random poses and dropouts. The button must always alternate and end up released.
    func testRandomSequencesNeverLeaveButtonDown() {
        let poses: [HandParams?] = [.open, .pinch, .fist, .thumbLeft, .peace, nil]
        for seed in 1...20 {
            var rng = SeededRandom(seed: UInt64(seed))
            var keys: [K] = []
            var t = 0.0
            while t < 6 {
                let i = Int((rng.next(1) + 1) / 2 * Float(poses.count - 1) + 0.5)
                keys.append(K(t: t, params: poses[min(i, poses.count - 1)]))
                t += 0.05 + Double((rng.next(1) + 1) / 2) * 0.5
            }
            let poster = RecordingEventPoster()
            let p = pipeline(poster)
            feed(p, keys)
            p.releaseAll()
            XCTAssertTrue(poster.buttonsBalanced, "seed \(seed)")
        }
    }

    func testFistScrollFollowsTheHandWithPhases() {
        let poster = RecordingEventPoster()
        let p = pipeline(poster)
        feed(p, [K(t: 0, params: .open), K(t: 0.2, params: .fist)]
             + SyntheticHand.hold(.fist, from: 0.3, to: 0.8, move: SIMD2(0, 0.15))
             + [K(t: 0.83, params: .open), K(t: 2.0, params: .open)])
        let s = poster.scrolls
        XCTAssertEqual(s.first?.phase, .began)
        let changed = s.filter { $0.phase == .changed }
        XCTAssertGreaterThan(changed.map { Int($0.dy) }.reduce(0, +), 300, "hand moving down scrolls content down (positive)")
        XCTAssertTrue(s.contains { $0.phase == .ended })
        XCTAssertTrue(s.contains { $0.phase == .momentumBegan }, "letting go mid-move coasts")
        XCTAssertEqual(s.last?.phase, .momentumEnded, "momentum always ends")
        XCTAssertTrue(poster.buttons.isEmpty, "scrolling never clicks")
    }

    func testReverseScroll() {
        let poster = RecordingEventPoster()
        let p = pipeline(poster) { $0.reverseScroll = true }
        feed(p, [K(t: 0, params: .open), K(t: 0.2, params: .fist)] + SyntheticHand.hold(.fist, from: 0.3, to: 0.8, move: SIMD2(0, 0.15)))
        XCTAssertLessThan(poster.scrolls.filter { $0.phase == .changed }.map { Int($0.dy) }.reduce(0, +), -300)
    }

    /// Held gestures are reported to the app (which runs their action); the pipeline posts no keys itself.
    func testHeldGesturesAreReportedNotPerformedByThePipeline() {
        let poster = RecordingEventPoster()
        let p = pipeline(poster)
        let events = feed(p, [K(t: 0, params: .open), K(t: 0.2, params: .thumbLeft), K(t: 1.0, params: .thumbLeft), K(t: 1.1, params: .open),
                              K(t: 1.5, params: .open), K(t: 1.6, params: .thumbRight), K(t: 2.4, params: .thumbRight), K(t: 2.5, params: .open),
                              K(t: 2.9, params: .open), K(t: 3.0, params: .thumbsUp), K(t: 3.6, params: .thumbsUp), K(t: 3.7, params: .open),
                              K(t: 4.1, params: .open), K(t: 4.2, params: .peace), K(t: 5.2, params: .peace)]).flatMap(\.events)
        XCTAssertEqual(events, [.triggered(.thumbLeft), .triggered(.thumbRight), .triggered(.thumbsUp), .triggered(.peace)])
        XCTAssertTrue(poster.keys.isEmpty)
    }

    func testClickDragControllerNeverDoubleDowns() {
        let poster = RecordingEventPoster()
        let c = ClickDragController(poster: poster)
        c.beginDrag(at: .zero)
        c.beginDrag(at: .zero)
        c.click(at: .zero, time: 0) // releases the drag first
        c.release(at: .zero)
        c.release(at: .zero)
        XCTAssertTrue(poster.buttonsBalanced)
        XCTAssertEqual(poster.buttons.map(\.down), [true, false, true, false])
    }
}
