import XCTest
@testable import Midair

/// Gesture timing and the misfire suite (PLAN §4).
final class StateMachineTests: XCTestCase {
    typealias K = SyntheticHand.Key

    private func run(_ keys: [K], settings: GestureSettings = GestureSettings()) -> GestureRun {
        var r = GestureRun()
        r.settings = settings
        r.feed(SyntheticHand.sequence(keys))
        return r
    }

    func testPinchTapClicksOnce() {
        let r = run([K(t: 0, params: .open), K(t: 0.3, params: .open), K(t: 0.36, params: .pinch),
                     K(t: 0.5, params: .pinch), K(t: 0.53, params: .open), K(t: 0.9, params: .open)])
        XCTAssertEqual(r.kinds, [.click])
    }

    func testDoubleTapClicksTwice() {
        let r = run([K(t: 0, params: .open), K(t: 0.2, params: .pinch), K(t: 0.33, params: .pinch),
                     K(t: 0.36, params: .open), K(t: 0.5, params: .open), K(t: 0.53, params: .pinch),
                     K(t: 0.66, params: .pinch), K(t: 0.7, params: .open), K(t: 1.0, params: .open)])
        XCTAssertEqual(r.kinds, [.click, .click])
    }

    func testPinchHoldDrags() {
        var moved = HandParams.pinch
        moved.wrist.x += 0.15
        let r = run([K(t: 0, params: .open), K(t: 0.2, params: .pinch), K(t: 0.5, params: .pinch),
                     K(t: 1.0, params: moved), K(t: 1.05, params: .open), K(t: 1.3, params: .open)])
        XCTAssertEqual(r.kinds, [.dragBegan, .dragEnded])
    }

    func testBlipShorterThanCommitIsIgnored() {
        // One pinch frame (noise) must not click.
        var r = GestureRun()
        let open = SyntheticHand.frame(.open), pinch = SyntheticHand.frame(.pinch)
        r.feed([(0, open), (0.033, open), (0.066, pinch), (0.1, open), (0.133, open)])
        XCTAssertTrue(r.kinds.isEmpty)
    }

    /// Misfire: closing the hand into a fist passes the thumb by the index tip. No click, no drag.
    func testClosingFistNeverClicks() {
        var middle = HandParams.open
        middle.curls = [0.5, 0.5, 0.5, 0.5]
        middle.thumb = .pinchIndex
        for duration in [0.15, 0.3, 0.6] {
            let frames = SyntheticHand.sequence([K(t: 0, params: .open), K(t: 0.3, params: .open),
                                                 K(t: 0.3 + duration / 2, params: middle), K(t: 0.3 + duration, params: .fist),
                                                 K(t: 1.5, params: .fist), K(t: 1.7, params: .open), K(t: 2.0, params: .open)])
            // Sanity: the sequence really passes through pinch distance.
            let minPinch = frames.compactMap { $0.frame.flatMap(FeatureExtractor.extract)?.pinchDistance }.min() ?? 1
            XCTAssertLessThan(minPinch, GestureSettings().pinchEnter, "fixture must pass through pinch distance")
            var r = GestureRun()
            r.feed(frames)
            XCTAssertEqual(r.count(.click), 0, "closing over \(duration) s")
            XCTAssertEqual(r.count(.dragBegan), 0, "closing over \(duration) s")
        }
    }

    func testFistScrolls() {
        let r = run([K(t: 0, params: .open), K(t: 0.2, params: .fist)]
                    + SyntheticHand.hold(.fist, from: 0.3, to: 1.0, move: SIMD2(0, -0.2))
                    + [K(t: 1.2, params: .open), K(t: 1.4, params: .open)])
        XCTAssertEqual(r.kinds, [.scrollBegan, .scrollEnded])
    }

    func testThumbSidewaysFiresOncePerHold() {
        let r = run([K(t: 0, params: .open), K(t: 0.2, params: .thumbLeft)]
                    + SyntheticHand.hold(.thumbLeft, from: 0.25, to: 2.5))
        XCTAssertEqual(r.kinds, [.triggered(.thumbLeft)], "holding longer must not repeat")
        let fired = r.events.first?.t ?? 0
        XCTAssertGreaterThanOrEqual(fired, 0.2 + GestureSettings().holdDesktopSwitch - 0.05)
    }

    func testReleasingAndRepeatingFiresAgain() {
        let r = run([K(t: 0, params: .open), K(t: 0.2, params: .thumbRight), K(t: 0.9, params: .thumbRight),
                     K(t: 1.0, params: .open), K(t: 1.4, params: .open), K(t: 1.5, params: .thumbRight),
                     K(t: 2.3, params: .thumbRight)])
        XCTAssertEqual(r.kinds, [.triggered(.thumbRight), .triggered(.thumbRight)])
    }

