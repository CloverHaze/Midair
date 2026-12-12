import XCTest
@testable import Midair

final class FeatureExtractorTests: XCTestCase {
    private func features(_ p: HandParams) throws -> HandFeatures {
        try XCTUnwrap(FeatureExtractor.extract(SyntheticHand.frame(p)))
    }

    func testInvariantToPositionSizeAndRotation() throws {
        let base = try features(.open)
        var moved = HandParams.open
        moved.wrist = SIMD2(0.3, 0.6)
        moved.size = 0.12
        moved.rotation = 0.4
        let f = try features(moved)
        for (a, b) in zip(base.canonical, f.canonical) {
            XCTAssertEqual(a.x, b.x, accuracy: 1e-3)
            XCTAssertEqual(a.y, b.y, accuracy: 1e-3)
        }
        for (a, b) in zip(base.extensionRatios, f.extensionRatios) { XCTAssertEqual(a, b, accuracy: 1e-3) }
        XCTAssertEqual(base.pinchDistance, f.pinchDistance, accuracy: 1e-3)
        XCTAssertEqual(f.palmAngle, -.pi / 2 + 0.4, accuracy: 1e-3, "palm angle follows the rotation")
    }

    func testInvariantToAspectRatio() throws {
        var wide = HandParams.open
        wide.aspect = 16.0 / 9.0
        let a = try features(.open), b = try features(wide)
        for (x, y) in zip(a.extensionRatios, b.extensionRatios) { XCTAssertEqual(x, y, accuracy: 1e-3) }
        XCTAssertEqual(a.thumbAngle, b.thumbAngle, accuracy: 1e-3)
    }

    func testCanonicalFrameHasWristAtOriginAndMiddleKnuckleUp() throws {
        var p = HandParams.open
        p.rotation = 1.0
        let f = try features(p)
        XCTAssertEqual(f.canonical[0], .zero)
        XCTAssertEqual(f.canonical[9].x, 0, accuracy: 1e-4)
        XCTAssertEqual(f.canonical[9].y, -1, accuracy: 1e-4)
    }

    func testLeftHandIsMirroredIntoRightHandForm() throws {
        var left = HandParams.open
        left.mirrored = true
        left.chirality = .left
        let r = try features(.open), l = try features(left)
        for (a, b) in zip(r.canonical, l.canonical) {
            XCTAssertEqual(a.x, b.x, accuracy: 1e-3)
            XCTAssertEqual(a.y, b.y, accuracy: 1e-3)
        }
    }

    func testExtension() throws {
        let open = try features(.open), fist = try features(.fist)
        for i in 1...4 {
            XCTAssertGreaterThan(open.extended[i], 0.9, "finger \(i) straight")
            XCTAssertLessThan(fist.extended[i], 0.1, "finger \(i) curled")
        }
        XCTAssertLessThan(fist.extended[0], 0.1, "thumb tucked in a fist")
        XCTAssertGreaterThan(try features(.thumbFist).extended[0], 0.9, "thumb out")
    }

    func testPinchDistanceAndThumbDirection() throws {
        XCTAssertLessThan(try features(.pinch).pinchDistance, 0.1)
        XCTAssertGreaterThan(try features(.open).pinchDistance, 0.8)
        XCTAssertEqual(try features(.thumbsUp).thumbAngle, -.pi / 2, accuracy: 0.01)
        XCTAssertEqual(abs(try features(.thumbLeft).thumbAngle), .pi, accuracy: 0.01)
        XCTAssertEqual(try features(.thumbRight).thumbAngle, 0, accuracy: 0.01)
    }

    func testVectorShape() throws {
        let f = try features(.open)
        XCTAssertEqual(f.vector.count, HandFeatures.vectorLength)
        XCTAssertEqual(f.flexion.count, 15)
        XCTAssertEqual(f.tipDistances.count, 10)
        XCTAssertTrue(f.vector.allSatisfy(\.isFinite))
    }

    func testDegenerateHandIsRejected() {
        let flat = HandFrame(points: Array(repeating: SIMD2(0.5, 0.5), count: 21), chirality: .right, confidence: 1, timestamp: 0)
        XCTAssertNil(FeatureExtractor.extract(flat))
    }

    func testHelpers() {
        XCTAssertEqual(smoothstep(0, 1, 0.5), 0.5, accuracy: 1e-6)
        XCTAssertEqual(smoothstep(1, 0, 0.0), 1, "inverted edges")
        XCTAssertEqual(angleDifference(.pi - 0.1, -.pi + 0.1), 0.2, accuracy: 1e-5)
        XCTAssertEqual(FeatureExtractor.bend(SIMD2(0, 0), SIMD2(0, 1), SIMD2(0, 2)), 0, accuracy: 1e-6)
        XCTAssertEqual(FeatureExtractor.bend(SIMD2(0, 0), SIMD2(0, 1), SIMD2(1, 1)), .pi / 2, accuracy: 1e-5)
    }
}
