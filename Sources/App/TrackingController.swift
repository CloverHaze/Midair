import AVFoundation
import AppKit
import QuartzCore

/// Serializes camera replacement and ignores callbacks belonging to a retired capture session.
@MainActor
final class TrackingController {
    private var camera: CameraService?
    private var pipeline: TrackingPipeline?
    private var stopping: Task<Void, Never>?
    private var generation = 0
    private var observers: [NSObjectProtocol] = []
    private var watchdog: Task<Void, Never>?
    private var lastFrameTime = 0.0
    private(set) var session: AVCaptureSession?

    var onOutputs: (([PipelineOutput]) -> Void)?
    var onFailure: ((String) -> Void)?
    var onStall: (() -> Void)?

    func start(_ config: CaptureConfig, pipelineConfig: () -> PipelineConfig) async throws -> CameraService.StartInfo {
        stop()
        let captureID = generation
        await stopping?.value
        guard captureID == generation else { throw CancellationError() }
        stopping = nil

        let mailbox = MainActorMailbox<PipelineOutput> { [weak self] batch in
            guard let self, captureID == self.generation else { return }
            self.lastFrameTime = CACurrentMediaTime()
            self.onOutputs?(batch)
        }
        let pipeline = TrackingPipeline(config: pipelineConfig()) { mailbox.post($0) }
        let camera = CameraService(pipeline: pipeline, frameRate: config.frameRate)
        self.camera = camera
        self.pipeline = pipeline
        self.session = camera.session
        observeSession(camera.session, captureID: captureID)

        do {
            let info = try await camera.start(config)
            guard captureID == generation else { throw CancellationError() }
            watchFrames(captureID: captureID)
            return info
        } catch {
            if captureID == generation { stop() }
            throw error
        }
    }

    /// Retire callbacks and release input synchronously; wait for the device on its own queue.
    func stop() {
        generation += 1
        watchdog?.cancel()
        watchdog = nil
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        releaseAll()
        pipeline = nil
        session = nil
        if let camera {
            self.camera = nil
            stopping = Task { await camera.stop() }
        }
    }

    func releaseAll() {
        pipeline?.config.driveInput = false
        pipeline?.releaseAll()
    }

    func update(_ config: PipelineConfig) {
        pipeline?.config = config
    }

    private func observeSession(_ session: AVCaptureSession, captureID: Int) {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session,
                                             queue: nil) { [weak self] _ in
            Task { @MainActor in
                self?.reportFailure("Camera access was interrupted. If another app is using the camera, close it before retrying.",
                                    captureID: captureID)
            }
        })
        observers.append(center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session,
                                             queue: nil) { [weak self] notification in
            let detail = (notification.userInfo?[AVCaptureSessionErrorKey] as? NSError)?.localizedDescription
            Task { @MainActor in
                let message = detail.map { "The camera stopped: \($0)" } ?? "The camera stopped unexpectedly."
                self?.reportFailure(message, captureID: captureID)
            }
        })
        observers.append(center.addObserver(forName: AVCaptureDevice.wasDisconnectedNotification, object: nil,
                                             queue: nil) { [weak self] notification in
            guard let id = (notification.object as? AVCaptureDevice)?.uniqueID else { return }
            Task { @MainActor in
                guard let self, captureID == self.generation,
                      self.camera?.deviceID == id
                else { return }
                self.reportFailure("The selected camera disconnected. Reconnect it or select another camera before retrying.",
                                   captureID: captureID)
            }
        })
    }

    private func watchFrames(captureID: Int) {
        lastFrameTime = CACurrentMediaTime()
        watchdog = Task { [weak self] in
            var released = false
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                guard let self, captureID == self.generation else { return }
                let silence = CACurrentMediaTime() - self.lastFrameTime
                if silence >= 3 {
                    self.reportFailure("The camera stopped delivering frames. Check the camera connection or close other apps using it, then retry.",
                                       captureID: captureID)
                    return
                }
                if silence >= 0.3 {
                    if !released {
                        self.pipeline?.releaseAll()
                        self.onStall?()
                    }
                    released = true
                } else {
                    released = false
                }
            }
        }
    }

    private func reportFailure(_ message: String, captureID: Int) {
        guard captureID == generation else { return }
        stop()
        onFailure?(message)
    }

    static func ensureCameraAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    static var displayRefreshHz: Double {
        Double(NSScreen.main?.maximumFramesPerSecond ?? 60)
    }
}
