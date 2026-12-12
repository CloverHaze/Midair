import Foundation
import CoreVideo
import QuartzCore
import Vision

/// Runs Vision hand-pose detection on one camera frame.
/// The pixel buffer is used only inside `detect` and never stored (privacy principle 1).
/// Not thread-safe: owned by `TrackingPipeline` and used only on its queue.
final class HandTracker {
    struct Result: Sendable {
        /// Detected hands, most confident first.
        var hands: [HandFrame]
        var visionSeconds: Double
    }

    private let request: VNDetectHumanHandPoseRequest

    init(maximumHands: Int = 1) {
        request = VNDetectHumanHandPoseRequest()
        request.maximumHandCount = maximumHands
    }

    func detect(in pixelBuffer: CVPixelBuffer, timestamp: TimeInterval, inputMirrored: Bool) -> Result {
        let start = CACurrentMediaTime()
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let aspect = height > 0 ? Float(CVPixelBufferGetWidth(pixelBuffer)) / Float(height) : HandFrame.defaultAspect
        var hands: [HandFrame] = []
        do {
            try handler.perform([request])
            hands = (request.results ?? [])
                .compactMap { VisionMapping.frame(from: $0, timestamp: timestamp, inputMirrored: inputMirrored, aspect: aspect) }
                .sorted { $0.confidence > $1.confidence }
        } catch {
            Log.capture.error("Vision request failed: \(error.localizedDescription, privacy: .public)")
        }
        return Result(hands: hands, visionSeconds: CACurrentMediaTime() - start)
    }
}
