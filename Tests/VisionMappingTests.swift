import XCTest
@testable import Midair

final class VisionMappingTests: XCTestCase {
    private func raw(_ x: Float, _ y: Float) -> [VisionMapping.RawPoint] {
        Array(repeating: .init(x: x, y: y, confidence: 0.8), count: 21)
    }

    func testUnmirroredInputFlipsXAndY() {
        // Raw-image bottom-left (Vision 0,0) is the user-space bottom-right (1,1).
        XCTAssertEqual(VisionMapping.userPoint(x: 0, y: 0, inputMirrored: false), SIMD2(1, 1))
        XCTAssertEqual(VisionMapping.userPoint(x: 1, y: 1, inputMirrored: false), SIMD2(0, 0))
        XCTAssertEqual(VisionMapping.userPoint(x: 0.25, y: 0.75, inputMirrored: false), SIMD2(0.75, 0.25))
    }

    func testMirroredInputFlipsOnlyY() {
        XCTAssertEqual(VisionMapping.userPoint(x: 0.25, y: 0.75, inputMirrored: true), SIMD2(0.25, 0.25))
    }

    /// The user moves their hand to their right. In the raw (un-mirrored) camera image it moves left
    /// (Vision x decreases), and in user space it must move right.
    func testMovingRightInTheWorldMovesRightInUserSpace() {
        let before = VisionMapping.userPoint(x: 0.6, y: 0.5, inputMirrored: false)
        let after = VisionMapping.userPoint(x: 0.4, y: 0.5, inputMirrored: false)
        XCTAssertGreaterThan(after.x, before.x)
    }

    /// Raising the hand: Vision y increases (bottom-left origin), user-space y decreases (top-left origin).
    func testRaisingHandMovesUpInUserSpace() {
        let low = VisionMapping.userPoint(x: 0.5, y: 0.2, inputMirrored: false)
        let high = VisionMapping.userPoint(x: 0.5, y: 0.8, inputMirrored: false)
        XCTAssertLessThan(high.y, low.y)
    }

    func testChiralityPassesThroughForRawImageAndSwapsForMirrored() {
        XCTAssertEqual(VisionMapping.userChirality(.right, inputMirrored: false), .right)
        XCTAssertEqual(VisionMapping.userChirality(.left, inputMirrored: true), .right)
        XCTAssertEqual(VisionMapping.userChirality(.unknown, inputMirrored: true), .unknown)
    }

    func testFrameKeepsOrderConfidenceAndMetadata() throws {
        var points = raw(0.5, 0.5)
        points[8] = .init(x: 0.1, y: 0.9, confidence: 0.3) // index tip
        let frame = try XCTUnwrap(VisionMapping.frame(raw: points, chirality: .left, confidence: 0.77, timestamp: 12.5, inputMirrored: false))
        XCTAssertEqual(frame.points.count, 21)
        XCTAssertEqual(frame.points[8].x, 0.9, accuracy: 1e-6)
        XCTAssertEqual(frame.points[8].y, 0.1, accuracy: 1e-6)
        XCTAssertEqual(frame.pointConfidences[8], 0.3)
        XCTAssertEqual(frame.chirality, .left)
        XCTAssertEqual(frame.confidence, 0.77)
        XCTAssertEqual(frame.timestamp, 12.5)
    }

    func testWrongPointCountIsRejected() {
        XCTAssertNil(VisionMapping.frame(raw: Array(raw(0, 0).prefix(20)), chirality: .right, confidence: 1, timestamp: 0, inputMirrored: false))
    }

    func testJointOrderMatchesLandmarkIndices() {
        XCTAssertEqual(VisionMapping.jointOrder.count, 21)
        XCTAssertEqual(Set(VisionMapping.jointOrder.map(\.rawValue)).count, 21, "no duplicate joints")
        XCTAssertEqual(VisionMapping.jointOrder[0], .wrist)
        XCTAssertEqual(VisionMapping.jointOrder[4], .thumbTip)
        XCTAssertEqual(VisionMapping.jointOrder[8], .indexTip)
        XCTAssertEqual(VisionMapping.jointOrder[9], .middleMCP)
        XCTAssertEqual(VisionMapping.jointOrder[20], .littleTip)
        XCTAssertEqual(HandPose.fingertips.map { VisionMapping.jointOrder[$0] }, [.thumbTip, .indexTip, .middleTip, .ringTip, .littleTip])
    }
}
