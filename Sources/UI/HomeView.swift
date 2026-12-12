import SwiftUI

struct HomeView: View {
    @Environment(AppState.self) private var appState
    @Environment(SettingsStore.self) private var settings
    @Environment(PermissionsCenter.self) private var permissions

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let error = appState.trackingError { errorBanner(error) }
                if !permissions.requiredGranted { permissionBanner }
                trackingCard
                HStack(spacing: 12) {
                    MetricTile(title: "Detection", value: appState.trackingEnabled ? String(format: "%.0f fps", appState.detectionFPS) : "—")
                    MetricTile(title: "Vision", value: appState.trackingEnabled ? String(format: "%.1f ms", appState.visionMilliseconds) : "—")
                    MetricTile(title: "Hand → cursor", value: appState.trackingEnabled ? String(format: "~%.0f ms", appState.estimatedLatencyMilliseconds) : "—")
                }
                quickActions
            }
            .padding(24)
        }
    }

    private var trackingCard: some View {
        HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Tracking").font(.title2.weight(.semibold))
                ModelToggle(value: appState.trackingEnabled, apply: { on in
                    appState.setTracking(on)
                    return appState.trackingEnabled
                }) {
                    Text(appState.trackingEnabled ? "On" : "Off")
                        .font(.title3)
                }
                .toggleStyle(.switch)
                .controlSize(.large)
                .tint(Theme.gold)
                .accessibilityLabel("Tracking")
                .accessibilityHint("Turns hand tracking on or off. Shortcut: Command T.")

                HStack(spacing: 8) {
                    GestureChip(text: appState.currentGesture, active: appState.handDetected)
                    Text(handStatus)
                        .font(.callout).foregroundStyle(.secondary)
                }
                if let camera = appState.cameraName {
                    Label(camera, systemImage: "camera").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Group {
                if appState.trackingEnabled {
                    LivePreview(session: appState.previewSession, hand: appState.latestHand,
                                imageSize: appState.imageSize, showImage: settings.showPreview)
                        .overlay {
                            if appState.phase == .starting { ProgressView().controlSize(.small) }
                        }
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.85))
                        LandmarkHandView(poses: [.open, .pinch, .open, .fist])
                            .padding(20)
                            .opacity(0.8)
                    }
                    .accessibilityLabel("Tracking is off")
                }
            }
            .frame(width: 320, height: 240)
        }
        .padding(20)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
    }

    private var handStatus: String {
        switch appState.phase {
        case .off: "Tracking off"
        case .starting: "Starting camera…"
        case .running: appState.handDetected ? "Hand detected" : "No hand in view"
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "video.slash.fill").foregroundStyle(.red)
            Text(message)
            Spacer()
            if permissions.state(.camera) != .granted {
                Button("Open Camera Settings") { permissions.openSettings(.camera) }
            } else {
                Button("Retry camera") { appState.setTracking(true) }
            }
            Button("Dismiss") { appState.dismissError() }
        }
        .padding(14)
        .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    private var permissionBanner: some View {
        let missing = PermissionKind.allCases.filter { $0.isRequired && permissions.state($0) != .granted }
        return HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.gold)
            Text("Midair still needs \(missing.map(\.title).joined(separator: " and ")) permission to work.")
            Spacer()
            Button("Fix in Settings") { appState.selection = .settings }
        }
        .padding(14)
        .background(Theme.gold.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    private var quickActions: some View {
        HStack(spacing: 12) {
            Button { appState.selection = .calibration } label: { Label("Calibrate", systemImage: "scope") }
            Button { appState.selection = .tutorial } label: { Label("Start tutorial", systemImage: "graduationcap") }
            Button { appState.selection = .training } label: { Label("Train my hand", systemImage: "brain") }
        }
        .controlSize(.large)
    }
}

struct MetricTile: View {
    var title: String
    var value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.monospacedDigit().weight(.medium))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

struct GestureChip: View {
    var text: String
    var active: Bool

    var body: some View {
        Text(text)
            .font(.callout.weight(.medium))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(active ? Theme.cyan.opacity(0.25) : Color.secondary.opacity(0.15)))
            .overlay(Capsule().stroke(active ? Theme.cyan : .clear, lineWidth: 1))
            .accessibilityLabel("Current gesture: \(text)")
    }
}
