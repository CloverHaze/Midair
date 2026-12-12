import SwiftData
import XCTest
@testable import Midair

final class UsageStatsTests: XCTestCase {
    @MainActor
    func testDailyStatsExcludeOldRowsAndClearOnlyUsage() throws {
        let container = PersistenceController.makeContainer(inMemory: true)
        let store = UsageStore(container: container)
        let now = Date(timeIntervalSince1970: 1_790_123_456)
        let calendar = Calendar(identifier: .gregorian)
        let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: now))
        let earlier = try XCTUnwrap(calendar.date(byAdding: .day, value: -7, to: now))
        try store.save([
            UsageSample(date: now, gesture: "Click", latencyMilliseconds: 45),
            UsageSample(date: yesterday, gesture: "Drag", latencyMilliseconds: 55),
            UsageSample(date: now, gesture: "Dictation"),
            UsageSample(date: now, gesture: "Drag", isUndo: true, latencyMilliseconds: 99),
            UsageSample(date: earlier, gesture: "Scroll", latencyMilliseconds: 120)
        ])
        let report = try store.summary(now: now, calendar: calendar)
        XCTAssertEqual(report.days.count, 7)
        XCTAssertEqual(report.total, 3)
        XCTAssertEqual(report.days.last?.actions, 2)
        XCTAssertEqual(report.undos, 1)
        XCTAssertEqual(report.averageLatency, 50)
        XCTAssertEqual(report.actionCounts, ["Click": 1, "Drag": 1, "Dictation": 1])

        let context = ModelContext(container)
        context.insert(TrainingSample(label: "point", chirality: "right",
                                      points: Array(repeating: 0.4, count: 42), sessionID: UUID()))
        try context.save()
        try store.clear()
        XCTAssertEqual(try store.summary(now: now, calendar: calendar).total, 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<UsageEvent>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<TrainingSample>()), 1)
    }
}
