import SwiftUI

struct MenuBarContent: View {
    @Environment(AppState.self) private var appState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Toggle("Tracking", isOn: Binding(
            get: { appState.trackingEnabled },
            set: { appState.setTracking($0) }
        ))
        .keyboardShortcut("t")

        Text("Gesture: \(appState.currentGesture)")
        Text(appState.statusLine)
        if let error = appState.trackingError {
            Text(error)
        }

        Divider()

        Button("Open Midair") { show(.home) }
            .keyboardShortcut("o")
        Button("Calibrate…") { show(.calibration) }

        Divider()

        Button("Quit Midair") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func show(_ item: SidebarItem) {
        appState.selection = item
        openWindow(id: WindowID.main)
        NSApp.activate()
    }
}
