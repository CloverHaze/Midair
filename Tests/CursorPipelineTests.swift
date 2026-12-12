import XCTest
@testable import Midair

final class CursorPipelineTests: XCTestCase {
    /// An open hand whose index knuckle (the anchor) is at `anchor`.
    private func hand(anchor: SIMD2<Float>, t: Double, confidence: Float = 0.9) -> HandFrame {
        var p = SyntheticHand.with(.open, anchorAt: anchor)
        p.confidence = confidence
        var f = SyntheticHand.frame(p, t: t)
        f.points[CursorAnchor.landmark] = anchor // exact, despite float error
        return f
    }

    private func config(driveInput: Bool = true) -> PipelineConfig {
        PipelineConfig(calibration: Calibration(minX: 0.2, minY: 0.2, maxX: 0.8, maxY: 0.8),
                       screens: .fromCocoa([CGRect(x: 0, y: 0, width: 1000, height: 1000)]),
                       driveInput: driveInput)
    }

    func testAnchorIsMappedThroughCalibrationToScreen() throws {
        let poster = RecordingEventPoster()
        let pipeline = TrackingPipeline(config: config(), poster: poster) { _ in }
        let out = pipeline.step(hands: [hand(anchor: SIMD2(0.5, 0.5), t: 0)], timestamp: 0)
        let c = try XCTUnwrap(out.cursor)
        XCTAssertEqual(c.normalized, SIMD2(0.5, 0.5))
        XCTAssertEqual(c.screen, CGPoint(x: 500, y: 500))
        XCTAssertEqual(poster.moves, [CGPoint(x: 500, y: 500)])
    }

    func testStillHandPostsOnce() {
        let poster = RecordingEventPoster()
        let pipeline = TrackingPipeline(config: config(), poster: poster) { _ in }
        for i in 0..<30 { _ = pipeline.step(hands: [hand(anchor: SIMD2(0.3, 0.6), t: Double(i) / 30)], timestamp: Double(i) / 30) }
        XCTAssertEqual(poster.moves.count, 1)
    }

    func testCursorOffMeansNoEvents() {
        let poster = RecordingEventPoster()
        let pipeline = TrackingPipeline(config: config(driveInput: false), poster: poster) { _ in }
        let out = pipeline.step(hands: [hand(anchor: SIMD2(0.4, 0.4), t: 0)], timestamp: 0)
        XCTAssertNotNil(out.cursor, "samples are still produced (Debug, calibration)")
        XCTAssertTrue(poster.moves.isEmpty)
    }

    func testLowConfidenceHandIsIgnored() {
        let poster = RecordingEventPoster()
        let pipeline = TrackingPipeline(config: config(), poster: poster) { _ in }
        let out = pipeline.step(hands: [hand(anchor: SIMD2(0.4, 0.4), t: 0, confidence: 0.2)], timestamp: 0)
        XCTAssertNil(out.hand)
        XCTAssertNil(out.cursor)
        XCTAssertTrue(poster.moves.isEmpty)
    }

    func testConfigChangeAppliesOnNextFrame() {
        let poster = RecordingEventPoster()
        let pipeline = TrackingPipeline(config: config(), poster: poster) { _ in }
        _ = pipeline.step(hands: [hand(anchor: SIMD2(0.5, 0.5), t: 0)], timestamp: 0)
        var cfg = config()
        cfg.screens = .fromCocoa([CGRect(x: 0, y: 0, width: 2000, height: 1000)])
        pipeline.config = cfg
        let out = pipeline.step(hands: [hand(anchor: SIMD2(0.5, 0.5), t: 1.0 / 30)], timestamp: 1.0 / 30)
        XCTAssertEqual(out.cursor?.screen, CGPoint(x: 1000, y: 500))
    }

    func testEveryPostedPointIsOnScreen() {
        let poster = RecordingEventPoster()
        var cfg = config()
        cfg.screens = .fromCocoa([CGRect(x: 0, y: 0, width: 1512, height: 982), CGRect(x: 1512, y: 400, width: 1080, height: 1920)])
        let pipeline = TrackingPipeline(config: cfg, poster: poster) { _ in }
        let mapper = ScreenMapper(layout: cfg.screens)
        for i in 0..<200 {
            let t = Double(i) / 30
            let a = SIMD2<Float>(Float(0.5 + 0.6 * sin(t * 3)), Float(0.5 + 0.6 * cos(t * 2)))
            _ = pipeline.step(hands: [hand(anchor: a, t: t)], timestamp: t)
        }
        XCTAssertFalse(poster.moves.isEmpty)
        for p in poster.moves { XCTAssertNotNil(mapper.screenIndex(containing: p), "\(p) off-screen") }
    }
}
