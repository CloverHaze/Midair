import SwiftUI

enum SidebarItem: String, CaseIterable, Identifiable, Hashable {
    case home, gestures, training, calibration, tutorial, stats, settings, debug
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Home"
        case .gestures: "Gestures"
        case .training: "Training"
        case .calibration: "Calibration"
        case .tutorial: "Tutorial"
        case .stats: "Stats"
        case .settings: "Settings"
        case .debug: "Debug"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .gestures: "hand.point.up.left"
        case .training: "brain"
        case .calibration: "scope"
        case .tutorial: "graduationcap"
        case .stats: "chart.bar.xaxis"
        case .settings: "gearshape"
        case .debug: "ladybug"
        }
    }
}

struct RootView: View {
    @Environment(AppState.self) private var appState
    @Environment(SettingsStore.self) private var settings
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var columns: NavigationSplitViewVisibility = .automatic

    private var items: [SidebarItem] {
        SidebarItem.allCases.filter { $0 != .debug || settings.showDebug }
    }

    var body: some View {
        @Bindable var appState = appState
        NavigationSplitView(columnVisibility: $columns) {
            List(items, selection: $appState.selection) { item in
                Label(item.title, systemImage: item.symbol)
                    .tag(item)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
            .safeAreaInset(edge: .bottom) { TrackingFooter() }
        } detail: {
            detail(for: appState.selection ?? .home)
                .navigationTitle((appState.selection ?? .home).title)
        }
        .task {
            // First run: show the welcome window instead of the main window.
            guard !settings.hasCompletedOnboarding, !RuntimeEnvironment.isRunningTests else { return }
            openWindow(id: WindowID.onboarding)
            dismissWindow(id: WindowID.main)
        }
        .onChange(of: appState.selection, initial: true) { _, new in
            columns = new == .tutorial ? .detailOnly : .automatic
            // ⌥-click Settings reveals the Debug section.
            if new == .settings, NSEvent.modifierFlags.contains(.option) {
                settings.showDebug = true
            }
        }
    }

    @ViewBuilder
    private func detail(for item: SidebarItem) -> some View {
        switch item {
        case .home: HomeView()
        case .settings: SettingsView()
        case .gestures: GesturesView()
        case .training: TrainingView()
        case .calibration: CalibrationView()
        case .tutorial: TutorialView { appState.selection = .home }
        case .stats: StatsView()
        case .debug: DebugView()
        }
    }
}

/// Always-visible tracking state at the bottom of the sidebar (principle 4: off means off).
private struct TrackingFooter: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(appState.trackingEnabled ? Theme.gold : Color.secondary.opacity(0.5))
                .frame(width: 8, height: 8)
            Text(appState.trackingEnabled ? "Tracking on" : "Tracking off")
                .font(.callout)
            Spacer()
            Text("⌘T").font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(appState.trackingEnabled ? "Tracking is on" : "Tracking is off")
    }
}
