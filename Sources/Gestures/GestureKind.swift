import Foundation

/// The hand poses Midair recognizes.
enum GestureKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case point, pinch, fist, thumbLeft, thumbRight, thumbsUp, peace
    var id: String { rawValue }

    var index: Int {
        switch self {
        case .point: 0
        case .pinch: 1
        case .fist: 2
        case .thumbLeft: 3
        case .thumbRight: 4
        case .thumbsUp: 5
        case .peace: 6
        }
    }

    var title: String {
        switch self {
        case .point: "Open hand"
        case .pinch: "Pinch"
        case .fist: "Fist"
        case .thumbLeft: "Thumb left"
        case .thumbRight: "Thumb right"
        case .thumbsUp: "Thumbs up"
        case .peace: "Peace"
        }
    }

    /// Held poses that fire once (then cool down), as opposed to continuous ones.
    var isDiscrete: Bool {
        switch self {
        case .thumbLeft, .thumbRight, .thumbsUp, .peace: true
        default: false
        }
    }

    static let discrete = allCases.filter(\.isDiscrete)
}

/// A 0…1 score per gesture. Fixed-size and allocation-light for the per-frame path.
struct GestureScores: Sendable, Equatable {
    private var values = [Float](repeating: 0, count: GestureKind.allCases.count)

    init() {}

    subscript(kind: GestureKind) -> Float {
        get { values[kind.index] }
        set { values[kind.index] = max(0, min(1, newValue)) }
    }

    /// Highest-scoring gesture.
    var best: (kind: GestureKind, score: Float) {
        var top = (GestureKind.point, values[0])
        for k in GestureKind.allCases where values[k.index] > top.1 { top = (k, values[k.index]) }
        return top
    }

    /// How much the frame looks like none of the gestures.
    var none: Float { 1 - (values.max() ?? 0) }
}

/// Thresholds and timings for recognition. Phase 8's tuner adjusts the pinch and fist values.
struct GestureSettings: Sendable, Equatable, Codable {
    /// Thumb–index tip distance (hand-sizes) to start a pinch, and to end one (hysteresis).
    var pinchEnter: Float = 0.25
    var pinchExit: Float = 0.40
    /// Consecutive pinch frames before it counts at all (~100 ms at 30 fps).
    var pinchCommitFrames = 3
    /// A pinch still held after this long becomes a drag (seconds).
    var dragDelay: Double = 0.25
    /// Middle, ring and little must be at least this extended to start a pinch, and stay above
    /// the exit value until it commits. Curling them means a fist is forming.
    var otherFingersEnter: Float = 0.5
    var otherFingersExit: Float = 0.3
    /// A drop of the other fingers' extension this large within `closingWindow` = "closing hand".
    var closingDrop: Float = 0.15
    var closingWindow: Double = 0.15

    var fistEnter: Float = 0.7
    var fistExit: Float = 0.45
    var discreteEnter: Float = 0.7
    var discreteExit: Float = 0.45

    /// Hold times for discrete gestures (seconds).
    var holdDesktopSwitch: Double = 0.4
    var holdThumbsUp: Double = 0.3
    var holdPeace: Double = 0.6
    /// Hands moving faster than this (hand-sizes per second) can't hold a discrete gesture: waves don't fire.
    var maxHoldSpeed: Float = 1.5
    /// After a discrete gesture fires, nothing else starts for this long, and the same pose must be released first.
    var cooldown: Double = 0.6

    /// The hand may vanish this long (seconds) without anything changing. After that, a held
    /// mouse button is released.
    var lostTimeout: Double = 0.15

    var disabled: Set<GestureKind> = []

    func holdTime(_ kind: GestureKind) -> Double {
        switch kind {
        case .thumbLeft, .thumbRight: holdDesktopSwitch
        case .thumbsUp: holdThumbsUp
        case .peace: holdPeace
        default: 0
        }
    }

    func isEnabled(_ kind: GestureKind) -> Bool { !disabled.contains(kind) }
}

/// Lets `[GestureKind: …]` encode as a readable JSON object instead of a flat array.
extension GestureKind: CodingKeyRepresentable {}
