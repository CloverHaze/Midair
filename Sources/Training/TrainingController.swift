import Foundation
import Observation

@MainActor
@Observable
final class TrainingController {
    let recorder = SampleRecorder()
    let corrections = CorrectionTracker()
    private(set) var result: TrainingResult?
    private(set) var counts: [TrainingLabel: Int] = [:]
    private(set) var takes: [TrainingLabel: Int] = [:]
    private(set) var busy = false
    private(set) var progress: Double?
    var message: String?

    @ObservationIgnored private let store = TrainingStore(container: PersistenceController.sharedContainer)

    var canTrain: Bool { TrainingLabel.allCases.allSatisfy { takes[$0, default: 0] >= 2 } }

    func load() {
        do {
            try refresh()
            result = try store.load()
        } catch { message = error.localizedDescription }
    }

    func save(_ samples: [LandmarkSample]) {
        guard samples.count >= 12 else {
            message = "Too few clear frames. Keep your hand in view and try again."
            return
        }
        perform {
            try store.add(samples)
            try refresh()
            message = "Saved \(samples.count) landmark samples."
        }
    }

    func train(deep: Bool, settings: GestureSettings) async {
        guard !busy, !recorder.isRunning else { return }
        busy = true
        message = nil
        defer { busy = false; progress = nil }
        do {
            let samples = try store.samples()
            let trained = try await Task.detached {
                if deep {
                    return try DeepTrainer.train(samples, settings: settings) { [weak self] value in
                        Task { @MainActor in self?.progress = value }
                    }
                }
                return try ModelTrainer.train(samples, settings: settings)
            }.value
            try store.activate(trained)
            result = trained
            message = deep && trained.model.kind != .deep
                ? "The Swift model matched or beat deep training on the held-out takes."
                : "Your personal model is active."
        } catch { message = error.localizedDescription }
    }

    func reset(deleteSamples: Bool) {
        guard !busy, !recorder.isRunning else { return }
        perform {
            if deleteSamples {
                try store.deleteAll()
                corrections.clear()
                try refresh()
            } else { try store.activate(nil) }
            result = nil
            SettingsStore.shared.personalThresholds = nil
            message = deleteSamples ? "Training data deleted." : "Built-in recognition restored."
        }
    }

    func acceptCorrection() {
        guard let offer = corrections.offer, !busy else { return }
        perform {
            try store.add(offer.samples)
            try refresh()
            corrections.dismiss()
            message = "Added the correction to Rest / transition. Retrain to use it."
        }
    }

    func export() throws -> Data {
        try JSONEncoder().encode(TrainingArchive(samples: store.samples()))
    }

    func importArchive(_ data: Data) {
        guard !busy, !recorder.isRunning else { return }
        perform {
            let archive = try JSONDecoder().decode(TrainingArchive.self, from: data)
            guard archive.version == 1,
                  Dictionary(grouping: archive.samples, by: \.sessionID).values.allSatisfy({ Set($0.map(\.label)).count == 1 })
            else { throw TrainingError.invalidSamples }
            try store.add(archive.samples)
            try refresh()
            message = "Training data imported. Retrain to use it."
        }
    }

    private func refresh() throws {
        let byLabel = Dictionary(grouping: try store.samples(), by: \.label)
        counts = byLabel.mapValues(\.count)
        takes = byLabel.mapValues {
            Dictionary(grouping: $0, by: \.sessionID).values.filter { $0.count >= 8 }.count
        }
    }

    private func perform(_ work: () throws -> Void) {
        do { try work() }
        catch { message = error.localizedDescription }
    }
}
