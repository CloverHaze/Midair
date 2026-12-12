import XCTest
@testable import Midair

final class RuleClassifierTests: XCTestCase {
    private let cases: [(String, HandParams, GestureKind)] = [
        ("open", .open, .point),
        ("pinch", .pinch, .pinch),
        ("fist", .fist, .fist),
        ("peace", .peace, .peace),
        ("thumbs up", .thumbsUp, .thumbsUp),
        ("thumb left", .thumbLeft, .thumbLeft),
        ("thumb right", .thumbRight, .thumbRight),
    ]

    /// Every pose wins, clearly, across rotations, sizes, aspect ratios, positions and hands.
    func testEachPoseWinsAcrossVariations() throws {
        for (name, base, expected) in cases {
            for rotation: Float in [-0.25, 0, 0.25] {
                for size: Float in [0.12, 0.2, 0.32] {
                    for aspect: Float in [4.0 / 3.0, 16.0 / 9.0] {
                        for left in [false, true] {
                            var p = base
                            p.rotation += rotation
                            p.size = size
                            p.aspect = aspect
                            p.wrist = SIMD2(0.45 + rotation * 0.2, 0.7)
                            // A true mirror image: flip the geometry and the rotation.
                            if left { p.mirrored.toggle(); p.rotation = -p.rotation; p.chirality = .left }
                            let f = try XCTUnwrap(FeatureExtractor.extract(SyntheticHand.frame(p)))
                            let s = RuleClassifier.scores(f)
                            let label = "\(name) rot \(rotation) size \(size) aspect \(aspect) left \(left)"
                            // Thumb poses flip direction when mirrored; that's the other thumb gesture.
                            let want = left ? mirroredKind(expected) : expected
                            XCTAssertEqual(s.best.kind, want, label)
                            XCTAssertGreaterThanOrEqual(s[want], 0.7, label)
                            let runnerUp = GestureKind.allCases.filter { $0 != want }.map { s[$0] }.max() ?? 0
                            XCTAssertLessThan(runnerUp, 0.45, "\(label): \(want) must win clearly")
                        }
                    }
                }
            }
        }
    }

    private func mirroredKind(_ k: GestureKind) -> GestureKind {
        switch k {
        case .thumbLeft: .thumbRight
        case .thumbRight: .thumbLeft
        default: k
        }
    }

    /// Misfire guard: a relaxed, half-curled hand is not a fist (it must not start scrolling).
    func testHalfCurledHandIsNothingInParticular() throws {
        var p = HandParams.open
        p.curls = [0.5, 0.5, 0.5, 0.5]
        p.thumb = .tucked
        let s = RuleClassifier.scores(try XCTUnwrap(FeatureExtractor.extract(SyntheticHand.frame(p))))
        XCTAssertLessThan(s[.fist], 0.7)
        XCTAssertLessThan(s[.point], 0.7)
        XCTAssertLessThan(s[.pinch], 0.7)
    }

    func testThumbDiagonalIsNeitherUpNorSideways() throws {
        let p = HandParams.thumb(pointing: -.pi * 3 / 4) // up-left, 45° from both
        let s = RuleClassifier.scores(try XCTUnwrap(FeatureExtractor.extract(SyntheticHand.frame(p))))
        XCTAssertLessThan(s[.thumbsUp], 0.7)
        XCTAssertLessThan(s[.thumbLeft], 0.7)
    }

    func testScoresAreClampedAndNoneIsComplement() throws {
        let s = RuleClassifier.scores(try XCTUnwrap(FeatureExtractor.extract(SyntheticHand.frame(.fist))))
        for k in GestureKind.allCases { XCTAssert((0...1).contains(s[k])) }
        XCTAssertEqual(s.none, 1 - s.best.score, accuracy: 1e-6)
    }
}
