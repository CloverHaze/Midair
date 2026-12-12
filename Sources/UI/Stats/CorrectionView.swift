import SwiftUI

struct CorrectionView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        let tracker = app.training.corrections
        GroupBox("Gesture corrections") {
            VStack(alignment: .leading, spacing: 8) {
                ModelToggle(value: tracker.enabled, apply: { on in
                    tracker.setEnabled(on)
                    return tracker.enabled
                }) { Text("Look for ⌘Z after gestures") }
                Text("Midair counts an undo within one second of a gesture. You can choose to save nearby hand landmarks as Rest / transition samples.")
                    .foregroundStyle(.secondary)
                if tracker.permissionMissing {
                    Text("Allow Midair in System Settings → Privacy & Security → Input Monitoring, then try again.")
                        .foregroundStyle(.secondary)
                }
                if let offer = tracker.offer {
                    Text("Recent undo after \(offer.gesture.lowercased())")
                    HStack {
                        Button("Add as rest samples") { app.training.acceptCorrection() }
                            .disabled(app.training.busy)
                        Button("Dismiss") { tracker.dismiss() }
                    }
                }
                if let message = app.training.message { Text(message).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        }
    }
}
