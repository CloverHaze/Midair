import Foundation
import CoreGraphics
@testable import Midair

/// A parametric hand for tests (DECISIONS D-006). Built in "hand space": a right hand, palm to the
/// camera, mirror view, wrist at the origin, wrist → middle knuckle = 1, y pointing down (so "up" is -y).
/// Fingers bend toward the camera and are projected orthographically, so curled fingers foreshorten
/// like they do in real camera images.
struct HandParams {
    enum Thumb {
        case open
        /// Tucked across the curled fingers (fist, peace).
        case tucked
        /// Sticking straight out from the side of the hand (thumbs up / sideways).
        case out
        /// Tip touching the index tip.
        case pinchIndex
    }

    /// Curl 0 (straight) … 1 (fully curled) for index, middle, ring, little.
    var curls: [Float] = [0.05, 0.05, 0.05, 0.05]
    var thumb: Thumb = .open
    /// Where the wrist is, in user space.
    var wrist = SIMD2<Float>(0.5, 0.78)
    /// Wrist → middle knuckle, as a fraction of image height.
    var size: Float = 0.2
    /// Clockwise rotation in the image, radians.
    var rotation: Float = 0
    /// Mirror the geometry (a left hand, or the back of a right hand toward the camera).
    var mirrored = false
    var chirality: Chirality = .right
    var aspect: Float = 4.0 / 3.0
    var confidence: Float = 0.9

    static let open = HandParams()
    static let fist = HandParams(curls: [1, 1, 1, 1], thumb: .tucked)
    static let pinch = HandParams(curls: [0.45, 0.05, 0.05, 0.05], thumb: .pinchIndex)
    static let peace = HandParams(curls: [0, 0, 1, 1], thumb: .tucked)
    static let thumbFist = HandParams(curls: [1, 1, 1, 1], thumb: .out)

    /// Fist with the thumb out, rotated so the thumb points along `angle` (image space, y down).
    static func thumb(pointing angle: Float, mirrored: Bool = false) -> HandParams {
        var p = thumbFist
        p.mirrored = mirrored
        p.rotation = 0
        let d = SyntheticHand.thumbDirection(p)
        p.rotation = angle - atan2(d.y, d.x)
        return p
    }
    static var thumbsUp: HandParams { thumb(pointing: -.pi / 2) }
    static var thumbLeft: HandParams { thumb(pointing: .pi) }
    /// A right hand can only point its thumb right with the back of the hand to the camera.
    static var thumbRight: HandParams { thumb(pointing: 0, mirrored: true) }
}

enum SyntheticHand {
    // Hand-space anatomy.
    static let mcp: [SIMD2<Float>] = [SIMD2(-0.32, -0.95), SIMD2(0, -1), SIMD2(0.28, -0.95), SIMD2(0.52, -0.85)]
    static let fan: [Float] = [-8, 0, 7, 15].map { $0 * .pi / 180 }
    static let segments: [[Float]] = [[0.45, 0.27, 0.22], [0.5, 0.3, 0.23], [0.46, 0.28, 0.22], [0.36, 0.22, 0.2]]
    static let maxFlex: [Float] = [80, 100, 70].map { $0 * .pi / 180 }
    static let thumbCMC = SIMD2<Float>(-0.22, -0.18)
    static let thumbLength: Float = 0.85

    /// The 21 hand-space points before mirroring/rotation/placement. `thumbTarget` overrides the thumb tip.
    static func handSpace(_ p: HandParams, thumbTarget: SIMD2<Float>? = nil) -> [SIMD2<Float>] {
        var pts = [SIMD2<Float>](repeating: .zero, count: 21)
        for f in 0..<4 {
            let dir = SIMD2(sin(fan[f]), -cos(fan[f]))
            var q = mcp[f]
            var phi: Float = 0
            let base = 5 + f * 4
            pts[base] = q
            for k in 0..<3 {
                phi += maxFlex[k] * p.curls[f]
                q += dir * segments[f][k] * cos(phi)
                pts[base + k + 1] = q
            }
        }
        let tip = thumbTarget ?? thumbTip(p, fingers: pts)
        let d = tip - thumbCMC
        let n = SIMD2(-d.y, d.x) / max(length(d), 1e-6)
        let bendSide: Float = n.x < 0 ? 1 : -1 // bow the thumb outward
        pts[1] = thumbCMC
        pts[2] = thumbCMC + d * 0.4 + n * 0.06 * bendSide
        pts[3] = thumbCMC + d * 0.72 + n * 0.04 * bendSide
        pts[4] = tip
        return pts
    }

