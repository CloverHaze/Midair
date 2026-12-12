import Observation
import QuartzCore

@MainActor
@Observable
final class SampleRecorder {
    private(set) var label: TrainingLabel?
    private(set) var seconds: Int = 0
    private(set) var countingDown = false
    private(set) var frameCount = 0
    @ObservationIgnored private var frames: [LandmarkSample] = []
    @ObservationIgnored private var session = UUID()
    @ObservationIgnored private var startedAt = Double.infinity
    @ObservationIgnored private var lastTimestamp = -Double.infinity
    @ObservationIgnored private var task: Task<Void, Never>?

    var isRunning: Bool { label != nil }

    func start(_ label: TrainingLabel, completion: @escaping ([LandmarkSample]) -> Void) {
        cancel()
        self.label = label
        session = UUID()
        countingDown = true
        seconds = 3
        task = Task {
            let clock = ContinuousClock()
            let beginning = clock.now
            do {
                for tick in 1...7 {
                    try await clock.sleep(until: beginning.advanced(by: .seconds(tick)))
                    if tick == 3 {
                        startedAt = CACurrentMediaTime()
                        countingDown = false
                    }
                    seconds = tick < 3 ? 3 - tick : 7 - tick
                }
                let captured = frames
                cancel()
                completion(captured)
            } catch { return }
        }
    }

    func append(_ frame: HandFrame?) {
        guard let frame, let label, frame.timestamp >= startedAt, frame.timestamp < startedAt + 4,
              frame.timestamp - lastTimestamp >= 0.045, frame.confidence >= 0.65,
              frame.pointConfidences.allSatisfy({ $0 >= 0.25 }) else { return }
        let sample = LandmarkSample(frame: frame, label: label, sessionID: session)
        guard sample.features != nil else { return }
        frames.append(sample)
        frameCount = frames.count
        lastTimestamp = frame.timestamp
    }

    func cancel() {
        task?.cancel()
        task = nil
        label = nil
        seconds = 0
        frameCount = 0
        countingDown = false
        frames = []
        startedAt = .infinity
        lastTimestamp = -.infinity
    }
}
