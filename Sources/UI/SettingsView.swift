import SwiftUI
import AVFoundation
import ServiceManagement

struct SettingsView: View {
    @Environment(SettingsStore.self) private var settings
    @State private var cameras: [CameraDevices.Info] = []
    @Environment(\.openWindow) private var openWindow
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var launchError: String?

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("General") {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in setLaunchAtLogin(on) }
                if let launchError {
                    Text(launchError).font(.caption).foregroundStyle(.red)
                }
                Toggle("Hide Dock icon (menu bar only)", isOn: $settings.hideDockIcon)
                Toggle("Show ring overlay", isOn: $settings.showRing)
                Toggle("Show camera preview on Home", isOn: $settings.showPreview)
                Picker("Tracking hand", selection: $settings.trackingHand) {
                    ForEach(TrackingHand.allCases) { Text($0.title).tag($0) }
                }
                Picker("Appearance", selection: $settings.appearance) {
                    ForEach(AppearancePreference.allCases) { Text($0.title).tag($0) }
                }
            }

            Section("Camera") {
                Picker("Camera", selection: $settings.cameraDeviceID) {
                    Text("Automatic (built-in)").tag("")
                    ForEach(cameras) { Text($0.name).tag($0.id) }
                    if !settings.cameraDeviceID.isEmpty, !cameras.contains(where: { $0.id == settings.cameraDeviceID }) {
                        Text("Disconnected camera").tag(settings.cameraDeviceID)
                    }
                }
                Picker("Quality", selection: $settings.captureQuality) {
                    ForEach(CaptureQuality.allCases) { Text($0.title).tag($0) }
                }
                .disabled(settings.lightweightMode)
                Text("Standard is lighter on the CPU. High tracks small or distant hands better.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .onAppear { cameras = CameraDevices.available() }
            .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasConnectedNotification)
                .receive(on: DispatchQueue.main)) { _ in cameras = CameraDevices.available() }
            .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasDisconnectedNotification)
                .receive(on: DispatchQueue.main)) { _ in cameras = CameraDevices.available() }

            Section("Performance") {
                Toggle("Lightweight mode", isOn: $settings.lightweightMode)
                Picker("Target detection rate", selection: $settings.targetFrameRate) {
                    ForEach(SettingsStore.frameRateChoices, id: \.self) { Text("\($0) fps").tag($0) }
                }
                if settings.lightweightMode {
                    Text("Lightweight mode uses Standard resolution and limits detection to \(settings.captureConfig.frameRate) fps.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("Cursor") {
                CursorFeelControls()
            }

            Section("Dictation") {
                DictationSettings()
            }

            Section("Advanced") {
                AdvancedSettings()
            }

            Section("Permissions") {
                ForEach(PermissionKind.allCases) { PermissionRow(kind: $0) }
                Button("Show welcome screen again") { openWindow(id: WindowID.onboarding) }
            }

            Section("Privacy") {
                PrivacyRow(label: "Camera upload", value: "Never")
                PrivacyRow(label: "Analytics", value: "None")
                PrivacyRow(label: "Account", value: "None")
                PrivacyRow(label: "Network calls", value: "None")
                PrivacyRow(label: "Training data", value: "Landmark coordinates only, stored on this Mac")
                DeleteTrainingButton()
                Text("Camera frames are processed in memory and dropped right away. They are never saved. Midair contains no networking code.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            Section("Developer") {
                Toggle("Show Debug section", isOn: $settings.showDebug)
            }
        }
        .formStyle(.grouped)
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchError = nil
        } catch {
            launchError = "Couldn't change login item: \(error.localizedDescription)"
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

private struct PrivacyRow: View {
    var label: String
    var value: String
    var body: some View {
        LabeledContent(label) {
            Text(value).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
