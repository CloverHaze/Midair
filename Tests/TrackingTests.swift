import XCTest
import CoreVideo
@testable import Midair

final class HandFrameFixtureTests: XCTestCase {
    private func frame(t: Double, x: Float = 0.5) -> HandFrame {
        HandFrame(points: (0..<21).map { SIMD2(x, Float($0) / 20) }, chirality: .right, confidence: 0.9, timestamp: t)
    }

    func testFixtureRoundTripRebasesTime() throws {
        let frames = [frame(t: 1000.0), frame(t: 1000.0333, x: 0.6), frame(t: 1000.1)]
        let decoded = try FixtureRecorder.decode(FixtureRecorder.encode(frames))
        XCTAssertEqual(decoded.count, 3)
        XCTAssertEqual(decoded[0].timestamp, 0)
        XCTAssertEqual(decoded[1].timestamp, 0.033, accuracy: 1e-9)
        XCTAssertEqual(decoded[2].timestamp, 0.1, accuracy: 1e-9)
        XCTAssertEqual(decoded[1].points, frames[1].points)
        XCTAssertEqual(decoded[1].chirality, .right)
    }

    /// The documented format: [{t, points:[[x,y]×21], chirality, confidence}].
    func testDecodesPlanFormatWithoutPointConfidence() throws {
        let points = (0..<21).map { "[\(Double($0) / 20), 0.5]" }.joined(separator: ",")
        let json = #"[{"t": 0, "points": [\#(points)], "chirality": "left", "confidence": 0.8}]"#
        let frames = try FixtureRecorder.decode(Data(json.utf8))
        XCTAssertEqual(frames.first?.chirality, .left)
        XCTAssertEqual(frames.first?.pointConfidences, Array(repeating: 1, count: 21))
        XCTAssertEqual(frames.first?.points[20], SIMD2(1, 0.5))
    }

    func testEncodedJSONUsesDocumentedKeys() throws {
        let object = try JSONSerialization.jsonObject(with: FixtureRecorder.encode([frame(t: 5)])) as? [[String: Any]]
        let keys = Set(object?.first?.keys ?? [:].keys)
        XCTAssertEqual(keys, ["t", "points", "chirality", "confidence", "pointConfidence", "aspect"])
        XCTAssertEqual((object?.first?["points"] as? [[Double]])?.count, 21)
    }

    func testRejectsWrongPointCount() {
        let json = #"[{"t": 0, "points": [[0.1, 0.2]], "confidence": 1}]"#
        XCTAssertThrowsError(try FixtureRecorder.decode(Data(json.utf8)))
    }

    func testLabelSanitizing() {
        XCTAssertEqual(FixtureRecorder.sanitize("Thumbs Up!"), "thumbs_up")
        XCTAssertEqual(FixtureRecorder.sanitize("../../etc"), "etc")
        XCTAssertEqual(FixtureRecorder.sanitize("  "), "unlabeled")
    }

    @MainActor
    func testRecorderSkipsMissingHandsAndSavesToLabelFolder() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "midair-fixtures-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let recorder = FixtureRecorder(directory: dir)
        recorder.label = "pinch"
        recorder.append(frame(t: 0)) // not recording yet: ignored
        recorder.start()
        recorder.append(frame(t: 1))
        recorder.append(nil)
        recorder.append(frame(t: 1.05))
        let url = try XCTUnwrap(recorder.stopAndSave())
        XCTAssertEqual(url.deletingLastPathComponent().lastPathComponent, "pinch")
        XCTAssertEqual(try FixtureRecorder.decode(Data(contentsOf: url)).count, 2)
        XCTAssertFalse(recorder.isRecording)
    }

    @MainActor
    func testRecorderSavesNothingWithoutFrames() {
        let recorder = FixtureRecorder(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        recorder.start()
        XCTAssertNil(recorder.stopAndSave())
        XCTAssertNotNil(recorder.lastError)
    }
}

final class MetricsTests: XCTestCase {
    func testSteady30fps() {
        var m = MetricsAccumulator(smoothing: 0.2)
        for i in 0..<120 {
            m.record(timestamp: Double(i) / 30, visionSeconds: 0.010, pipelineSeconds: 0.025)
        }
        XCTAssertEqual(m.snapshot.fps, 30, accuracy: 0.01)
        XCTAssertEqual(m.snapshot.visionMilliseconds, 10, accuracy: 0.01)
        XCTAssertEqual(m.snapshot.pipelineMilliseconds, 25, accuracy: 0.01)
    }

    func testLongGapResetsFrameRate() {
        var m = MetricsAccumulator(smoothing: 0.5)
        for i in 0..<10 { m.record(timestamp: Double(i) / 30, visionSeconds: 0.01, pipelineSeconds: 0.02) }
        m.record(timestamp: 100, visionSeconds: 0.01, pipelineSeconds: 0.02)
        XCTAssertEqual(m.snapshot.fps, 0, "a gap over a second must not drag the average down")
        m.record(timestamp: 100 + 1.0 / 15, visionSeconds: 0.01, pipelineSeconds: 0.02)
        XCTAssertEqual(m.snapshot.fps, 15, accuracy: 0.01)
    }

    func testNonsenseLatencyIgnored() {
        var m = MetricsAccumulator()
        m.record(timestamp: 0, visionSeconds: 0.01, pipelineSeconds: 0.03)
        m.record(timestamp: 1.0 / 30, visionSeconds: 0.01, pipelineSeconds: -5)
        m.record(timestamp: 2.0 / 30, visionSeconds: 0.01, pipelineSeconds: 40)
        XCTAssertEqual(m.snapshot.pipelineMilliseconds, 30, accuracy: 0.01)
    }

    func testEstimatedEndToEnd() {
        let s = MetricsSnapshot(fps: 30, visionMilliseconds: 10, pipelineMilliseconds: 30)
        // 30 + 16.67 (half of 33.3) + 16.67 (60 Hz)
        XCTAssertEqual(s.estimatedEndToEndMilliseconds(displayRefreshHz: 60), 63.33, accuracy: 0.01)
        XCTAssertEqual(MetricsSnapshot.zero.estimatedEndToEndMilliseconds(displayRefreshHz: 60), 0)
    }
}

final class PipelinePlumbingTests: XCTestCase {
    func testMailboxDeliversEverythingInOrderOnMain() {
        let done = expectation(description: "all delivered")
        let received = OSAllocatedUnfairLockBox([Int]())
        let mailbox = MainActorMailbox<Int> { batch in
            MainActor.assertIsolated()
            received.value += batch
            if received.value.count == 500 { done.fulfill() }
        }
        DispatchQueue.global().async {
            for i in 0..<500 { mailbox.post(i) }
        }
        wait(for: [done], timeout: 5)
        XCTAssertEqual(received.value, Array(0..<500))
    }

    /// Privacy: what leaves the pipeline contains no image data.
    func testPipelineOutputCarriesNoImages() {
        let out = PipelineOutput(hand: nil, metrics: .zero, imageSize: .zero)
        let imageTypes = ["CVBuffer", "CVPixelBuffer", "CMSampleBuffer", "CGImage", "NSImage", "CIImage", "Data"]
        func check(_ value: Any, path: String) {
            for child in Mirror(reflecting: value).children {
                let typeName = String(describing: type(of: child.value))
                XCTAssertFalse(imageTypes.contains { typeName.contains($0) }, "\(path).\(child.label ?? "?") is \(typeName)")
            }
        }
        check(out, path: "PipelineOutput")
        check(HandFrame(points: Array(repeating: .zero, count: 21), chirality: .left, confidence: 1, timestamp: 0), path: "HandFrame")
    }
}
