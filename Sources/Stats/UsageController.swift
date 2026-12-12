import Foundation
import Observation

@MainActor
@Observable
final class UsageController {
    private(set) var summary = UsageSummary()
    private(set) var error: String?
    @ObservationIgnored private let store = UsageStore(container: PersistenceController.sharedContainer)
    @ObservationIgnored private var pending: [UsageSample] = []

    func record(_ gesture: String, latency: Double = 0, undo: Bool = false) {
        pending.append(UsageSample(date: .now, gesture: gesture, isUndo: undo, latencyMilliseconds: latency))
    }

    func flush() {
        guard !pending.isEmpty else { return }
        do {
            try store.save(pending)
            pending.removeAll(keepingCapacity: true)
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    func reload() {
        flush()
        do { summary = try store.summary() }
        catch { self.error = error.localizedDescription }
    }

    @discardableResult
    func clear() -> Bool {
        do {
            try store.clear()
            pending = []
            summary = UsageSummary()
            error = nil
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
}
