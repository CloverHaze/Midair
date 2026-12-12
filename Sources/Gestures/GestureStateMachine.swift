import Foundation

enum GestureState: Equatable, Sendable {
    /// No hand.
    case idle
    /// Hand present, nothing held: the cursor follows.
    case hover
    /// Thumb and index together, not yet a click or a drag. The cursor is frozen so the click lands
    /// where the pinch began.
    case pinchPending(since: Double, frames: Int)
    /// Mouse button down.
    case dragging
    /// Pinch held over a text field: listening and typing what you say.
    case dictating
    /// Fist held: hand movement scrolls, the cursor stays put.
    case scrolling
    /// A discrete pose is being held still; it fires after its hold time.
    case holding(GestureKind, since: Double)
    /// A discrete gesture just fired. Waits for the time to pass and the pose to be released.
    case cooldown(GestureKind, until: Double)

    var title: String {
        switch self {
        case .idle: "No hand"
        case .hover: "Pointing"
        case .pinchPending: "Pinch"
        case .dragging: "Dragging"
        case .dictating: "Dictating"
        case .scrolling: "Scrolling"
        case .holding(let k, _): "Holding \(k.title.lowercased())"
        case .cooldown(let k, _): k.title
        }
    }
}

enum GestureEvent: Equatable, Sendable {
    case click
    case dragBegan
    case dragEnded
    case dictationBegan
    case dictationEnded
    case scrollBegan
    case scrollEnded
    /// A discrete gesture fired (thumb left/right, thumbs up, peace).
    case triggered(GestureKind)
}

/// What the state machine needs from one frame. `features`/`scores` are nil when there is no
/// usable hand (none, or below the confidence threshold).
struct GestureInput: Sendable {
    var timestamp: Double
    var features: HandFeatures?
    var scores: GestureScores?
    /// Whether the cursor is over a text field (checked once when a pinch starts). A held pinch
    /// there dictates instead of dragging.
    var overTextField = false
    var permitsPinchStart = true
}

/// The gesture state machine. A pure value type: (state, input, settings) → (state, events).
/// Holds the little history it needs (hand speed, recent finger curl) as state too.
struct GestureStateMachine: Sendable {
    private(set) var state: GestureState = .idle
    /// Smoothed hand speed, hand-sizes per second.
    private(set) var speed: Float = 0

    private var lostSince: Double?
    private var lastPalm: (t: Double, p: SIMD2<Float>, scale: Float)?
    private var curlHistory: [(t: Double, other: Float)] = []

    init() {}

    /// The cursor must not move: while a pinch might still become a click, and while scrolling.
    var cursorFrozen: Bool {
        switch state {
        case .pinchPending, .scrolling, .dictating: true
        default: false
        }
    }

    mutating func step(_ input: GestureInput, settings s: GestureSettings) -> [GestureEvent] {
        let t = input.timestamp
        guard let f = input.features, let sc = input.scores else { return handMissing(at: t, settings: s) }
        lostSince = nil
        updateMotion(f, at: t)
        updateCurlHistory(f.otherFingersExtended, at: t, window: s.closingWindow)

        let other = f.otherFingersExtended
        let pinchHeld = f.pinchDistance < s.pinchExit
        let fingersStayOpen = other >= s.otherFingersExit
        var events: [GestureEvent] = []

        switch state {
        case .idle, .hover:
            state = .hover
            if s.isEnabled(.pinch), input.permitsPinchStart, f.pinchDistance < s.pinchEnter, other >= s.otherFingersEnter, !isClosing(s) {
                state = .pinchPending(since: t, frames: 1)
            } else if s.isEnabled(.fist), sc[.fist] >= s.fistEnter {
                state = .scrolling
                events.append(.scrollBegan)
            } else if speed <= s.maxHoldSpeed,
                      let k = GestureKind.discrete.filter({ s.isEnabled($0) && sc[$0] >= s.discreteEnter }).max(by: { sc[$0] < sc[$1] }) {
                state = .holding(k, since: t)
            }

        case .pinchPending(let since, let frames):
            if !fingersStayOpen {
                // The other fingers are curling: a fist is forming, not a pinch. Cancel silently.
                state = .hover
            } else if pinchHeld {
                let n = frames + 1
                if n >= s.pinchCommitFrames, t - since >= s.dragDelay {
                    if input.overTextField {
                        state = .dictating
                        events.append(.dictationBegan)
                    } else {
                        state = .dragging
                        events.append(.dragBegan)
                    }
                } else {
                    state = .pinchPending(since: since, frames: n)
                }
            } else {
                if frames >= s.pinchCommitFrames { events.append(.click) }
                state = .hover
            }

        case .dragging:
            if !pinchHeld {
                state = .hover
                events.append(.dragEnded)
            }

        case .dictating:
            if !pinchHeld {
                state = .hover
                events.append(.dictationEnded)
            }

        case .scrolling:
            if sc[.fist] < s.fistExit {
                state = .hover
                events.append(.scrollEnded)
            }

        case .holding(let k, let since):
            if s.isEnabled(k), sc[k] >= s.discreteExit, speed <= s.maxHoldSpeed {
                if t - since >= s.holdTime(k) {
                    state = .cooldown(k, until: t + s.cooldown)
                    events.append(.triggered(k))
                }
            } else {
                state = .hover
            }

        case .cooldown(let k, let until):
            if t >= until, sc[k] < s.discreteExit { state = .hover }
        }
        return events
    }

    /// Ends whatever is held (tracking off, quit, sleep, camera loss). Returns the closing events.
    mutating func releaseAll() -> [GestureEvent] {
        defer { reset() }
        switch state {
        case .dragging: return [.dragEnded]
        case .dictating: return [.dictationEnded]
        case .scrolling: return [.scrollEnded]
        default: return []
        }
    }

    mutating func reset() {
        state = .idle
        speed = 0
        lostSince = nil
        lastPalm = nil
        curlHistory.removeAll()
    }

    // MARK: Private

    private mutating func handMissing(at t: Double, settings s: GestureSettings) -> [GestureEvent] {
        if lostSince == nil { lostSince = t }
        // A short dropout changes nothing (and fires nothing).
        guard let since = lostSince, t - since >= s.lostTimeout else { return [] }
        lastPalm = nil
        speed = 0
        curlHistory.removeAll()
        switch state {
        case .dragging:
            state = .idle
            return [.dragEnded]
        case .dictating:
            state = .idle
            return [.dictationEnded]
        case .scrolling:
            state = .idle
            return [.scrollEnded]
        case .cooldown(_, let until) where t < until:
            return []
        default:
            state = .idle
            return []
        }
    }

    private mutating func updateMotion(_ f: HandFeatures, at t: Double) {
        if let last = lastPalm, t > last.t {
            let v = length(f.palmCenter - last.p) / max(f.scale, 1e-4) / Float(t - last.t)
            speed = speed * 0.5 + v * 0.5
        } else if lastPalm == nil {
            speed = 0
        }
        lastPalm = (t, f.palmCenter, f.scale)
    }

    private mutating func updateCurlHistory(_ other: Float, at t: Double, window: Double) {
        curlHistory.append((t, other))
        curlHistory.removeAll { t - $0.t > window }
    }

    /// True when the other fingers' extension dropped sharply within the window.
    private func isClosing(_ s: GestureSettings) -> Bool {
        guard let current = curlHistory.last?.other, let peak = curlHistory.map(\.other).max() else { return false }
        return peak - current > s.closingDrop
    }
}
