import Foundation

/// Caps Vision work even when the selected camera format cannot run at the requested FPS.
struct FramePacer {
    private let interval: Double
    private var nextFrame: Double?
    private var lastTimestamp: Double?

    init(framesPerSecond: Int) {
        interval = 1 / Double(max(1, framesPerSecond))
    }

    mutating func accepts(_ timestamp: Double) -> Bool {
        guard timestamp.isFinite else { return false }
        defer { lastTimestamp = timestamp }
        guard let deadline = nextFrame, let lastTimestamp, timestamp >= lastTimestamp else {
            nextFrame = timestamp + interval
            return true
        }
        // Allow small clock differences at exact hardware rates without halving throughput.
        guard timestamp + 0.001 >= deadline else { return false }
        nextFrame = max(deadline + interval, timestamp + interval * 0.5)
        return true
    }
}
