import Foundation
import Vision

/// The one place where Vision coordinates become user space. Nothing downstream flips again.
///
/// Vision: normalized, **bottom-left** origin, in the image it was given.
/// User space: normalized, **top-left** origin, mirror view (your right is screen right).
///
/// `CameraService` turns off connection mirroring, so Vision normally sees the raw, un-mirrored
/// camera image (`inputMirrored == false`). In that image your right hand appears on the left,
/// so x is flipped. Vision's chirality is the anatomical hand, so it passes through unchanged
/// for an un-mirrored image and is swapped back only if the input was already mirrored (DECISIONS D-017).
enum VisionMapping {
    /// A point as Vision reports it.
    struct RawPoint: Sendable, Equatable {
        var x: Float
        var y: Float
        var confidence: Float
    }

    /// Vision joints in Midair landmark order (see `HandFrame`).
    static let jointOrder: [VNHumanHandPoseObservation.JointName] = [
        .wrist,
        .thumbCMC, .thumbMP, .thumbIP, .thumbTip,
        .indexMCP, .indexPIP, .indexDIP, .indexTip,
        .middleMCP, .middlePIP, .middleDIP, .middleTip,
        .ringMCP, .ringPIP, .ringDIP, .ringTip,
        .littleMCP, .littlePIP, .littleDIP, .littleTip,
    ]

    static func userPoint(x: Float, y: Float, inputMirrored: Bool) -> SIMD2<Float> {
        SIMD2(inputMirrored ? x : 1 - x, 1 - y)
    }

    static func userChirality(_ vision: Chirality, inputMirrored: Bool) -> Chirality {
        inputMirrored ? vision.swapped : vision
    }

    /// Builds a user-space frame from 21 raw points in `jointOrder`. Returns nil if the count is wrong.
    static func frame(raw: [RawPoint], chirality: Chirality, confidence: Float,
                      timestamp: TimeInterval, inputMirrored: Bool,
                      aspect: Float = HandFrame.defaultAspect) -> HandFrame? {
        guard raw.count == HandFrame.landmarkCount else { return nil }
        return HandFrame(
            points: raw.map { userPoint(x: $0.x, y: $0.y, inputMirrored: inputMirrored) },
            pointConfidences: raw.map(\.confidence),
            chirality: userChirality(chirality, inputMirrored: inputMirrored),
            confidence: confidence,
            timestamp: timestamp,
            aspect: aspect
        )
    }

    /// Reads a Vision observation. Returns nil if any joint is missing.
    static func frame(from observation: VNHumanHandPoseObservation, timestamp: TimeInterval,
                      inputMirrored: Bool, aspect: Float) -> HandFrame? {
        guard let points = try? observation.recognizedPoints(.all) else { return nil }
        var raw: [RawPoint] = []
        raw.reserveCapacity(HandFrame.landmarkCount)
        for joint in jointOrder {
            guard let p = points[joint] else { return nil }
            raw.append(RawPoint(x: Float(p.location.x), y: Float(p.location.y), confidence: p.confidence))
        }
        let chirality: Chirality = switch observation.chirality {
        case .left: .left
        case .right: .right
        default: .unknown
        }
        return frame(raw: raw, chirality: chirality, confidence: observation.confidence,
                     timestamp: timestamp, inputMirrored: inputMirrored, aspect: aspect)
    }
}
