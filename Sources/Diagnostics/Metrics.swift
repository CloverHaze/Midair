import Foundation

/// Live performance numbers, averaged.
struct MetricsSnapshot: Sendable, Equatable {
    var fps: Double = 0
    var visionMilliseconds: Double = 0
    /// Frame timestamp → end of processing (includes capture delivery).
    var pipelineMilliseconds: Double = 0

    static let zero = MetricsSnapshot()

    /// pipeline + half a frame interval (average wait for the next frame) + one display refresh.
    func estimatedEndToEndMilliseconds(displayRefreshHz: Double) -> Double {
        guard fps > 0 else { return 0 }
        let halfFrame = 500 / fps
        let display = 1000 / max(displayRefreshHz, 1)
        return pipelineMilliseconds + halfFrame + display
    }
}

/// Exponential moving averages over per-frame measurements. Pure; used on the pipeline queue.
struct MetricsAccumulator: Sendable {
    var smoothing: Double = 0.1
    /// Gaps longer than this (camera restart, sleep) reset the frame-interval average.
    var maxFrameGap: Double = 1.0

    private var lastTimestamp: Double?
    private var averageInterval: Double?
    private var averageVision: Double?
    private var averagePipeline: Double?

    init(smoothing: Double = 0.1) { self.smoothing = smoothing }

    mutating func record(timestamp: Double, visionSeconds: Double, pipelineSeconds: Double) {
        if let last = lastTimestamp {
            let dt = timestamp - last
            if dt > 0, dt <= maxFrameGap {
                averageInterval = ema(averageInterval, dt)
            } else if dt > maxFrameGap {
                averageInterval = nil
            }
        }
        lastTimestamp = timestamp
        averageVision = ema(averageVision, visionSeconds)
        // Ignore nonsense latency (clock mismatch); keep the last good average.
        if pipelineSeconds >= 0, pipelineSeconds < 1 {
            averagePipeline = ema(averagePipeline, pipelineSeconds)
        }
    }

    mutating func reset() { self = MetricsAccumulator(smoothing: smoothing) }

    var snapshot: MetricsSnapshot {
        MetricsSnapshot(
            fps: averageInterval.map { 1 / $0 } ?? 0,
            visionMilliseconds: (averageVision ?? 0) * 1000,
            pipelineMilliseconds: (averagePipeline ?? 0) * 1000
        )
    }

    private func ema(_ current: Double?, _ sample: Double) -> Double {
        guard let current else { return sample }
        return current + smoothing * (sample - current)
    }
}
