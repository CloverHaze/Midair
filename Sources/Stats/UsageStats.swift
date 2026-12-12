import Foundation
import SwiftData

struct UsageSample: Sendable {
    var date: Date
    var gesture: String
    var isUndo = false
    var latencyMilliseconds: Double = 0
}

struct UsageSummary {
    struct Day: Identifiable {
        let date: Date
        var actions = 0
        var undos = 0
        var latencySum = 0.0
        var latencyCount = 0
        var averageLatency: Double? { latencyCount > 0 ? latencySum / Double(latencyCount) : nil }
        var id: Date { date }
    }

    private(set) var days: [Day] = []
    private(set) var actionCounts: [String: Int] = [:]
    var total: Int { days.reduce(0) { $0 + $1.actions } }
    var undos: Int { days.reduce(0) { $0 + $1.undos } }
    var averageLatency: Double? {
        let count = days.reduce(0) { $0 + $1.latencyCount }
        guard count > 0 else { return nil }
        return days.reduce(0) { $0 + $1.latencySum } / Double(count)
    }

    init(samples: [UsageSample] = [], now: Date = .now, calendar: Calendar = .current) {
        days = Self.dates(through: now, calendar: calendar).map { Day(date: $0) }
        let indexByDay = Dictionary(uniqueKeysWithValues: days.indices.map { (days[$0].date, $0) })
        for sample in samples {
            guard sample.date <= now, let index = indexByDay[calendar.startOfDay(for: sample.date)] else { continue }
            if sample.isUndo {
                days[index].undos += 1
                continue
            }
            days[index].actions += 1
            actionCounts[sample.gesture, default: 0] += 1
            if sample.latencyMilliseconds.isFinite, sample.latencyMilliseconds > 0 {
                days[index].latencySum += sample.latencyMilliseconds
                days[index].latencyCount += 1
            }
        }
    }

    static func dates(through now: Date, calendar: Calendar = .current) -> [Date] {
        let today = calendar.startOfDay(for: now)
        return (-6...0).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }
}

@MainActor
struct UsageStore {
    let container: ModelContainer

    func save(_ samples: [UsageSample]) throws {
        guard !samples.isEmpty else { return }
        let context = ModelContext(container)
        for sample in samples {
            context.insert(UsageEvent(date: sample.date, gesture: sample.gesture,
                                      kind: sample.isUndo ? "undo" : "fired",
                                      latencyMilliseconds: sample.latencyMilliseconds))
        }
        try context.save()
    }

    func summary(now: Date = .now, calendar: Calendar = .current) throws -> UsageSummary {
        let start = UsageSummary.dates(through: now, calendar: calendar).first ?? now
        let recent = FetchDescriptor<UsageEvent>(predicate: #Predicate { $0.date >= start && $0.date <= now })
        let samples = try ModelContext(container).fetch(recent).compactMap { event -> UsageSample? in
            guard event.kind == "fired" || event.kind == "undo" else { return nil }
            return UsageSample(date: event.date, gesture: event.gesture, isUndo: event.kind == "undo",
                               latencyMilliseconds: event.latencyMilliseconds)
        }
        return UsageSummary(samples: samples, now: now, calendar: calendar)
    }

    func clear() throws {
        let context = ModelContext(container)
        try context.delete(model: UsageEvent.self)
        try context.save()
    }
}
