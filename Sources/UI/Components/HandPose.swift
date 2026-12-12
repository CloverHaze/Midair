import CoreGraphics

/// 21 hand landmarks in user space (0...1, top-left origin, mirror view).
/// Index order: 0 wrist; thumb 1–4 (CMC, MP, IP, tip); index 5–8; middle 9–12; ring 13–16; little 17–20.
struct HandPose: Equatable, Sendable {
    var points: [CGPoint]

    init(_ points: [CGPoint]) {
        precondition(points.count == 21, "HandPose needs 21 points")
        self.points = points
    }

    /// Bones drawn between landmarks.
    static let bones: [(Int, Int)] = [
        (0, 1), (1, 2), (2, 3), (3, 4),
        (0, 5), (5, 6), (6, 7), (7, 8),
        (5, 9), (9, 10), (10, 11), (11, 12),
        (9, 13), (13, 14), (14, 15), (15, 16),
        (13, 17), (0, 17), (17, 18), (18, 19), (19, 20),
    ]

    static let fingertips = [4, 8, 12, 16, 20]

    func interpolated(to other: HandPose, _ t: CGFloat) -> HandPose {
        HandPose(zip(points, other.points).map { a, b in
            CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        })
    }

    /// Left–right mirror image (e.g. thumb pointing the other way).
    func mirrored() -> HandPose {
        HandPose(points.map { CGPoint(x: 1 - $0.x, y: $0.y) })
    }

    func offset(dx: CGFloat, dy: CGFloat) -> HandPose {
        HandPose(points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) })
    }
}

// MARK: - Illustration presets (right hand, palm facing camera, mirror view)

extension HandPose {
    private static func p(_ v: [(CGFloat, CGFloat)]) -> HandPose { HandPose(v.map { CGPoint(x: $0.0, y: $0.1) }) }

    private static let openMiddle: [(CGFloat, CGFloat)] = [(0.50, 0.54), (0.50, 0.38), (0.50, 0.28), (0.50, 0.19)]
    private static let openRing: [(CGFloat, CGFloat)] = [(0.58, 0.56), (0.60, 0.42), (0.61, 0.33), (0.62, 0.26)]
    private static let openLittle: [(CGFloat, CGFloat)] = [(0.65, 0.60), (0.68, 0.50), (0.70, 0.43), (0.72, 0.36)]
    private static let fistIndex: [(CGFloat, CGFloat)] = [(0.42, 0.56), (0.41, 0.47), (0.43, 0.55), (0.44, 0.61)]
    private static let fistMiddle: [(CGFloat, CGFloat)] = [(0.50, 0.54), (0.50, 0.45), (0.51, 0.53), (0.51, 0.60)]
    private static let fistRing: [(CGFloat, CGFloat)] = [(0.58, 0.56), (0.59, 0.48), (0.59, 0.55), (0.58, 0.61)]
    private static let fistLittle: [(CGFloat, CGFloat)] = [(0.65, 0.60), (0.66, 0.53), (0.66, 0.59), (0.64, 0.63)]
    private static let wrist: [(CGFloat, CGFloat)] = [(0.50, 0.92)]

    static let open = p(wrist
        + [(0.40, 0.84), (0.32, 0.74), (0.26, 0.65), (0.21, 0.57)]
        + [(0.42, 0.56), (0.40, 0.42), (0.39, 0.33), (0.38, 0.25)]
        + openMiddle + openRing + openLittle)

    static let pinch = p(wrist
        + [(0.40, 0.84), (0.33, 0.75), (0.30, 0.66), (0.31, 0.58)]
        + [(0.42, 0.56), (0.38, 0.46), (0.34, 0.50), (0.32, 0.57)]
        + openMiddle + openRing + openLittle)

    static let fist = p(wrist
        + [(0.40, 0.84), (0.36, 0.74), (0.40, 0.66), (0.47, 0.64)]
        + fistIndex + fistMiddle + fistRing + fistLittle)

    static let thumbSideways = p(wrist
        + [(0.40, 0.82), (0.32, 0.76), (0.24, 0.72), (0.16, 0.69)]
        + fistIndex + fistMiddle + fistRing + fistLittle)

    static let thumbsUp = p(wrist
        + [(0.42, 0.80), (0.40, 0.66), (0.39, 0.54), (0.38, 0.42)]
        + fistIndex + fistMiddle + fistRing + fistLittle)

    static let peace = p(wrist
        + [(0.40, 0.84), (0.37, 0.74), (0.42, 0.67), (0.49, 0.64)]
        + [(0.44, 0.56), (0.40, 0.42), (0.38, 0.33), (0.36, 0.24)]
        + [(0.51, 0.54), (0.54, 0.39), (0.56, 0.30), (0.58, 0.21)]
        + fistRing + fistLittle)
}
