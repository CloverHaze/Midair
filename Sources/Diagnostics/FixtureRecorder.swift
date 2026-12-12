import Foundation
import AppKit
import Observation

/// Records live `HandFrame`s to JSON fixtures for tests (landmark coordinates only, never images).
/// Files go to ~/Library/Application Support/Midair/Fixtures/<label>/<date>.json.
@MainActor
@Observable
final class FixtureRecorder {
    /// Suggested labels: the gestures plus `near_miss` for things that must not trigger.
    static let suggestedLabels = ["open", "pinch", "fist", "thumb_left", "thumb_right", "thumbs_up", "peace", "near_miss"]
    static let maxSeconds: TimeInterval = 30

    var label = "pinch"
    private(set) var isRecording = false
    private(set) var frames: [HandFrame] = []
    private(set) var startedAt: Date?
    private(set) var lastSavedURL: URL?
    private(set) var lastError: String?

    @ObservationIgnored private let directory: URL

    init(directory: URL = FixtureRecorder.defaultDirectory) {
        self.directory = directory
    }

    static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "Midair/Fixtures", directoryHint: .isDirectory)
    }

    func start() {
        frames = []
        lastError = nil
        startedAt = Date()
        isRecording = true
    }

    /// Frames without a hand are skipped; gaps in `t` show where the hand was lost.
    func append(_ frame: HandFrame?) {
        guard isRecording, let frame else { return }
        frames.append(frame)
        if let first = frames.first, frame.timestamp - first.timestamp >= Self.maxSeconds { stopAndSave() }
    }

    func cancel() {
        isRecording = false
        frames = []
        startedAt = nil
    }

    @discardableResult
    func stopAndSave() -> URL? {
        guard isRecording else { return nil }
        isRecording = false
        startedAt = nil
        guard !frames.isEmpty else {
            lastError = "No hand was seen, so nothing was saved."
            return nil
        }
        do {
            let name = Self.sanitize(label)
            let folder = directory.appending(path: name, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let stamp = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false)
                .dateSeparator(.dash).timeSeparator(.omitted).dateTimeSeparator(.standard))
            let url = folder.appending(path: "\(name)-\(stamp).json")
            try Self.encode(frames).write(to: url, options: .atomic)
            lastSavedURL = url
            lastError = nil
            return url
        } catch {
            lastError = "Couldn't save: \(error.localizedDescription)"
            return nil
        }
    }

    func revealLastSaved() {
        if let url = lastSavedURL {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            NSWorkspace.shared.open(directory)
        }
    }

    // MARK: Pure helpers (tested)

    /// Fixture JSON: an array of frames with `t` rebased so the first frame is 0.
    nonisolated static func encode(_ frames: [HandFrame]) throws -> Data {
        let t0 = frames.first?.timestamp ?? 0
        let rebased = frames.map { f -> HandFrame in
            var f = f
            f.timestamp = ((f.timestamp - t0) * 1000).rounded() / 1000
            return f
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(rebased)
    }

    nonisolated static func decode(_ data: Data) throws -> [HandFrame] {
        try JSONDecoder().decode([HandFrame].self, from: data)
    }

    nonisolated static func sanitize(_ label: String) -> String {
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789_")
        let s = String(label.lowercased().map { allowed.contains($0) ? $0 : "_" })
        let trimmed = s.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return trimmed.isEmpty ? "unlabeled" : trimmed
    }
}
