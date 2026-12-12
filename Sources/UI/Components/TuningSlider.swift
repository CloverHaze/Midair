import SwiftUI

/// Uses a view-state binding so SwiftUI's control reads never touch main-actor settings.
struct TuningSlider: View {
    var title: String
    var value: Double
    var range: ClosedRange<Double>
    var step: Double
    var unit: String
    var apply: (Double) -> Void
    @State private var selection: Double

    init(_ title: String, value: Double, in range: ClosedRange<Double>, step: Double,
         unit: String = "", apply: @escaping (Double) -> Void) {
        self.title = title
        self.value = value
        self.range = range
        self.step = step
        self.unit = unit
        self.apply = apply
        _selection = State(initialValue: value)
    }

    var body: some View {
        let readout = value.formatted(.number.precision(.fractionLength(0...2))) + unit
        HStack(spacing: 10) {
            Slider(value: $selection, in: range, step: step) { Text(title) }
                .accessibilityValue(readout)
            Text(readout).monospacedDigit().foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .onChange(of: value) { _, updated in selection = updated }
        .onChange(of: selection) { _, updated in
            if updated != value { apply(updated) }
        }
    }
}
