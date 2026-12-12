import SwiftUI

/// SwiftUI may evaluate a control binding off the main actor. Bind the switch to view
/// state and synchronize the main-actor model through SwiftUI's change handlers.
struct ModelToggle<Label: View>: View {
    private let value: Bool
    private let apply: (Bool) -> Bool
    private let label: Label
    @State private var selection: Bool

    init(value: Bool, apply: @escaping (Bool) -> Bool, @ViewBuilder label: () -> Label) {
        self.value = value
        self.apply = apply
        self.label = label()
        _selection = State(initialValue: value)
    }

    var body: some View {
        Toggle(isOn: $selection) { label }
            .onChange(of: value) { _, updated in selection = updated }
            .onChange(of: selection) { _, requested in
                guard requested != value else { return }
                selection = apply(requested)
            }
    }
}