    static func thumbTip(_ p: HandParams, fingers pts: [SIMD2<Float>]) -> SIMD2<Float> {
        switch p.thumb {
        case .open: thumbCMC + normalize(SIMD2(-0.75, -0.65)) * thumbLength
        case .tucked: SIMD2(0.0, -0.62)
        case .out: thumbCMC + normalize(SIMD2(-1, -0.35)) * thumbLength
        case .pinchIndex: pts[8] + SIMD2(-0.03, 0.02)
        }
    }

    /// Hand space → user space.
    static func place(_ h: [SIMD2<Float>], _ p: HandParams) -> [SIMD2<Float>] {
        let (s, c) = (sin(p.rotation), cos(p.rotation))
        let wristIso = SIMD2(p.wrist.x * p.aspect, p.wrist.y)
        return h.map { q in
            let m = SIMD2(p.mirrored ? -q.x : q.x, q.y) * p.size
            let r = SIMD2(m.x * c - m.y * s, m.x * s + m.y * c) + wristIso
            return SIMD2(r.x / p.aspect, r.y)
        }
    }

    static func frame(_ p: HandParams, t: Double = 0, jitter: Float = 0, rng: inout SeededRandom) -> HandFrame {
        var pts = place(handSpace(p), p)
        if jitter > 0 { pts = pts.map { $0 + SIMD2(rng.next(jitter), rng.next(jitter)) } }
        return HandFrame(points: pts, chirality: p.chirality, confidence: p.confidence, timestamp: t, aspect: p.aspect)
    }

    static func frame(_ p: HandParams, t: Double = 0) -> HandFrame {
        var rng = SeededRandom(seed: 1)
        return frame(p, t: t, rng: &rng)
    }

    /// Thumb MP → tip direction in aspect-corrected image space.
    static func thumbDirection(_ p: HandParams) -> SIMD2<Float> {
        let pts = place(handSpace(p), p).map { SIMD2($0.x * p.aspect, $0.y) }
        return pts[4] - pts[2]
    }

    /// Moves the hand so its index knuckle (the cursor anchor) sits at `anchor`.
    static func with(_ p: HandParams, anchorAt anchor: SIMD2<Float>) -> HandParams {
        var q = p
        let a = place(handSpace(p), p)[CursorAnchor.landmark]
        q.wrist += anchor - a
        return q
    }

    // MARK: Sequences

    struct Key {
        var t: Double
        /// nil = hand not visible.
        var params: HandParams?
    }

    /// 30 fps frames from `start` to the last key, interpolating curls, thumb tip, placement and
    /// rotation linearly between keys. Gaps (nil keys) produce nil frames until the next key.
    static func sequence(_ keys: [Key], fps: Double = 30, jitter: Float = 0.0015, start: Double = 0,
                         seed: UInt64 = 7) -> [(t: Double, frame: HandFrame?)] {
        var rng = SeededRandom(seed: seed)
        var out: [(Double, HandFrame?)] = []
        guard let end = keys.last?.t else { return [] }
        var t = start
        while t <= end + 1e-9 {
            let i = keys.lastIndex { $0.t <= t + 1e-9 } ?? 0
            let a = keys[i], b = keys[min(i + 1, keys.count - 1)]
            if let pa = a.params {
                // Toward the next key's pose; if the next key is "no hand", hold this pose until then.
                let pb = b.params ?? pa
                let u = b.t > a.t ? Float((t - a.t) / (b.t - a.t)) : 0
                out.append((t, lerpFrame(pa, pb, u, t: t, jitter: jitter, rng: &rng)))
            } else {
                out.append((t, nil))
            }
            t += 1 / fps
        }
        return out
    }

    static func lerpFrame(_ a: HandParams, _ b: HandParams, _ u: Float, t: Double, jitter: Float,
                          rng: inout SeededRandom) -> HandFrame {
        var p = a
        p.curls = zip(a.curls, b.curls).map { $0 + ($1 - $0) * u }
        p.wrist = a.wrist + (b.wrist - a.wrist) * u
        p.rotation = a.rotation + (b.rotation - a.rotation) * u
        p.size = a.size + (b.size - a.size) * u
        let tipA = thumbTip(a, fingers: handSpace(a))
        let tipB = thumbTip(b, fingers: handSpace(b))
        var pts = place(handSpace(p, thumbTarget: tipA + (tipB - tipA) * u), p)
        if jitter > 0 { pts = pts.map { $0 + SIMD2(rng.next(jitter), rng.next(jitter)) } }
        return HandFrame(points: pts, chirality: p.chirality, confidence: p.confidence, timestamp: t, aspect: p.aspect)
    }