    func testThumbsUpAndPeace() {
        XCTAssertEqual(run([K(t: 0, params: .open), K(t: 0.2, params: .thumbsUp), K(t: 0.9, params: .thumbsUp)]).kinds,
                       [.triggered(.thumbsUp)])
        XCTAssertEqual(run([K(t: 0, params: .open), K(t: 0.2, params: .peace), K(t: 1.2, params: .peace)]).kinds,
                       [.triggered(.peace)])
        // Peace needs its full hold (0.6 s): a short flash does nothing.
        XCTAssertTrue(run([K(t: 0, params: .open), K(t: 0.1, params: .peace), K(t: 0.45, params: .peace),
                           K(t: 0.5, params: .open), K(t: 1.0, params: .open)]).kinds.isEmpty)
    }

    /// Misfire: a wave (fast side-to-side), including thumb-sideways frames, never switches desktops.
    func testWaveNeverSwitchesDesktop() {
        var keys: [K] = []
        var t = 0.0
        var right = true
        while t < 3 {
            var p: HandParams = Int(t * 4) % 3 == 0 ? .thumbLeft : .open
            p.wrist.x = right ? 0.65 : 0.35
            keys.append(K(t: t, params: p))
            right.toggle()
            t += 0.25 // 2 Hz wave
        }
        let r = run(keys)
        XCTAssertTrue(r.kinds.filter { if case .triggered = $0 { true } else { false } }.isEmpty, "\(r.kinds)")
    }

    func testDisabledGesturesDoNothing() {
        var s = GestureSettings()
        s.disabled = [.pinch, .fist, .thumbLeft]
        let tap = run([K(t: 0, params: .open), K(t: 0.2, params: .pinch), K(t: 0.35, params: .pinch), K(t: 0.4, params: .open), K(t: 0.6, params: .open)], settings: s)
        XCTAssertTrue(tap.kinds.isEmpty)
        let fist = run([K(t: 0, params: .open), K(t: 0.2, params: .fist), K(t: 0.8, params: .fist)], settings: s)
        XCTAssertTrue(fist.kinds.isEmpty)
        let thumb = run([K(t: 0, params: .open), K(t: 0.2, params: .thumbLeft), K(t: 1.0, params: .thumbLeft)], settings: s)
        XCTAssertTrue(thumb.kinds.isEmpty)
    }

    /// Misfire: brief dropouts (low confidence or no hand) change nothing and fire nothing.
    func testBriefDropoutChangesNothing() {
        var r = GestureRun()
        let open = SyntheticHand.frame(.open)
        var lowConfidence = open
        lowConfidence.confidence = 0.2
        r.feed([(0, open), (0.033, open), (0.066, nil), (0.1, lowConfidence), (0.133, nil), (0.166, open)])
        XCTAssertTrue(r.kinds.isEmpty)
        XCTAssertEqual(r.states, [.hover, .hover, .hover, .hover, .hover, .hover])
    }

    /// Safety: hand lost while dragging → drag ends within the timeout.
    func testHandLostWhileDraggingReleases() {
        let frames = SyntheticHand.sequence([K(t: 0, params: .open), K(t: 0.1, params: .pinch), K(t: 0.6, params: .pinch),
                                             K(t: 0.62, params: nil), K(t: 1.2, params: nil)])
        var r = GestureRun()
        r.feed(frames)
        XCTAssertEqual(r.kinds, [.dragBegan, .dragEnded])
        let lastSeen = frames.last { $0.frame != nil }!.t
        let ended = r.events.last!.t
        // The timer starts at the first missing frame, so: timeout + up to two frame intervals.
        XCTAssertLessThanOrEqual(ended - lastSeen, GestureSettings().lostTimeout + 2.0 / 30 + 1e-6)
        XCTAssertEqual(r.machine.state, .idle)
    }

    func testReleaseAllEndsDragAndScroll() {
        var r = GestureRun()
        r.feed(SyntheticHand.sequence([K(t: 0, params: .open), K(t: 0.1, params: .pinch), K(t: 0.6, params: .pinch)]))
        XCTAssertEqual(r.machine.state, .dragging)
        XCTAssertEqual(r.machine.releaseAll(), [.dragEnded])
        XCTAssertEqual(r.machine.state, .idle)
        XCTAssertEqual(r.machine.releaseAll(), [], "nothing left to release")
    }

    func testCursorFrozenWhilePinchPendingAndScrolling() {
        var r = GestureRun()
        r.feed(SyntheticHand.sequence([K(t: 0, params: .open), K(t: 0.1, params: .open)]))
        XCTAssertFalse(r.machine.cursorFrozen)
        r.feed([(0.2, SyntheticHand.frame(.pinch, t: 0.2))])
        XCTAssertTrue(r.machine.cursorFrozen, "the click must land where the pinch began")
        var s = GestureRun()
        s.feed(SyntheticHand.sequence([K(t: 0, params: .open), K(t: 0.1, params: .fist), K(t: 0.4, params: .fist)]))
        XCTAssertEqual(s.machine.state, .scrolling)
        XCTAssertTrue(s.machine.cursorFrozen)
    }
}
