import Foundation
import SwiftData

enum TrainingLabel: String, CaseIterable, Codable, Sendable, Identifiable {
    case point, pinch, fist, thumbLeft, thumbRight, thumbsUp, peace, none

    var id: String { rawValue }
    var gesture: GestureKind? { GestureKind(rawValue: rawValue) }
    var title: String { gesture?.title ?? "Rest / transition" }
    var index: Int { gesture?.index ?? GestureKind.allCases.count }

    static func classify(_ scores: GestureScores) -> Self {
        let best = scores.best
        return best.score >= 0.7 ? Self(rawValue: best.kind.rawValue) ?? .none : .none
    }
}

struct LandmarkSample: Codable, Sendable, Equatable {
    var label: TrainingLabel
    var points: [Float]
    var chirality: Chirality
    var aspect: Float
    var sessionID: UUID

    init(frame: HandFrame, label: TrainingLabel, sessionID: UUID) {
        self.label = label
        points = frame.points.flatMap { [$0.x, $0.y] }
        chirality = frame.chirality
        aspect = frame.aspect
        self.sessionID = sessionID
    }

    var frame: HandFrame? {
        guard points.count == 42, points.allSatisfy({ (0...1).contains($0) }),
              (0.1...10).contains(aspect) else { return nil }
        let joints = stride(from: 0, to: 42, by: 2).map { SIMD2(points[$0], points[$0 + 1]) }
        return HandFrame(points: joints, chirality: chirality, confidence: 1, timestamp: 0, aspect: aspect)
    }

    var features: HandFeatures? { frame.flatMap(FeatureExtractor.extract) }
}

struct TrainingArchive: Codable {
    var version = 1
    var samples: [LandmarkSample]
}

enum TrainingError: LocalizedError {
    case invalidSamples, insufficientTakes

    var errorDescription: String? {
        switch self {
        case .invalidSamples: "The file contains unsupported or invalid landmark samples."
        case .insufficientTakes: "Record at least two usable takes for each pose, including Rest / transition."
        }
    }
}

@MainActor
struct TrainingStore {
    let container: ModelContainer

    func samples() throws -> [LandmarkSample] {
        try ModelContext(container).fetch(FetchDescriptor<TrainingSample>()).compactMap { row in
            guard let label = TrainingLabel(rawValue: row.label),
                  let chirality = Chirality(rawValue: row.chirality), row.points.count == 42 else { return nil }
            let points = stride(from: 0, to: 42, by: 2).map { SIMD2(row.points[$0], row.points[$0 + 1]) }
            let frame = HandFrame(points: points, chirality: chirality, confidence: 1,
                                  timestamp: 0, aspect: row.aspect ?? HandFrame.defaultAspect)
            let sample = LandmarkSample(frame: frame, label: label, sessionID: row.sessionID)
            return sample.features == nil ? nil : sample
        }
    }

    func add(_ samples: [LandmarkSample]) throws {
        guard samples.allSatisfy({ $0.features != nil }) else { throw TrainingError.invalidSamples }
        let context = ModelContext(container)
        let existing = Set(try context.fetch(FetchDescriptor<TrainingSample>()).map(\.sessionID))
        for sample in samples where !existing.contains(sample.sessionID) {
            let row = TrainingSample(label: sample.label.rawValue, chirality: sample.chirality.rawValue,
                                     points: sample.points, sessionID: sample.sessionID)
            row.aspect = sample.aspect
            context.insert(row)
        }
        try context.save()
    }

    func load() throws -> TrainingResult? {
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<ModelRecord>(predicate: #Predicate { $0.isActive })
        guard let record = try context.fetch(descriptor).max(by: { $0.version < $1.version }) else { return nil }
        return try JSONDecoder().decode(TrainingResult.self, from: record.payload)
    }

    func activate(_ result: TrainingResult?) throws {
        let context = ModelContext(container)
        let records = try context.fetch(FetchDescriptor<ModelRecord>())
        records.forEach { $0.isActive = false }
        if let result {
            let version = (records.map(\.version).max() ?? 0) + 1
            let payload = try JSONEncoder().encode(result)
            context.insert(ModelRecord(version: version, kind: result.model.kind.rawValue, payload: payload,
                                       heldOutAccuracy: result.report.personal.accuracy,
                                       rulesAccuracy: result.report.rules.accuracy, isActive: true))
        }
        try context.save()
    }

    func deleteAll() throws {
        let context = ModelContext(container)
        for sample in try context.fetch(FetchDescriptor<TrainingSample>()) { context.delete(sample) }
        for model in try context.fetch(FetchDescriptor<ModelRecord>()) { context.delete(model) }
        for candidate in try context.fetch(FetchDescriptor<MisfireCandidate>()) { context.delete(candidate) }
        try context.save()
    }
}
