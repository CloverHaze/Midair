import Foundation

/// One Euro filter (Casiez, Roussel & Vogel, CHI 2012) for a 2D point.
/// Heavy smoothing when the hand is still (no jitter), light smoothing when it moves fast (no lag).
/// The cutoff adapts to the speed magnitude, so both axes are smoothed alike.
struct OneEuroFilter2D: Sendable {
    struct Parameters: Sendable, Equatable, Codable {
        /// Hz. Lower = steadier when still, but laggier at slow speeds.
        var minCutoff: Double = 1.0
        /// How fast the cutoff rises with speed (per unit/s). Higher = less lag when moving fast.
        var beta: Double = 10
        /// Hz. Cutoff for the speed estimate itself.
        var derivativeCutoff: Double = 1.0
    }

    /// A gap longer than this (seconds) restarts the filter instead of smoothing across it.
    var resetGap: Double = 0.25

    private var last: SIMD2<Double>?
    private var lastSpeed: SIMD2<Double> = .zero
    private var lastTime: Double?

    init() {}

    mutating func reset() {
        last = nil
        lastSpeed = .zero
        lastTime = nil
    }

    mutating func filter(_ value: SIMD2<Float>, at time: Double, parameters p: Parameters) -> SIMD2<Float> {
        let x = SIMD2<Double>(Double(value.x), Double(value.y))
        guard let prev = last, let prevTime = lastTime else {
            return start(x, time)
        }
        let dt = time - prevTime
        if dt > resetGap { return start(x, time) }
        guard dt > 0 else { return SIMD2<Float>(prev) } // duplicate or out-of-order frame

        let speed = (x - prev) / dt
        let aD = Self.alpha(cutoff: p.derivativeCutoff, dt: dt)
        let smoothSpeed = aD * speed + (1 - aD) * lastSpeed
        let magnitude = (smoothSpeed * smoothSpeed).sum().squareRoot()
        let cutoff = p.minCutoff + p.beta * magnitude
        let a = Self.alpha(cutoff: cutoff, dt: dt)
        let out = a * x + (1 - a) * prev

        last = out
        lastSpeed = smoothSpeed
        lastTime = time
        return SIMD2<Float>(out)
    }

    private mutating func start(_ x: SIMD2<Double>, _ time: Double) -> SIMD2<Float> {
        last = x
        lastSpeed = .zero
        lastTime = time
        return SIMD2<Float>(x)
    }

    static func alpha(cutoff: Double, dt: Double) -> Double {
        let tau = 1 / (2 * Double.pi * max(cutoff, 1e-6))
        return 1 / (1 + tau / dt)
    }
}
