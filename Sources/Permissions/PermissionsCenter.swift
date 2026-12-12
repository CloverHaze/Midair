import AppKit
import AVFoundation
import ApplicationServices
import Speech
import Observation

enum PermissionKind: String, CaseIterable, Identifiable, Sendable {
    case camera, accessibility, microphone, speech
    var id: String { rawValue }

    var title: String {
        switch self {
        case .camera: "Camera"
        case .accessibility: "Accessibility"
        case .microphone: "Microphone"
        case .speech: "Speech Recognition"
        }
    }

    var symbol: String {
        switch self {
        case .camera: "camera"
        case .accessibility: "accessibility"
        case .microphone: "mic"
        case .speech: "waveform"
        }
    }

    var purpose: String {
        switch self {
        case .camera: "To see your hand. Frames stay in memory and are dropped right away."
        case .accessibility: "To move the cursor, click, scroll and type for you."
        case .microphone: "Only while you hold the dictation gesture."
        case .speech: "To turn speech into text, on this Mac only."
        }
    }

    /// Camera and Accessibility are needed for the core features. The other two only for dictation.
    var isRequired: Bool { self == .camera || self == .accessibility }

    /// System Settings deep link for this privacy pane.
    var settingsURL: URL {
        let anchor = switch self {
        case .camera: "Privacy_Camera"
        case .accessibility: "Privacy_Accessibility"
        case .microphone: "Privacy_Microphone"
        case .speech: "Privacy_SpeechRecognition"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
    }
}

enum PermissionState: Equatable, Sendable {
    case granted, notDetermined, denied, restricted

    var label: String {
        switch self {
        case .granted: "Allowed"
        case .notDetermined: "Not set"
        case .denied: "Not allowed"
        case .restricted: "Restricted"
        }
    }

    init(_ status: AVAuthorizationStatus) {
        switch status {
        case .authorized: self = .granted
        case .notDetermined: self = .notDetermined
        case .denied: self = .denied
        case .restricted: self = .restricted
        @unknown default: self = .denied
        }
    }

    init(_ status: SFSpeechRecognizerAuthorizationStatus) {
        switch status {
        case .authorized: self = .granted
        case .notDetermined: self = .notDetermined
        case .denied: self = .denied
        case .restricted: self = .restricted
        @unknown default: self = .denied
        }
    }
}

/// Live permission status. Re-checked whenever the app becomes active,
/// and polled while a permissions screen is visible (Accessibility changes don't notify us).
@MainActor
@Observable
final class PermissionsCenter {
    static let shared = PermissionsCenter()

    private(set) var states: [PermissionKind: PermissionState] = [:]

    @ObservationIgnored private var activeObserver: NSObjectProtocol?

    init() {
        refresh()
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { PermissionsCenter.shared.refresh() }
        }
    }

    func state(_ kind: PermissionKind) -> PermissionState { states[kind] ?? .notDetermined }

    var requiredGranted: Bool {
        PermissionKind.allCases.filter(\.isRequired).allSatisfy { state($0) == .granted }
    }

    func refresh() {
        var s: [PermissionKind: PermissionState] = [:]
        s[.camera] = PermissionState(AVCaptureDevice.authorizationStatus(for: .video))
        s[.microphone] = PermissionState(AVCaptureDevice.authorizationStatus(for: .audio))
        s[.speech] = PermissionState(SFSpeechRecognizer.authorizationStatus())
        // Accessibility can't report "denied"; it is either trusted or not yet.
        s[.accessibility] = AXIsProcessTrusted() ? .granted : .notDetermined
        if s != states { states = s }
    }

    /// Asks for the permission. When the system won't ask again, opens System Settings instead.
    func request(_ kind: PermissionKind) async {
        switch (kind, state(kind)) {
        case (_, .granted):
            return
        case (.camera, .notDetermined):
            _ = await AVCaptureDevice.requestAccess(for: .video)
        case (.microphone, .notDetermined):
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        case (.speech, .notDetermined):
            _ = await Self.requestSpeechAuthorization()
        case (.accessibility, _):
            // Shows the system prompt (once) and adds Midair to the list in System Settings.
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            if !AXIsProcessTrustedWithOptions(options) {
                openSettings(kind)
            }
        default:
            openSettings(kind)
        }
        refresh()
    }

    /// Speech invokes this completion on its own queue. Only the awaiting caller updates UI state.
    nonisolated static func requestSpeechAuthorization(
        using request: @Sendable (@escaping @Sendable (SFSpeechRecognizerAuthorizationStatus) -> Void) -> Void = {
            SFSpeechRecognizer.requestAuthorization($0)
        }
    ) async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            request { continuation.resume(returning: $0) }
        }
    }

    func openSettings(_ kind: PermissionKind) {
        NSWorkspace.shared.open(kind.settingsURL)
    }
}
