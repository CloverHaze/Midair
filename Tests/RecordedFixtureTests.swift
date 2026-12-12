import XCTest
@testable import Midair

/// Runs real recordings from Tests/Fixtures/<label>/*.json (made with Debug → Fixture recorder).
/// Pose folders must classify as that pose for most frames; `near_miss` must trigger nothing.
final class RecordedFixtureTests: XCTestCase {
    private static let labels: [String: GestureKind] = [
        "open": .point, "pinch": .pinch, "fist": .fist, "thumb_left": .thumbLeft,
        "thumb_right": .thumbRight, "thumbs_up": .thumbsUp, "peace": .peace,
    ]

    private var fixturesDirectory: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures")
    }

    private func files(in label: String) -> [URL] {
        let dir = fixturesDirectory.appendingPathComponent(label)
        return ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
    }

    func testRecordedPosesClassify() throws {
        var checked = 0
        for (label, kind) in Self.labels {
            for url in files(in: label) {
                let frames = try FixtureRecorder.decode(Data(contentsOf: url))
                let best = frames.compactMap(FeatureExtractor.extract).map { RuleClassifier.scores($0).best.kind }
                guard !best.isEmpty else { continue }
                let share = Double(best.filter { $0 == kind }.count) / Double(best.count)
                XCTAssertGreaterThanOrEqual(share, 0.6, "\(label)/\(url.lastPathComponent): only \(Int(share * 100))% \(kind)")
                checked += 1
            }
        }
        if checked == 0 { throw XCTSkip("No recorded pose fixtures yet (Debug → Fixture recorder, then copy into Tests/Fixtures).") }
    }

    func testNearMissesTriggerNothing() throws {
        let urls = files(in: "near_miss")
        if urls.isEmpty { throw XCTSkip("No near_miss fixtures yet.") }
        for url in urls {
            var run = GestureRun()
            run.feed(try FixtureRecorder.decode(Data(contentsOf: url)).map { ($0.timestamp, Optional($0)) })
            XCTAssertTrue(run.kinds.isEmpty, "\(url.lastPathComponent): \(run.kinds)")
        }
    }
}
