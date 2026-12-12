import AVFoundation
import CoreMedia
import os

/// Owns the capture session. Configuration and start/stop run on `sessionQueue`;
/// frames arrive on the pipeline's queue and go straight to `TrackingPipeline`.
final class CameraService: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    struct StartInfo: Sendable {
        var deviceName: String
        var preset: String
    }

    enum StartError: LocalizedError {
        case noCamera
        case cannotUse(String)

        var errorDescription: String? {
            switch self {
            case .noCamera: "No camera was found."
            case .cannotUse(let why): "Couldn't start the camera: \(why)"
            }
        }
    }

    /// Shared with the on-screen preview layer. Frames shown there never pass through Midair's code.
    let session = AVCaptureSession()

    private let sessionQueue = DispatchQueue(label: "io.github.midair.session")
    private let output = AVCaptureVideoDataOutput()
    private let pipeline: TrackingPipeline
    private var pacer: FramePacer
    private let activeDevice = OSAllocatedUnfairLockBox<String?>(nil)
    var deviceID: String? { activeDevice.value }
    /// Set on `sessionQueue` before frames flow; read on the pipeline queue.
    private let mirrored = OSAllocatedUnfairLockBox(false)

    init(pipeline: TrackingPipeline, frameRate: Int) {
        self.pipeline = pipeline
        pacer = FramePacer(framesPerSecond: frameRate)
        super.init()
    }

    func start(_ config: CaptureConfig) async throws -> StartInfo {
        try await withCheckedThrowingContinuation { continuation in
            sessionQueue.async { [self] in
                continuation.resume(with: Result { try configureAndStart(config) })
            }
        }
    }

    func stop() async {
        await withCheckedContinuation { continuation in
            sessionQueue.async { [self] in
                if session.isRunning { session.stopRunning() }
                output.setSampleBufferDelegate(nil, queue: nil)
                continuation.resume()
            }
        }
    }

    private func configureAndStart(_ config: CaptureConfig) throws -> StartInfo {
        guard let device = CameraDevices.device(for: config.deviceID) else {
            if config.deviceID != nil { throw StartError.cannotUse("the selected camera is disconnected.") }
            throw StartError.noCamera
        }
        activeDevice.value = device.uniqueID
        let input: AVCaptureDeviceInput
        do { input = try AVCaptureDeviceInput(device: device) } catch { throw StartError.cannotUse(error.localizedDescription) }

        session.beginConfiguration()
        session.inputs.forEach(session.removeInput)
        session.outputs.forEach(session.removeOutput)

        guard session.canAddInput(input) else {
            session.commitConfiguration()
            throw StartError.cannotUse("\(device.localizedName) is not available.")
        }
        session.addInput(input)

        let preset = [config.quality.preset, .vga640x480, .high].first(where: session.canSetSessionPreset) ?? .high
        session.sessionPreset = preset

        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: pipeline.queue)
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            throw StartError.cannotUse("can't read frames.")
        }
        session.addOutput(output)

        // Vision gets the raw image; VisionMapping does all flipping (D-005).
        var isMirrored = false
        if let connection = output.connection(with: .video) {
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = false
            }
            isMirrored = connection.isVideoMirrored
        }
        mirrored.value = isMirrored
        session.commitConfiguration()

        capFrameRate(device, to: config.frameRate)
        session.startRunning()
        guard session.isRunning else { throw StartError.cannotUse("the session didn't start. Close other apps using the camera and try again.") }

        Log.capture.info("Camera started: \(device.localizedName, privacy: .public) \(preset.rawValue, privacy: .public)")
        return StartInfo(deviceName: device.localizedName, preset: preset.rawValue)
    }

    /// Limits the camera to `fps` when the format allows it. Lower rates in low light are still allowed.
    private func capFrameRate(_ device: AVCaptureDevice, to fps: Int) {
        let ranges = device.activeFormat.videoSupportedFrameRateRanges
        guard ranges.contains(where: { $0.minFrameRate <= Double(fps) && Double(fps) <= $0.maxFrameRate }) else { return }
        do {
            try device.lockForConfiguration()
            device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: CMTimeScale(fps))
            device.unlockForConfiguration()
        } catch {
            Log.capture.error("Couldn't set frame rate: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: AVCaptureVideoDataOutputSampleBufferDelegate (pipeline queue)

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let host = CMClockGetHostTimeClock()
        var pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if let clock = session.synchronizationClock, pts.isValid {
            pts = CMSyncConvertTime(pts, from: clock, to: host)
        }
        let timestamp = pts.isValid ? pts.seconds : CMClockGetTime(host).seconds
        guard pacer.accepts(timestamp) else { return }
        pipeline.process(sampleBuffer, timestamp: timestamp, inputMirrored: mirrored.value)
    }
}

/// A tiny lock-protected value.
final class OSAllocatedUnfairLockBox<Value: Sendable>: Sendable {
    private let lock: OSAllocatedUnfairLock<Value>
    init(_ value: Value) { lock = OSAllocatedUnfairLock(initialState: value) }
    var value: Value {
        get { lock.withLock { $0 } }
        set { lock.withLock { $0 = newValue } }
    }
}
