import SwiftData
import XCTest
@testable import Midair

final class PersonalClassifierTests: XCTestCase {
    private func samples(frames: Int = 24) -> [LandmarkSample] {
        let poses: [HandParams] = [.open, .pinch, .fist, .thumbLeft, .thumbRight, .thumbsUp, .peace,
                                   HandParams(curls: [0.5, 0.5, 0.5, 0.5])]
        return zip(TrainingLabel.allCases, poses).flatMap { label, pose in
            (0..<2).flatMap { take in
                let session = UUID()
                return (0..<frames).map { index in
                    var varied = pose
                    varied.rotation += Float(index % 8 - 4) * 0.014 + Float(take) * 0.08
                    varied.wrist.x += Float(index % 7 - 3) * 0.008
                    varied.size += Float(index % 5 - 2) * 0.007
                    return LandmarkSample(frame: SyntheticHand.frame(varied), label: label, sessionID: session)
                }
            }
        }
    }

    func testDefaultTrainerAndSessionHoldout() throws {
        let framesPerTake = 125
        let samples = samples(frames: framesPerTake)
        let (fit, test) = try ModelTrainer.split(samples)
        XCTAssertTrue(Set(fit.map(\.sample.sessionID)).isDisjoint(with: test.map(\.sample.sessionID)))
        XCTAssertEqual(test.count, framesPerTake * TrainingLabel.allCases.count)
        XCTAssertThrowsError(try ModelTrainer.split(fit.map(\.sample)))
        let result = try ModelTrainer.train(samples, settings: .init())
        XCTAssertEqual(result.model.kind, .logistic)
        XCTAssertGreaterThan(result.report.personal.accuracy, 0.85)
        XCTAssertGreaterThan(result.suggestion.pinchExit, result.suggestion.pinchEnter)
        XCTAssertGreaterThan(result.suggestion.fistEnter, result.suggestion.fistExit)
        let encoded = try JSONEncoder().encode(result)
        XCTAssertEqual(try JSONDecoder().decode(TrainingResult.self, from: encoded), result)
    }

    func testSmallDataUsesNearestNeighbors() throws {
        let result = try ModelTrainer.train(samples(frames: 9), settings: .init())
        XCTAssertEqual(result.model.kind, .knn)
        XCTAssertGreaterThan(result.report.personal.accuracy, 0.85)
    }

    func testBlenderFallbackAndWeakGeometryGate() {
        var rules = GestureScores()
        rules[.fist] = 0.9
        let uncertain = Array(repeating: Float(0.125), count: 8)
        XCTAssertEqual(ClassifierBlender.blend(rules: rules, probabilities: uncertain, influence: 1), rules)
        var prediction = Array(repeating: Float(0), count: 8)
        prediction[TrainingLabel.thumbLeft.index] = 1
        XCTAssertEqual(ClassifierBlender.blend(rules: rules, probabilities: prediction, influence: 0), rules)
        XCTAssertEqual(ClassifierBlender.blend(rules: rules, probabilities: prediction, influence: 1)[.thumbLeft], 0)
        prediction[TrainingLabel.thumbLeft.index] = 0
        prediction[TrainingLabel.none.index] = 1
        XCTAssertFalse(ClassifierBlender.permitsPinchStart(probabilities: prediction, influence: 1))
        XCTAssertTrue(ClassifierBlender.permitsPinchStart(probabilities: prediction, influence: 0))
    }

    @MainActor
    func testLandmarkStoreSchemaAndArchiveContainNoImageFields() throws {
        let container = PersistenceController.makeContainer(inMemory: true)
        let store = TrainingStore(container: container)
        let sample = try XCTUnwrap(samples().first)
        try store.add([sample])
        try store.add([sample])
        XCTAssertEqual(try store.samples(), [sample])
        let schema = try XCTUnwrap(container.schema.entities.first { $0.name == "TrainingSample" })
        XCTAssertEqual(Set(schema.properties.map(\.name)),
                       ["id", "label", "chirality", "points", "aspect", "sessionID", "createdAt"])
        let data = try JSONEncoder().encode(TrainingArchive(samples: [sample]))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let rows = try XCTUnwrap(object["samples"] as? [[String: Any]])
        XCTAssertEqual(Set(try XCTUnwrap(rows.first).keys), ["points", "chirality", "aspect", "label", "sessionID"])
        let model = try ModelTrainer.train(samples(), settings: .init())
        try store.activate(model)
        try store.activate(model)
        XCTAssertEqual(try store.load(), model)
        let records = try ModelContext(container).fetch(FetchDescriptor<ModelRecord>())
        XCTAssertEqual(records.map(\.version).sorted(), [1, 2])
        XCTAssertEqual(records.filter(\.isActive).map(\.version), [2])
        try store.activate(nil)
        XCTAssertNil(try store.load())
        XCTAssertEqual(try store.samples(), [sample])
        try store.deleteAll()
        XCTAssertTrue(try store.samples().isEmpty)
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<ModelRecord>()), 0)
    }

    func testDeepTrainingComparesAgainstSameHeldOutTakes() throws {
        let samples = samples()
        let baseline = try ModelTrainer.train(samples, settings: .init())
        var finalProgress = 0.0
        let result = try DeepTrainer.train(samples, settings: .init()) { finalProgress = $0 }
        XCTAssertEqual(finalProgress, 1)
        XCTAssertEqual(result.report.rules, baseline.report.rules)
        XCTAssertEqual(result.report.heldOutCount, baseline.report.heldOutCount)
        XCTAssertGreaterThanOrEqual(result.report.personal.accuracy, baseline.report.personal.accuracy)
    }
}
