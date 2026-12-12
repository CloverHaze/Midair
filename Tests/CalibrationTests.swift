import XCTest
@testable import Midair

final class CalibrationTests: XCTestCase {
    func testNormalizeAndClamp() {
        let c = Calibration(minX: 0.2, minY: 0.2, maxX: 0.6, maxY: 0.7)
        XCTAssertEqual(c.normalize(SIMD2(0.2, 0.2)), SIMD2(0, 0))
        XCTAssertEqual(c.normalize(SIMD2(0.6, 0.7)), SIMD2(1, 1))
        let mid = c.normalize(SIMD2(0.4, 0.45))
        XCTAssertEqual(mid.x, 0.5, accuracy: 1e-6)
        XCTAssertEqual(mid.y, 0.5, accuracy: 1e-6)
        XCTAssertEqual(c.normalize(SIMD2(0, 1)), SIMD2(0, 1), "outside the range clamps to the edge")
    }

    func testInvalidCalibrationFallsBackToStandard() {
        let tiny = Calibration(minX: 0.5, minY: 0.5, maxX: 0.52, maxY: 0.9)
        XCTAssertFalse(tiny.isValid)
        XCTAssertEqual(tiny.normalize(SIMD2(0.5, 0.45)), Calibration.standard.normalize(SIMD2(0.5, 0.45)))
    }

    func testCodableRoundTrip() throws {
        let c = Calibration(minX: 0.1, minY: 0.2, maxX: 0.7, maxY: 0.8)
        XCTAssertEqual(try JSONDecoder().decode(Calibration.self, from: JSONEncoder().encode(c)), c)
    }

    /// Holds the point still for `seconds` at 30 fps, returning the last outcome.
    @discardableResult
    private func hold(_ s: inout CalibrationSession, _ p: SIMD2<Float>, from t: inout Double, seconds: Double = 1.1) -> CalibrationSession.Outcome {
        var last = CalibrationSession.Outcome.holding
        let end = t + seconds
        while t < end {
            last = s.add(p, at: t)
            t += 1.0 / 30
            if case .holding = last { continue }
            return last
        }
        return last
    }

    func testFullRoutineProducesInsetRange() {
        var s = CalibrationSession()
        var t = 0.0
        XCTAssertEqual(hold(&s, SIMD2(0.25, 0.25), from: &t), .captured(.topLeft))
        XCTAssertEqual(hold(&s, SIMD2(0.75, 0.25), from: &t), .captured(.topRight))
        XCTAssertEqual(hold(&s, SIMD2(0.75, 0.65), from: &t), .captured(.bottomRight))
        guard case .finished(let c) = hold(&s, SIMD2(0.25, 0.65), from: &t) else { return XCTFail("should finish") }
        // Raw range 0.25–0.75 × 0.25–0.65, inset 4% of the size each side.
        XCTAssertEqual(c.minX, 0.27, accuracy: 1e-5)
        XCTAssertEqual(c.maxX, 0.73, accuracy: 1e-5)
        XCTAssertEqual(c.minY, 0.266, accuracy: 1e-5)
        XCTAssertEqual(c.maxY, 0.634, accuracy: 1e-5)
        XCTAssertTrue(s.isFinished)
    }

    func testMovingResetsTheHold() {
        var s = CalibrationSession()
        var t = 0.0
        for i in 0..<60 {
            // Drifting 0.01 per frame: never still for a full second.
            XCTAssertEqual(s.add(SIMD2(0.2 + Float(i) * 0.01, 0.3), at: t), .holding)
            t += 1.0 / 30
        }
        XCTAssertLessThan(s.progress, 1)
    }

    func testLosingTheHandResetsTheHold() {
        var s = CalibrationSession()
        var t = 0.0
        hold(&s, SIMD2(0.3, 0.3), from: &t, seconds: 0.6)
        XCTAssertGreaterThan(s.progress, 0.4)
        _ = s.add(nil, at: t)
        XCTAssertEqual(s.progress, 0)
    }

    func testStayingOnOneSpotCannotCaptureTwoCorners() {
        var s = CalibrationSession()
        var t = 0.0
        XCTAssertEqual(hold(&s, SIMD2(0.3, 0.3), from: &t), .captured(.topLeft))
        XCTAssertEqual(hold(&s, SIMD2(0.31, 0.3), from: &t, seconds: 3), .holding)
        XCTAssertEqual(s.current, .topRight)
    }

    func testWrongOrderFails() {
        var s = CalibrationSession()
        var t = 0.0
        hold(&s, SIMD2(0.75, 0.25), from: &t) // "top left" given on the right
        hold(&s, SIMD2(0.25, 0.25), from: &t)
        hold(&s, SIMD2(0.25, 0.65), from: &t)
        guard case .failed = hold(&s, SIMD2(0.75, 0.65), from: &t) else { return XCTFail("should fail") }
    }

    func testTooSmallRangeFails() {
        var s = CalibrationSession()
        s.minimumSeparation = 0.05
        var t = 0.0
        hold(&s, SIMD2(0.40, 0.40), from: &t)
        hold(&s, SIMD2(0.46, 0.40), from: &t)
        hold(&s, SIMD2(0.46, 0.46), from: &t)
        guard case .failed(let message) = hold(&s, SIMD2(0.40, 0.46), from: &t) else { return XCTFail("should fail") }
        XCTAssertTrue(message.contains("too small"))
    }

    @MainActor
    func testControllerSavesOnlyAfterReview() {
        let defaults = UserDefaults(suiteName: "MidairTests-\(UUID().uuidString)")!
        let settings = SettingsStore(defaults: defaults)
        let ctl = CalibrationController()
        XCTAssertFalse(ctl.save(into: settings))
        ctl.start()
        var t = 0.0
        for corner in [SIMD2<Float>(0.25, 0.25), SIMD2(0.75, 0.25), SIMD2(0.75, 0.65), SIMD2(0.25, 0.65)] {
            for _ in 0..<35 {
                ctl.feed(CursorSample(raw: corner, filtered: corner, normalized: .zero, screen: .zero, timestamp: t), at: t)
                t += 1.0 / 30
            }
        }
        guard case .review(let c) = ctl.state else { return XCTFail("expected review, got \(ctl.state)") }
        XCTAssertEqual(settings.calibration, .standard, "nothing saved before confirming")
        XCTAssertTrue(ctl.save(into: settings))
        XCTAssertEqual(settings.calibration, c)
        XCTAssertEqual(SettingsStore(defaults: defaults).calibration, c, "persisted")
    }
}
