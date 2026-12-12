import Foundation

/// Geometry of one hand, independent of where it is, how big it is, how it's rotated, and which
/// hand it is. Pure value type; `FeatureExtractor` builds it from a `HandFrame`.
///
/// Distances are in hand-sizes (wrist → middle knuckle = 1). Angles are radians in image space
/// (aspect-corrected, y down), so "up" is -π/2, "left" is ±π and "right" is 0.
struct HandFeatures: Sendable, Equatable {
    /// Wrist → middle MCP length in aspect-corrected image units (fraction of image height).
    var scale: Float
    /// 21 points: wrist at the origin, wrist → middle MCP pointing up (0, -1), left hands mirrored
    /// into right-hand form, in hand-sizes.
    var canonical: [SIMD2<Float>]
    /// Thumb, index, middle, ring, little. For fingers: tip-to-wrist ÷ MCP-to-wrist (≈2 straight,
    /// ≈1 or less curled). For the thumb: tip to index MCP in hand-sizes.
    var extensionRatios: [Float]
    /// The same five, mapped to 0 (curled) … 1 (extended).
    var extended: [Float]
    /// Thumb tip ↔ index tip, hand-sizes.
    var pinchDistance: Float
    /// All 10 fingertip pairs, hand-sizes.
    var tipDistances: [Float]
    /// 15 bend angles, radians (0 = straight): 3 per finger, thumb first.
    var flexion: [Float]
    /// Direction of wrist → middle MCP.
    var palmAngle: Float
    /// Direction of thumb MP → thumb tip.
    var thumbAngle: Float
    /// Mean of the wrist and the four finger MCPs, aspect-corrected image units.
    var palmCenter: SIMD2<Float>

    /// Lowest extension of middle, ring and little: "are the non-pinching fingers still open?"
    var otherFingersExtended: Float { min(extended[2], extended[3], extended[4]) }
    /// Highest extension of the four fingers (not the thumb).
    var anyFingerExtended: Float { max(extended[1], extended[2], extended[3], extended[4]) }

    /// Everything as one flat vector, for the personal classifier (Phase 8).
    var vector: [Float] {
        canonical.flatMap { [$0.x, $0.y] } + extensionRatios + [pinchDistance] + tipDistances + flexion
            + [sin(palmAngle), cos(palmAngle), sin(thumbAngle), cos(thumbAngle)]
    }
    static let vectorLength = 42 + 5 + 1 + 10 + 15 + 4
}

enum FeatureExtractor {
    /// Finger joints in landmark order: (MCP-ish base, next, next, tip) for thumb … little.
    static let chains: [[Int]] = [[1, 2, 3, 4], [5, 6, 7, 8], [9, 10, 11, 12], [13, 14, 15, 16], [17, 18, 19, 20]]

    /// Extension ratio → 0…1. Straight fingers sit near 2, a real fist near 1 or below. A relaxed,
    /// half-curled hand (~1.2) must not read as fully curled, or it would start scrolling (D-025).
    static let fingerCurled: Float = 0.95
    static let fingerExtended: Float = 1.6
    /// Thumb tip to index MCP, hand-sizes: tucked across the fist vs sticking out.
    static let thumbTucked: Float = 0.5
    static let thumbOut: Float = 0.7

    static func extract(_ frame: HandFrame) -> HandFeatures? {
        let p = frame.points.map { SIMD2($0.x * frame.aspect, $0.y) }
        let wrist = p[0]
        var scale = length(p[9] - wrist)
        if scale < 1e-4 {
            // Degenerate (middle MCP on the wrist): fall back to palm width.
            scale = length(p[5] - p[17]) * 1.2
        }
        guard scale >= 1e-4, scale.isFinite else { return nil }

        // Canonical frame: rotate so wrist → middle MCP is (0, -1), mirror left hands.
        let up = (p[9] - wrist) / max(length(p[9] - wrist), 1e-6)
        let palmAngle = atan2(up.y, up.x)
        let rotation = -Float.pi / 2 - palmAngle
        let (s, c) = (sin(rotation), cos(rotation))
        let mirror: Float = frame.chirality == .left ? -1 : 1
        let canonical = p.map { q -> SIMD2<Float> in
            let d = (q - wrist) / scale
            return SIMD2(mirror * (d.x * c - d.y * s), d.x * s + d.y * c)
        }

        var ratios: [Float] = [length(p[4] - p[5]) / scale]
        for chain in chains.dropFirst() {
            let mcp = length(p[chain[0]] - wrist)
            ratios.append(mcp > 1e-6 ? length(p[chain[3]] - wrist) / mcp : 0)
        }
        var extended = [smoothstep(thumbTucked, thumbOut, ratios[0])]
        extended += ratios.dropFirst().map { smoothstep(fingerCurled, fingerExtended, $0) }

        let tips = HandPose.fingertips
        var tipDistances: [Float] = []
        for i in 0..<tips.count {
            for j in (i + 1)..<tips.count { tipDistances.append(length(p[tips[i]] - p[tips[j]]) / scale) }
        }

        var flexion: [Float] = []
        for chain in chains {
            let joints = [0] + chain
            for k in 1...3 {
                flexion.append(bend(p[joints[k - 1]], p[joints[k]], p[joints[k + 1]]))
            }
        }

        let thumbDir = p[4] - p[2]
        let palm = [0, 5, 9, 13, 17].map { p[$0] }.reduce(.zero, +) / 5

        return HandFeatures(
            scale: scale,
            canonical: canonical,
            extensionRatios: ratios,
            extended: extended,
            pinchDistance: length(p[4] - p[8]) / scale,
            tipDistances: tipDistances,
            flexion: flexion,
            palmAngle: palmAngle,
            thumbAngle: atan2(thumbDir.y, thumbDir.x),
            palmCenter: palm
        )
    }

    /// 0 when a → b → c is straight, π when it folds back.
    static func bend(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> Float {
        let u = b - a, v = c - b
        let lu = length(u), lv = length(v)
        guard lu > 1e-6, lv > 1e-6 else { return 0 }
        let cosine = max(-1, min(1, (u.x * v.x + u.y * v.y) / (lu * lv)))
        return acos(cosine)
    }
}

@inline(__always) func length(_ v: SIMD2<Float>) -> Float { (v * v).sum().squareRoot() }

/// 0 below `edge0`, 1 above `edge1`, smooth in between. Works for edge0 > edge1 (inverted).
@inline(__always) func smoothstep(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
    let t = max(0, min(1, (x - edge0) / (edge1 - edge0)))
    return t * t * (3 - 2 * t)
}

/// Smallest absolute difference between two angles, radians (0…π).
@inline(__always) func angleDifference(_ a: Float, _ b: Float) -> Float {
    var d = (a - b).truncatingRemainder(dividingBy: 2 * .pi)
    if d > .pi { d -= 2 * .pi }
    if d < -.pi { d += 2 * .pi }
    return abs(d)
}
