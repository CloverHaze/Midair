import CoreGraphics
import Foundation

/// Mouse buttons. Guarantees a down is always followed by exactly one up (never stuck down,
/// never two downs). Not thread-safe: owned by `TrackingPipeline`.
final class ClickDragController {
    private let poster: EventPoster
    private(set) var isDown = false
    private var lastClick: (t: Double, p: CGPoint, count: Int)?

    var doubleClickInterval: Double = 0.5
    /// Two clicks further apart than this (points) are not a double-click.
    var doubleClickDistance: CGFloat = 6

    init(poster: EventPoster) {
        self.poster = poster
    }

    func click(at p: CGPoint, time: Double) {
        if isDown { release(at: p) }
        var count = 1
        if let last = lastClick, time - last.t <= doubleClickInterval,
           hypot(p.x - last.p.x, p.y - last.p.y) <= doubleClickDistance {
            count = min(last.count + 1, 3)
        }
        poster.mouseButton(down: true, at: p, clickCount: count)
        poster.mouseButton(down: false, at: p, clickCount: count)
        lastClick = (time, p, count)
    }

    func beginDrag(at p: CGPoint) {
        guard !isDown else { return }
        poster.mouseButton(down: true, at: p, clickCount: 1)
        isDown = true
        lastClick = nil
    }

    func release(at p: CGPoint) {
        guard isDown else { return }
        poster.mouseButton(down: false, at: p, clickCount: 1)
        isDown = false
    }
}
