import Foundation
import CoreGraphics

/// Which hand this is, from the user's point of view (their actual left or right hand).
enum Chirality: String, Codable, Sendable, CaseIterable {
    case left, right, unknown

    var title: String {
        switch self {
        case .left: "Left"
        case .right: "Right"
        case .unknown: "Unknown"
        }
    }

    var swapped: Chirality {
        switch self {
        case .left: .right
        case .right: .left
        case .unknown: .unknown
        }
    }
}

/// One detected hand in **user space**: 0...1, top-left origin, mirror view
/// (moving your hand to your right moves the points right). Produced only by `VisionMapping`.
///
/// Landmark order: 0 wrist; thumb 1–4 (CMC, MP, IP, tip); index 5–8 (MCP, PIP, DIP, tip);
/// middle 9–12; ring 13–16; little 17–20. Same order as `HandPose`.
///
/// JSON (fixture) form: `{"t": 0.033, "points": [[x, y] × 21], "chirality": "right", "confidence": 0.9}`
/// plus optional `"pointConfidence": [Float × 21]` and `"aspect"` (width ÷ height, default 4:3).
struct HandFrame: Sendable, Equatable {
    static let landmarkCount = 21

    var points: [SIMD2<Float>]
    var pointConfidences: [Float]
    var chirality: Chirality
    var confidence: Float
    /// Seconds on the host clock (fixtures: seconds since the first frame).
    var timestamp: TimeInterval
    /// Image width ÷ height. User space is normalized per axis, so geometry (angles, distances)
    /// must first scale x by this. Older fixtures without it are 4:3.
    var aspect: Float

    static let defaultAspect: Float = 4.0 / 3.0

    init(points: [SIMD2<Float>], pointConfidences: [Float]? = nil, chirality: Chirality, confidence: Float,
         timestamp: TimeInterval, aspect: Float = HandFrame.defaultAspect) {
        precondition(points.count == Self.landmarkCount, "HandFrame needs 21 points")
        self.points = points
        self.pointConfidences = pointConfidences ?? Array(repeating: 1, count: Self.landmarkCount)
        self.chirality = chirality
        self.confidence = confidence
        self.timestamp = timestamp
        self.aspect = aspect
    }

    func point(_ i: Int) -> CGPoint { CGPoint(x: CGFloat(points[i].x), y: CGFloat(points[i].y)) }

    /// The same frame as an illustration pose (for drawing with `HandCanvas`).
    var pose: HandPose { HandPose((0..<Self.landmarkCount).map(point)) }
}

extension HandFrame: Codable {
    private enum CodingKeys: String, CodingKey {
        case t, points, chirality, confidence, pointConfidence, aspect
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try c.decode([[Float]].self, forKey: .points)
        guard raw.count == Self.landmarkCount, raw.allSatisfy({ $0.count == 2 }) else {
            throw DecodingError.dataCorruptedError(forKey: .points, in: c, debugDescription: "expected 21 [x, y] pairs")
        }
        let conf = try c.decodeIfPresent([Float].self, forKey: .pointConfidence)
        if let conf, conf.count != Self.landmarkCount {
            throw DecodingError.dataCorruptedError(forKey: .pointConfidence, in: c, debugDescription: "expected 21 values")
        }
        self.init(
            points: raw.map { SIMD2($0[0], $0[1]) },
            pointConfidences: conf,
            chirality: try c.decodeIfPresent(Chirality.self, forKey: .chirality) ?? .unknown,
            confidence: try c.decode(Float.self, forKey: .confidence),
            timestamp: try c.decode(TimeInterval.self, forKey: .t),
            aspect: try c.decodeIfPresent(Float.self, forKey: .aspect) ?? Self.defaultAspect
        )
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(timestamp, forKey: .t)
        try c.encode(points.map { [$0.x, $0.y] }, forKey: .points)
        try c.encode(chirality, forKey: .chirality)
        try c.encode(confidence, forKey: .confidence)
        try c.encode(pointConfidences, forKey: .pointConfidence)
        try c.encode(aspect, forKey: .aspect)
    }
}
