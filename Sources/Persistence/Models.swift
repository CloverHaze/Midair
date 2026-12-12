import Foundation
import SwiftData

/// One recorded hand pose for personal training.
/// Holds landmark coordinates and chirality only. Never images.
@Model
final class TrainingSample {
    var id: UUID
    var label: String
    var chirality: String
    /// 21 points flattened as [x0, y0, x1, y1, ...] in user space (0...1, top-left origin).
    var points: [Float]
    var aspect: Float?

    var sessionID: UUID
    var createdAt: Date

    init(label: String, chirality: String, points: [Float], sessionID: UUID, createdAt: Date = .now) {
        self.id = UUID()
        self.label = label
        self.chirality = chirality
        self.points = points
        self.sessionID = sessionID
        self.createdAt = createdAt
    }
}

/// A user's remapping of a gesture to an action (encoded `GestureAction` JSON from Phase 7).
@Model
final class GestureMappingRecord {
    @Attribute(.unique) var gesture: String
    var actionJSON: Data
    var enabled: Bool

    init(gesture: String, actionJSON: Data, enabled: Bool = true) {
        self.gesture = gesture
        self.actionJSON = actionJSON
        self.enabled = enabled
    }
}

/// Local usage counters, one row per gesture firing or undo.
@Model
final class UsageEvent {
    var date: Date
    var gesture: String
    var kind: String          // "fired" | "undo"
    var latencyMilliseconds: Double

    init(date: Date = .now, gesture: String, kind: String, latencyMilliseconds: Double = 0) {
        self.date = date
        self.gesture = gesture
        self.kind = kind
        self.latencyMilliseconds = latencyMilliseconds
    }
}

/// A trained personal model and its evaluation.
@Model
final class ModelRecord {
    var version: Int
    var createdAt: Date
    var kind: String          // "logistic" | "knn" | "deep"
    var payload: Data         // model parameters (no images, no raw frames)
    var heldOutAccuracy: Double
    var rulesAccuracy: Double
    var isActive: Bool

    init(version: Int, kind: String, payload: Data, heldOutAccuracy: Double, rulesAccuracy: Double, isActive: Bool, createdAt: Date = .now) {
        self.version = version
        self.kind = kind
        self.payload = payload
        self.heldOutAccuracy = heldOutAccuracy
        self.rulesAccuracy = rulesAccuracy
        self.isActive = isActive
        self.createdAt = createdAt
    }
}

/// Frames leading up to a gesture the user undid within ~1 s. Offered as "none" samples in Stats.
@Model
final class MisfireCandidate {
    var id: UUID
    var gesture: String
    var createdAt: Date
    /// Flattened landmark frames, 42 floats each.
    var frames: [Float]
    var chirality: String

    init(gesture: String, frames: [Float], chirality: String, createdAt: Date = .now) {
        self.id = UUID()
        self.gesture = gesture
        self.frames = frames
        self.chirality = chirality
        self.createdAt = createdAt
    }
}

enum PersistenceController {
    @MainActor static let sharedContainer = makeContainer()
    static let schema = Schema([
        TrainingSample.self,
        GestureMappingRecord.self,
        UsageEvent.self,
        ModelRecord.self,
        MisfireCandidate.self,
    ])

    static var storeURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Midair", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("Midair.store")
    }

    static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        // CloudKit is explicitly off: nothing leaves the Mac.
        let config = inMemory
            ? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            : ModelConfiguration(schema: schema, url: storeURL, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: schema, configurations: config)
        } catch {
            Log.app.error("SwiftData store failed to open: \(error.localizedDescription, privacy: .public). Using in-memory store.")
            let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            // swiftlint:disable:next force_try
            return try! ModelContainer(for: schema, configurations: fallback)
        }
    }
}
