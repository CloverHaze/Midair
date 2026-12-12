import SwiftUI

struct AppCommands: Commands {
    let appState: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { show(.settings) }
                .keyboardShortcut(",")
        }
        CommandGroup(replacing: .newItem) {}
        CommandMenu("Tracking") {
            Button(appState.trackingEnabled ? "Turn Tracking Off" : "Turn Tracking On") {
                appState.toggleTracking()
            }
            .keyboardShortcut("t")
            Divider()
            Button("Calibrate…") { show(.calibration) }
            Button("Start Tutorial") { show(.tutorial) }
        }
    }

    @MainActor private func show(_ item: SidebarItem) {
        appState.selection = item
        openWindow(id: WindowID.main)
        NSApp.activate()
    }
}
