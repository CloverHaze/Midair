import Foundation

/// Fist scrolling: hand movement becomes pixel scrolling, like grabbing the page, with momentum
/// after letting go. Not thread-safe: owned by `TrackingPipeline`.
final class ScrollController {
    private let poster: EventPoster

    /// Pixels per user-space unit of hand movement.
    var gain: Double = 4000
    /// Flips both axes (for people who prefer the opposite of "grab the page").
    var reversed = false
    /// Momentum decay time constant (seconds), and speeds (px/s) below which momentum stops or never starts.
    var momentumEnabled = true {
        didSet { if !momentumEnabled { stopMomentum() } }
    }
    var momentumTau: Double = 0.35
    var momentumMinimum: Double = 60

    private(set) var isScrolling = false
    private var lastAnchor: SIMD2<Float>?
    private var lastTime: Double?
    private var velocity = SIMD2<Double>.zero
    private var remainder = SIMD2<Double>.zero
    private var momentum: (v: SIMD2<Double>, t: Double, started: Bool)?

    var isCoasting: Bool { momentum != nil }

    init(poster: EventPoster) {
        self.poster = poster
    }

    func begin(anchor: SIMD2<Float>, time: Double) {
        stopMomentum()
        isScrolling = true
        lastAnchor = anchor
        lastTime = time
        velocity = .zero
        remainder = .zero
        poster.scroll(dx: 0, dy: 0, phase: .began)
    }

    func update(anchor: SIMD2<Float>, time: Double) {
        guard isScrolling, let last = lastAnchor, let lt = lastTime, time > lt else { return }
        let sign: Double = reversed ? -1 : 1
        let delta = SIMD2<Double>(Double(anchor.x - last.x), Double(anchor.y - last.y)) * gain * sign
        lastAnchor = anchor
        lastTime = time
        velocity = velocity * 0.6 + (delta / (time - lt)) * 0.4
        post(delta, phase: .changed)
    }

    func end(time: Double) {
        guard isScrolling else { return }
        isScrolling = false
        poster.scroll(dx: 0, dy: 0, phase: .ended)
        let speed = (velocity * velocity).sum().squareRoot()
        if momentumEnabled && speed >= momentumMinimum { momentum = (velocity, time, false) }
        lastAnchor = nil
    }

    /// Call every frame: advances momentum.
    func tick(time: Double) {
        guard var m = momentum, time > m.t else { return }
        let dt = time - m.t
        m.v *= exp(-dt / momentumTau)
        let speed = (m.v * m.v).sum().squareRoot()
        if speed < momentumMinimum {
            stopMomentum()
            return
        }
        post(m.v * dt, phase: m.started ? .momentum : .momentumBegan)
        m.started = true
        m.t = time
        momentum = m
    }

    /// Stops everything: closes an open scroll gesture and ends momentum.
    func cancel(time: Double) {
        if isScrolling {
            isScrolling = false
            poster.scroll(dx: 0, dy: 0, phase: .ended)
        }
        stopMomentum()
        lastAnchor = nil
    }

    private func stopMomentum() {
        guard let m = momentum else { return }
        momentum = nil
        if m.started { poster.scroll(dx: 0, dy: 0, phase: .momentumEnded) }
    }

    /// Posts whole pixels and carries the fraction to the next event, so slow scrolls still move.
    private func post(_ delta: SIMD2<Double>, phase: ScrollPhase) {
        let total = delta + remainder
        let whole = total.rounded(.towardZero)
        remainder = total - whole
        poster.scroll(dx: Int32(clamping: Int(whole.x)), dy: Int32(clamping: Int(whole.y)), phase: phase)
    }
}
