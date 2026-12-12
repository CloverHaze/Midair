import Foundation

/// The user's comfortable hand range, in user space. Mapped onto [0,1]² and then onto the screens.
struct Calibration: Sendable, Equatable, Codable {
    var minX: Float
    var minY: Float
    var maxX: Float
    var maxY: Float

    /// A reasonable range for a hand about an arm's length from a laptop camera.
    static let standard = Calibration(minX: 0.2, minY: 0.2, maxX: 0.8, maxY: 0.7)
    static let minimumSize: Float = 0.1

    var width: Float { maxX - minX }
    var height: Float { maxY - minY }
    var isValid: Bool { width >= Self.minimumSize && height >= Self.minimumSize }

    /// [0,1]² position inside the range; outside the range clamps to the edge.
    func normalize(_ p: SIMD2<Float>) -> SIMD2<Float> {
        guard isValid else { return Calibration.standard.normalize(p) }
        let u = (p - SIMD2(minX, minY)) / SIMD2(width, height)
        return u.clamped(lowerBound: .zero, upperBound: .one)
    }

    func insetBy(fraction f: Float) -> Calibration {
        Calibration(minX: minX + width * f, minY: minY + height * f, maxX: maxX - width * f, maxY: maxY - height * f)
    }
}

/// The four-corner calibration routine. Pure: feed it the filtered anchor and a time, it says what happened.
///
/// For each corner the hand must stay within `stillRadius` for `holdSeconds`. A corner must be at
/// least `minimumSeparation` away from the ones already captured, so holding still in one place
/// can't capture two corners. The result is insetted slightly so the screen edges are easy to reach.
struct CalibrationSession: Sendable {
    enum Corner: Int, CaseIterable, Sendable {
        case topLeft, topRight, bottomRight, bottomLeft

        var title: String {
            switch self {
            case .topLeft: "top left"
            case .topRight: "top right"
            case .bottomRight: "bottom right"
            case .bottomLeft: "bottom left"
            }
        }

        /// Where to point in the illustration (unit square, top-left origin).
        var unitPoint: SIMD2<Float> {
            switch self {
            case .topLeft: SIMD2(0, 0)
            case .topRight: SIMD2(1, 0)
            case .bottomRight: SIMD2(1, 1)
            case .bottomLeft: SIMD2(0, 1)
            }
        }
    }

    enum Outcome: Equatable, Sendable {
        case holding
        case captured(Corner)
        case finished(Calibration)
        case failed(String)
    }

    var holdSeconds: Double = 1.0
    var stillRadius: Float = 0.025
    var minimumSeparation: Float = 0.08
    var edgeInset: Float = 0.04

    private(set) var captured: [Corner: SIMD2<Float>] = [:]
    private(set) var current: Corner? = .topLeft
    private var window: [(t: Double, p: SIMD2<Float>)] = []

    init() {}

    /// 0...1 of the hold for the current corner.
    var progress: Double {
        guard let first = window.first, let last = window.last else { return 0 }
        return min(1, (last.t - first.t) / holdSeconds)
    }

    var isFinished: Bool { current == nil }

    mutating func add(_ point: SIMD2<Float>?, at time: Double) -> Outcome {
        guard let corner = current else { return .holding }
        guard let point else {
            window.removeAll()
            return .holding
        }
        if !window.isEmpty {
            let mean = window.map(\.p).reduce(.zero, +) / Float(window.count)
            if distance(point, mean) > stillRadius { window.removeAll() }
        }
        // Too close to an already-captured corner: don't start a hold here.
        if captured.values.contains(where: { distance($0, point) < minimumSeparation }) {
            window.removeAll()
            return .holding
        }
        window.append((time, point))
        guard progress >= 1 else { return .holding }

        captured[corner] = window.map(\.p).reduce(.zero, +) / Float(window.count)
        window.removeAll()
        let next = Corner(rawValue: corner.rawValue + 1)
        current = next
        guard next == nil else { return .captured(corner) }
        switch result() {
        case .success(let c): return .finished(c)
        case .failure(let e): return .failed(e.message)
        }
    }

    struct Failure: Error { var message: String }

    func result() -> Result<Calibration, Failure> {
        guard let tl = captured[.topLeft], let tr = captured[.topRight],
              let br = captured[.bottomRight], let bl = captured[.bottomLeft] else {
            return .failure(Failure(message: "Not all corners were captured."))
        }
        guard tl.x < tr.x, bl.x < br.x, tl.y < bl.y, tr.y < br.y else {
            return .failure(Failure(message: "The corners came out in the wrong order. Try again, following the highlighted corner."))
        }
        let c = Calibration(minX: (tl.x + bl.x) / 2, minY: (tl.y + tr.y) / 2,
                            maxX: (tr.x + br.x) / 2, maxY: (bl.y + br.y) / 2)
        guard c.isValid else {
            return .failure(Failure(message: "That range is too small. Move your hand a little further toward each corner."))
        }
        return .success(c.insetBy(fraction: edgeInset))
    }

    private func distance(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
        let d = a - b
        return (d * d).sum().squareRoot()
    }
}
