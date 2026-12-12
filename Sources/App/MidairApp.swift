import SwiftUI
import SwiftData

@main
struct MidairApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState.shared
    @State private var settings = SettingsStore.shared
    @State private var permissions = PermissionsCenter.shared
    private let container = PersistenceController.sharedContainer

    var body: some Scene {
        Window("Midair", id: WindowID.main) {
            RootView()
                .environment(appState)
                .environment(settings)
                .environment(permissions)
                .modelContainer(container)
                .frame(minWidth: 820, minHeight: 560)
                .preferredColorScheme(settings.appearance.colorScheme)
        }
        .defaultSize(width: 1040, height: 700)
        .commands { AppCommands(appState: appState) }

        Window("Welcome to Midair", id: WindowID.onboarding) {
            OnboardingView()
                .environment(appState)
                .environment(settings)
                .environment(permissions)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)

        MenuBarExtra {
            MenuBarContent()
                .environment(appState)
                .environment(settings)
        } label: {
            Image(systemName: appState.trackingEnabled ? "hand.raised.fill" : "hand.raised")
                .accessibilityLabel(appState.trackingEnabled ? "Midair, tracking on" : "Midair, tracking off")
        }
        .menuBarExtraStyle(.menu)
    }
}

enum RuntimeEnvironment {
    /// True when the app is hosting unit tests: skip onboarding and other UI side effects.
    static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
}

enum WindowID {
    static let main = "main"
    static let onboarding = "onboarding"
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            ActivationPolicy.apply(hideDockIcon: SettingsStore.shared.hideDockIcon)
            AppearanceController.apply(SettingsStore.shared.appearance)
            if !RuntimeEnvironment.isRunningTests { AppState.shared.training.load() }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false // the menu bar item keeps running
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            AppState.shared.shutdown()
        }
    }
}
