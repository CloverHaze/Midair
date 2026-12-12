import XCTest
import SwiftData
@testable import Midair

final class SmokeTests: XCTestCase {
    func testHandPosePresetsHave21Points() {
        for pose in [HandPose.open, .pinch, .fist, .thumbSideways, .thumbsUp, .peace] {
            XCTAssertEqual(pose.points.count, 21)
            for p in pose.points {
                XCTAssert((0...1).contains(p.x) && (0...1).contains(p.y), "illustration points stay in the unit square")
            }
        }
    }

    func testBonesReferenceValidLandmarks() {
        for (a, b) in HandPose.bones {
            XCTAssert((0..<21).contains(a) && (0..<21).contains(b))
        }
    }

    @MainActor
    func testInMemoryStoreAcceptsLandmarkSample() throws {
        let container = PersistenceController.makeContainer(inMemory: true)
        let ctx = ModelContext(container)
        ctx.insert(TrainingSample(label: "pinch", chirality: "right", points: Array(repeating: 0.5, count: 42), sessionID: UUID()))
        try ctx.save()
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<TrainingSample>()), 1)
    }

    @MainActor
    func testSettingsDefaults() {
        let defaults = UserDefaults(suiteName: "MidairTests-\(UUID().uuidString)")!
        let s = SettingsStore(defaults: defaults)
        XCTAssertFalse(s.hideDockIcon, "Dock icon is shown by default")
        XCTAssertTrue(s.showRing)
        XCTAssertEqual(s.appearance, .system)
    }
}
