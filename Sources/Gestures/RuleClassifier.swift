import Foundation

/// Hand-written scores from geometry. Pure. Thresholds with hysteresis are applied by the state machine.
enum RuleClassifier {
    /// Thumb direction within this of the target counts fully, beyond `angleOuter` not at all.
    static let angleInner: Float = 30 * .pi / 180
    static let angleOuter: Float = 50 * .pi / 180
    /// Pinch closeness: full at this distance (hand-sizes) or closer, zero at `pinchFar`.
    static let pinchNear: Float = 0.2
    static let pinchFar: Float = 0.45

    static func scores(_ f: HandFeatures) -> GestureScores {
        let thumb = f.extended[0], index = f.extended[1], middle = f.extended[2]
        let ring = f.extended[3], little = f.extended[4]
        let fingersCurled = 1 - f.anyFingerExtended
        let closeness = smoothstep(pinchFar, pinchNear, f.pinchDistance)

        var s = GestureScores()
        s[.point] = min(index, middle, ring, little) * (1 - closeness)
        s[.pinch] = closeness * f.otherFingersExtended
        s[.fist] = fingersCurled * (1 - thumb)

        let thumbPose = fingersCurled * thumb
        s[.thumbsUp] = thumbPose * direction(f.thumbAngle, toward: -.pi / 2)
        s[.thumbLeft] = thumbPose * direction(f.thumbAngle, toward: .pi)
        s[.thumbRight] = thumbPose * direction(f.thumbAngle, toward: 0)

        s[.peace] = min(index, middle) * (1 - max(ring, little)) * (1 - closeness)
        return s
    }

    static func direction(_ angle: Float, toward target: Float) -> Float {
        smoothstep(angleOuter, angleInner, angleDifference(angle, target))
    }
}
