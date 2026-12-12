import CoreGraphics

/// Moves the cursor to the mapped point, skipping sub-point moves so a still hand posts nothing.
/// Not thread-safe: owned by `TrackingPipeline` and used on its queue.
final class CursorController {
    private let poster: EventPoster
    private(set) var lastPosted: CGPoint?
    var minimumMove: CGFloat = 0.5

    init(poster: EventPoster) {
        self.poster = poster
    }

    func move(to p: CGPoint, dragging: Bool = false) {
        if let last = lastPosted, hypot(p.x - last.x, p.y - last.y) < minimumMove { return }
        poster.moveCursor(to: p, dragging: dragging)
        lastPosted = p
    }

    /// Where clicks should land: the last point Midair put the cursor, or wherever it is now.
    var location: CGPoint { lastPosted ?? poster.currentLocation() }

    func reset() { lastPosted = nil }
}
