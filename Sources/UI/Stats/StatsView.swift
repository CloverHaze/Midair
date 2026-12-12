import Charts
import SwiftUI

struct StatsView: View {
    @Environment(AppState.self) private var app
    @State private var clearing = false
    private var usage: UsageController { app.usage }

    var body: some View {
        let summary = usage.summary
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("Last 7 days").font(.title2.bold())
                    Spacer()
                    Button("Clear stats…", role: .destructive) { clearing = true }
                        .confirmationDialog("Clear all usage stats?", isPresented: $clearing) {
                            Button("Clear stats", role: .destructive) {
                                if usage.clear() { app.training.corrections.clear() }
                            }
                        }
                }
                metricRow(summary)
                if let error = usage.error { Text(error).foregroundStyle(.red) }
                if summary.total > 0 || summary.undos > 0 {
                    usageChart(summary)
                    if summary.averageLatency != nil { latencyChart(summary) }
                    if !summary.actionCounts.isEmpty { breakdown(summary) }
                } else {
                    ContentUnavailableView("No activity this week", systemImage: "chart.bar",
                                           description: Text("Actions you perform with Midair will appear here."))
                }
                accuracy
                CorrectionView()
            }
            .padding(24)
        }
        .onAppear { usage.reload() }
    }

    private func metricRow(_ summary: UsageSummary) -> some View {
        HStack(spacing: 12) {
            metric("Gestures fired", value: summary.total.formatted())
            metric("Likely misfires", value: summary.undos.formatted())
            metric("Average estimated latency", value: summary.averageLatency.map(ms) ?? "—")
        }
    }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }

    private func usageChart(_ summary: UsageSummary) -> some View {
        GroupBox("Daily activity") {
            Chart(summary.days) { day in
                BarMark(x: .value("Day", day.date, unit: .day), y: .value("Count", day.actions))
                    .foregroundStyle(by: .value("Activity", "Gestures"))
                    .position(by: .value("Activity", "Gestures"))
                BarMark(x: .value("Day", day.date, unit: .day), y: .value("Count", day.undos))
                    .foregroundStyle(by: .value("Activity", "Likely misfires"))
                    .position(by: .value("Activity", "Likely misfires"))
            }
            .chartForegroundStyleScale(["Gestures": Theme.cyan, "Likely misfires": Theme.gold])
            .chartXAxis { AxisMarks(values: .stride(by: .day)) { AxisValueLabel(format: .dateTime.weekday(.abbreviated)) } }
            .frame(height: 155)
            .padding(8)
        }
    }

    private func latencyChart(_ summary: UsageSummary) -> some View {
        GroupBox("Average estimated latency by day") {
            Chart(summary.days) { day in
                if let latency = day.averageLatency {
                    BarMark(x: .value("Day", day.date, unit: .day), y: .value("Milliseconds", latency))
                        .foregroundStyle(Theme.cyan)
                }
            }
            .chartYScale(domain: .automatic(includesZero: true))
            .chartXAxis { AxisMarks(values: summary.days.map(\.date)) { AxisValueLabel(format: .dateTime.weekday(.abbreviated)) } }
            .chartYAxisLabel("ms")
            .frame(height: 135)
            .padding(8)
        }
    }

    private func breakdown(_ summary: UsageSummary) -> some View {
        let gestures = summary.actionCounts.keys.sorted {
            let left = summary.actionCounts[$0, default: 0], right = summary.actionCounts[$1, default: 0]
            return left == right ? $0 < $1 : left > right
        }
        return GroupBox("By gesture") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(gestures, id: \.self) { gesture in
                    LabeledContent(gesture, value: summary.actionCounts[gesture, default: 0].formatted())
                }
            }
            .padding(8)
        }
    }

    private var accuracy: some View {
        GroupBox("Recognition accuracy") {
            VStack(alignment: .leading, spacing: 10) {
                if let report = app.training.result?.report {
                    HStack(spacing: 12) {
                        metric("Built-in rules", value: accuracyPercent(report.rules.accuracy))
                        metric("Personal model", value: accuracyPercent(report.personal.accuracy))
                    }
                    Chart {
                        BarMark(x: .value("Accuracy", report.rules.accuracy), y: .value("Model", "Built-in"))
                            .foregroundStyle(Theme.gold)
                        BarMark(x: .value("Accuracy", report.personal.accuracy), y: .value("Model", "Personal"))
                            .foregroundStyle(Theme.cyan)
                    }
                    .chartXScale(domain: 0.0...1.0)
                    .chartXAxis { AxisMarks(values: [0.0, 0.5, 1.0]) { AxisValueLabel(format: FloatingPointFormatStyle<Double>.Percent()) } }
                    .frame(height: 92)
                    Text("Compared using \(report.heldOutCount) samples from held-out training takes.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("View training report") { app.selection = .training }
                } else {
                    Text("Train a personal model to compare accuracy on held-out takes.")
                        .foregroundStyle(.secondary)
                    Button("Open Training") { app.selection = .training }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        }
    }

    private func accuracyPercent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(0))) }
    private func ms(_ value: Double) -> String { "\(Int(value.rounded())) ms" }
}
