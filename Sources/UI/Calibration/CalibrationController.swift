import Foundation
import Observation

/// Runs a `CalibrationSession` from live pipeline output and holds the result until it is saved.
/// While a session runs, the cursor stays still (AppState leaves it out of the pipeline config).
@MainActor
@Observable
final class CalibrationController {
    enum State: Equatable {
        case idle
        case running(CalibrationSession.Corner)
        case review(Calibration)
        case failed(String)
    }

    private(set) var state: State = .idle
    private(set) var progress: Double = 0
    private(set) var capturedCorners: [CalibrationSession.Corner: SIMD2<Float>] = [:]
    @ObservationIgnored private var session = CalibrationSession()

    var isRunning: Bool { if case .running = state { true } else { false } }

    func start() {
        session = CalibrationSession()
        capturedCorners = [:]
        progress = 0
        state = .running(.topLeft)
    }

    func cancel() {
        state = .idle
        progress = 0
        capturedCorners = [:]
    }

    func feed(_ sample: CursorSample?, at time: TimeInterval) {
        guard isRunning else { return }
        let outcome = session.add(sample?.filtered, at: sample?.timestamp ?? time)
        switch outcome {
        case .holding:
            break
        case .captured:
            capturedCorners = session.captured
            if let next = session.current { state = .running(next) }
        case .finished(let c):
            capturedCorners = session.captured
            state = .review(c)
        case .failed(let message):
            capturedCorners = session.captured
            state = .failed(message)
        }
        let p = session.progress
        if abs(p - progress) > 0.01 || p == 0 { progress = p }
    }

    /// Saves the reviewed result. Returns false if there is nothing to save.
    @discardableResult
    func save(into settings: SettingsStore) -> Bool {
        guard case .review(let c) = state else { return false }
        settings.calibration = c
        state = .idle
        capturedCorners = [:]
        return true
    }
}
