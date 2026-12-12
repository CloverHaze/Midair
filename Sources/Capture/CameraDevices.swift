import AVFoundation

/// Video capture devices Midair can use.
enum CameraDevices {
    struct Info: Identifiable, Hashable, Sendable {
        var id: String
        var name: String
        var isBuiltIn: Bool
    }

    private static func discover() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video, position: .unspecified
        ).devices
    }

    static func available() -> [Info] {
        discover().map { Info(id: $0.uniqueID, name: $0.localizedName, isBuiltIn: $0.deviceType == .builtInWideAngleCamera) }
    }

    /// Automatic prefers the built-in camera. An explicitly selected device must be connected.
    static func device(for id: String?) -> AVCaptureDevice? {
        if let id, !id.isEmpty {
            guard let device = AVCaptureDevice(uniqueID: id), device.isConnected else { return nil }
            return device
        }
        let all = discover()
        return all.first { $0.deviceType == .builtInWideAngleCamera } ?? all.first
    }
}

/// Capture resolution. Standard is lighter; High tracks small or distant hands better.
enum CaptureQuality: String, CaseIterable, Identifiable, Sendable {
    case standard, high
    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: "Standard (640 × 480)"
        case .high: "High (1280 × 720)"
        }
    }

    var preset: AVCaptureSession.Preset {
        switch self {
        case .standard: .vga640x480
        case .high: .hd1280x720
        }
    }
}

/// What the pipeline needs to start the camera. A `Sendable` snapshot of settings.
struct CaptureConfig: Sendable, Equatable {
    var deviceID: String?
    var quality: CaptureQuality
    var frameRate: Int = 30
}

enum TrackingHand: String, CaseIterable, Identifiable, Sendable {
    case either, left, right
    var id: String { rawValue }

    var title: String {
        switch self {
        case .either: "Either hand"
        case .left: "Left hand"
        case .right: "Right hand"
        }
    }

    func includes(_ chirality: Chirality) -> Bool {
        self == .either || rawValue == chirality.rawValue
    }
}