    /// Same pose held from t0 to t1, optionally drifting by `move` (user space) over the hold.
    static func hold(_ p: HandParams, from t0: Double, to t1: Double, move: SIMD2<Float> = .zero) -> [Key] {
        var end = p
        end.wrist += move
        return [Key(t: t0, params: p), Key(t: t1, params: end)]
    }
}

/// Deterministic noise so tests never flake.
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 6364136223846793005 &+ 1442695040888963407 }
    /// Uniform in -amplitude…amplitude.
    mutating func next(_ amplitude: Float) -> Float {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        let unit = Float(state >> 40) / Float(1 << 24)
        return (unit * 2 - 1) * amplitude
    }
}

private func normalize(_ v: SIMD2<Float>) -> SIMD2<Float> { v / max(length(v), 1e-6) }

/// Runs frames through features → rules → state machine and collects events.
struct GestureRun {
    var machine = GestureStateMachine()
    var settings = GestureSettings()
    var events: [(t: Double, event: GestureEvent)] = []
    var states: [GestureState] = []
    var minimumConfidence: Float = 0.5

    mutating func feed(_ frames: [(t: Double, frame: HandFrame?)]) {
        for (t, f) in frames {
            let usable = f.flatMap { $0.confidence >= minimumConfidence ? $0 : nil }
            let features = usable.flatMap(FeatureExtractor.extract)
            let e = machine.step(GestureInput(timestamp: t, features: features, scores: features.map(RuleClassifier.scores)),
                                 settings: settings)
            events += e.map { (t, $0) }
            states.append(machine.state)
        }
    }

    var kinds: [GestureEvent] { events.map(\.event) }
    func count(_ e: GestureEvent) -> Int { kinds.filter { $0 == e }.count }
}

/// Records what would have been posted to the system.
final class RecordingEventPoster: EventPoster, @unchecked Sendable {
    enum Posted: Equatable {
        case move(CGPoint, dragging: Bool)
        case button(down: Bool, CGPoint, count: Int)
        case scroll(dx: Int32, dy: Int32, ScrollPhase)
        case key(CGKeyCode, CGEventFlags)
    }

    private let lock = NSLock()
    private var _events: [Posted] = []
    var location = CGPoint(x: 100, y: 100)

    var events: [Posted] { lock.withLock { _events } }
    var moves: [CGPoint] { events.compactMap { if case .move(let p, _) = $0 { p } else { nil } } }
    var buttons: [(down: Bool, point: CGPoint, count: Int)] {
        events.compactMap { if case .button(let d, let p, let c) = $0 { (d, p, c) } else { nil } }
    }
    var scrolls: [(dx: Int32, dy: Int32, phase: ScrollPhase)] {
        events.compactMap { if case .scroll(let x, let y, let ph) = $0 { (x, y, ph) } else { nil } }
    }
    var keys: [(CGKeyCode, CGEventFlags)] {
        events.compactMap { if case .key(let k, let f) = $0 { (k, f) } else { nil } }
    }

    func moveCursor(to point: CGPoint, dragging: Bool) { lock.withLock { _events.append(.move(point, dragging: dragging)) } }
    func mouseButton(down: Bool, at point: CGPoint, clickCount: Int) {
        lock.withLock { _events.append(.button(down: down, point, count: clickCount)) }
    }
    func scroll(dx: Int32, dy: Int32, phase: ScrollPhase) { lock.withLock { _events.append(.scroll(dx: dx, dy: dy, phase)) } }
    func key(_ code: CGKeyCode, flags: CGEventFlags) { lock.withLock { _events.append(.key(code, flags)) } }
    func currentLocation() -> CGPoint { location }

    /// True if the button was never pressed twice without a release, and is up at the end.
    var buttonsBalanced: Bool {
        var down = false
        for b in buttons {
            if b.down == down { return false }
            down = b.down
        }
        return !down
    }
}
