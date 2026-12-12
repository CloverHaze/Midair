import XCTest
@testable import Midair

final class OneEuroFilterTests: XCTestCase {
    private let p = OneEuroFilter2D.Parameters()

    func testFirstSampleIsPassedThrough() {
        var f = OneEuroFilter2D()
        XCTAssertEqual(f.filter(SIMD2(0.3, 0.7), at: 0, parameters: p), SIMD2(0.3, 0.7))
    }

    func testConstantInputStaysPut() {
        var f = OneEuroFilter2D()
        var out = SIMD2<Float>.zero
        for i in 0..<60 { out = f.filter(SIMD2(0.4, 0.6), at: Double(i) / 30, parameters: p) }
        XCTAssertEqual(out.x, 0.4, accuracy: 1e-6)
        XCTAssertEqual(out.y, 0.6, accuracy: 1e-6)
    }

    /// Jitter of ±0.005 around a still point must shrink a lot.
    func testJitterIsReducedWhenStill() {
        var f = OneEuroFilter2D()
        var rawSpread: Float = 0, outSpread: Float = 0
        var outs: [Float] = []
        for i in 0..<300 {
            let noise: Float = (i % 2 == 0 ? 1 : -1) * 0.005
            let out = f.filter(SIMD2(0.5 + noise, 0.5), at: Double(i) / 30, parameters: p)
            if i > 30 { outs.append(out.x) }
            rawSpread = 0.01
        }
        outSpread = (outs.max() ?? 0) - (outs.min() ?? 0)
        XCTAssertLessThan(outSpread, rawSpread * 0.5, "spread \(outSpread)")
    }

    /// A fast sweep must be followed closely (beta raises the cutoff), unlike plain heavy smoothing.
    func testFastMovementHasLittleLag() {
        var adaptive = OneEuroFilter2D()
        var heavy = OneEuroFilter2D()
        let heavyParams = OneEuroFilter2D.Parameters(minCutoff: 1, beta: 0, derivativeCutoff: 1)
        var lagAdaptive: Float = 0, lagHeavy: Float = 0
        for i in 0..<30 {
            let x = Float(i) / 30 // 1 unit per second, a quick sweep across the range
            let t = Double(i) / 30
            lagAdaptive = x - adaptive.filter(SIMD2(x, 0.5), at: t, parameters: p).x
            lagHeavy = x - heavy.filter(SIMD2(x, 0.5), at: t, parameters: heavyParams).x
        }
        XCTAssertLessThan(lagAdaptive, lagHeavy * 0.5, "adaptive \(lagAdaptive) vs heavy \(lagHeavy)")
        XCTAssertLessThan(lagAdaptive, 0.03)
    }

    func testLongGapRestartsInsteadOfSmoothing() {
        var f = OneEuroFilter2D()
        _ = f.filter(SIMD2(0.1, 0.1), at: 0, parameters: p)
        let out = f.filter(SIMD2(0.9, 0.9), at: 2, parameters: p)
        XCTAssertEqual(out, SIMD2(0.9, 0.9))
    }

    func testDuplicateTimestampReturnsPrevious() {
        var f = OneEuroFilter2D()
        _ = f.filter(SIMD2(0.2, 0.2), at: 1, parameters: p)
        XCTAssertEqual(f.filter(SIMD2(0.8, 0.8), at: 1, parameters: p), SIMD2(0.2, 0.2))
    }

    func testAlpha() {
        // cutoff 1 Hz at 30 fps: tau = 0.159, alpha = 1 / (1 + 0.159 / 0.0333) ≈ 0.173
        XCTAssertEqual(OneEuroFilter2D.alpha(cutoff: 1, dt: 1.0 / 30), 0.173, accuracy: 0.001)
    }
}
