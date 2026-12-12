import Foundation
import CoreMedia
import CoreVideo
import CoreGraphics
import QuartzCore
import os

/// Everything the pipeline needs from settings and the screen layout. A `Sendable` snapshot,
/// replaced from the main actor whenever something changes.
struct PipelineConfig: Sendable, Equatable {
    /// Frames whose hand confidence is below this count as "no hand".
    var minimumHandConfidence: Float = 0.5
    var handPreference: TrackingHand = .either
    var filter = OneEuroFilter2D.Parameters()
    var calibration = Calibration.standard
    var screens = ScreenLayout.fallback
    /// Whether Midair acts on the system (cursor, clicks, scrolling, keys). False when cursor
    /// control is off, while calibrating, and in Gestures test mode. Recognition still runs.
    var driveInput = true
    var gestures = GestureSettings()
    /// Pixels per user-space unit of fist movement.
    var scrollGain: Double = 4000
    var reverseScroll = false
    var scrollMomentumEnabled = true
    var scrollMomentumTau = 0.35
    var scrollMomentumMinimum = 60.0
    var doubleClickInterval: Double = 0.5
    /// A held pinch over a text field dictates instead of dragging.
    var dictationEnabled = true
    var tutorialStage: TutorialStage?
    var simulateTextInput = false
    var personalModel: PersonalClassifier?
    var personalInfluence: Float = 0
}

/// The landmark that drives the cursor. The index knuckle (MCP) barely moves when you pinch,
/// so the cursor doesn't jump at the start of a click (DECISIONS D-020).
enum CursorAnchor {
    static let landmark = 5
}

/// Where the cursor anchor is at each stage, for Debug and calibration.
struct CursorSample: Sendable, Equatable {
    /// User space, straight from Vision.
    var raw: SIMD2<Float>
    /// User space, after the One Euro filter.
    var filtered: SIMD2<Float>
    /// [0,1]² inside the calibrated range.
    var normalized: SIMD2<Float>
    /// CG global coordinates.
    var screen: CGPoint
    var timestamp: TimeInterval
}

/// What one processed camera frame produces. Contains no image data.
struct PipelineOutput: Sendable {
    /// The primary (most confident) hand, if any passed the confidence threshold.
    var hand: HandFrame?
    var cursor: CursorSample?
    var scores: GestureScores?
    var ruleScores: GestureScores?
    var personalProbabilities: [Float]?
    var state: GestureState = .idle
    var events: [GestureEvent] = []
    var droveInput = false
    var tutorialStage: TutorialStage?
    /// Where Midair actually put the system cursor (nil when it isn't driving it).
    var cursorLocation: CGPoint?
    var metrics: MetricsSnapshot
    /// Pixel size of the camera frame, for drawing overlays at the right aspect ratio.
    var imageSize: CGSize
}

/// Per-frame work: Vision → user space → features → rule scores → state machine → actions,
/// and filter → calibration → screen for the cursor. (Phase 8 adds the personal classifier.)
///
/// Confined to `queue`, which is also the camera's sample-buffer queue, so every call runs serially
/// there and the per-frame state needs no locks (DECISIONS D-016). Only `config` is shared.
final class TrackingPipeline: @unchecked Sendable {
    let queue: DispatchQueue = {
        let q = DispatchQueue(label: "io.github.midair.pipeline", qos: .userInteractive)
        q.setSpecific(key: TrackingPipeline.queueKey, value: true)
        return q
    }()

    private let configBox: OSAllocatedUnfairLockBox<PipelineConfig>
    var config: PipelineConfig {
        get { configBox.value }
        set { configBox.value = newValue }
    }

    private let tracker = HandTracker(maximumHands: 1)
    private var metrics = MetricsAccumulator()
    private var filter = OneEuroFilter2D()
    private let poster: EventPoster
    private let cursor: CursorController
    private let clicker: ClickDragController
    private let scroller: ScrollController
    private var machine = GestureStateMachine()
    private var mapper: ScreenMapper?
    private let deliver: @Sendable (PipelineOutput) -> Void
    /// "Is there a text field at this point?" (Accessibility). Asked once per pinch.
    private let textFieldProbe: @Sendable (CGPoint) -> Bool
    private var pinchOverText = false
    private var wasDriving: Bool?
    private var previousTutorialStage: TutorialStage?
    private var previousFrameTime: TimeInterval?

    init(config: PipelineConfig = PipelineConfig(), poster: EventPoster = CGEventPoster(),
         textFieldProbe: @escaping @Sendable (CGPoint) -> Bool = { AXFocus.isTextInput(at: $0) },
         deliver: @escaping @Sendable (PipelineOutput) -> Void) {
        self.textFieldProbe = textFieldProbe
        self.configBox = OSAllocatedUnfairLockBox(config)
        self.poster = poster
        self.cursor = CursorController(poster: poster)
        self.clicker = ClickDragController(poster: poster)
        self.scroller = ScrollController(poster: poster)
        self.deliver = deliver
    }

    /// Called on `queue` for each camera frame. `timestamp` is host-clock seconds of capture.
    func process(_ sampleBuffer: CMSampleBuffer, timestamp: TimeInterval, inputMirrored: Bool) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let size = CGSize(width: CVPixelBufferGetWidth(pixelBuffer), height: CVPixelBufferGetHeight(pixelBuffer))
        let result = tracker.detect(in: pixelBuffer, timestamp: timestamp, inputMirrored: inputMirrored)

        var output = step(hands: result.hands, timestamp: timestamp)
        let done = CACurrentMediaTime()
        metrics.record(timestamp: timestamp, visionSeconds: result.visionSeconds, pipelineSeconds: done - timestamp)
        output.metrics = metrics.snapshot
        output.imageSize = size
        deliver(output)
    }

    /// Everything after Vision. Separate so tests can drive it with landmark fixtures.
    func step(hands: [HandFrame], timestamp t: TimeInterval) -> PipelineOutput {
        let cfg = config
        let drivesSystem = cfg.driveInput && cfg.tutorialStage == nil && !cfg.simulateTextInput
        let hand = hands.first { $0.confidence >= cfg.minimumHandConfidence && cfg.handPreference.includes($0.chirality) }
        let frameGap = previousFrameTime.map { t - $0 > 0.3 } ?? false
        previousFrameTime = t
        let features = hand.flatMap(FeatureExtractor.extract)
        let rules = features.map(RuleClassifier.scores)
        let personal: [Float]? = if cfg.personalInfluence <= 0 {
            nil
        } else if let model = cfg.personalModel, let features {
            model.probabilities(features)
        } else {
            nil
        }
        let scores = rules.map { ClassifierBlender.blend(rules: $0, probabilities: personal,
                                                          influence: cfg.personalInfluence) }
        let permitsPinch = ClassifierBlender.permitsPinchStart(probabilities: personal,
                                                              influence: cfg.personalInfluence)
        let changedDriveMode = wasDriving.map { $0 != drivesSystem } ?? false
        if frameGap || changedDriveMode || previousTutorialStage != cfg.tutorialStage {
            releaseHeldInput(time: t)
            machine.reset()
            pinchOverText = false
        }
        wasDriving = drivesSystem
        previousTutorialStage = cfg.tutorialStage

        var sample: CursorSample?
        if let hand {
            if mapper?.layout != cfg.screens { mapper = ScreenMapper(layout: cfg.screens) }
            let raw = hand.points[CursorAnchor.landmark]
            let filtered = filter.filter(raw, at: t, parameters: cfg.filter)
            let normalized = cfg.calibration.normalize(filtered)
            sample = CursorSample(raw: raw, filtered: filtered, normalized: normalized,
                                  screen: mapper!.map(normalized), timestamp: t)
        }

        let wasPending: Bool = if case .pinchPending = machine.state { true } else { false }
        let events = machine.step(GestureInput(timestamp: t, features: features, scores: scores,
                                               overTextField: pinchOverText, permitsPinchStart: permitsPinch),
                                  settings: cfg.gestures)
        switch machine.state {
        case .pinchPending where !wasPending:
            // The cursor is frozen for the whole pinch, so this is where a click or dictation would land.
            if let tutorial = cfg.tutorialStage {
                let point = sample?.normalized
                pinchOverText = tutorial.step == .speak && point.map {
                    TutorialProgress.messageField.contains(CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)))
                } == true
            } else {
                pinchOverText = cfg.simulateTextInput || (drivesSystem && cfg.dictationEnabled && textFieldProbe(cursor.location))
            }
        case .pinchPending, .dictating:
            break
        default:
            pinchOverText = false
        }

        if drivesSystem {
            clicker.doubleClickInterval = cfg.doubleClickInterval
            scroller.gain = cfg.scrollGain
            scroller.reversed = cfg.reverseScroll
            scroller.momentumEnabled = cfg.scrollMomentumEnabled
            scroller.momentumTau = cfg.scrollMomentumTau
            scroller.momentumMinimum = cfg.scrollMomentumMinimum
            for event in events { perform(event, anchor: sample?.filtered, time: t) }
            if let sample, !machine.cursorFrozen { cursor.move(to: sample.screen, dragging: clicker.isDown) }
            if machine.state == .scrolling, let anchor = sample?.filtered { scroller.update(anchor: anchor, time: t) }
            scroller.tick(time: t)
        } else {
            // Not driving (cursor off, calibrating, test mode): make sure nothing is left held.
            releaseHeldInput(time: t)
            cursor.reset()
        }

        var output = PipelineOutput(hand: hand, cursor: sample, metrics: .zero, imageSize: .zero)
        output.scores = scores
        output.ruleScores = rules
        output.personalProbabilities = personal
        output.state = machine.state
        output.events = events
        output.droveInput = drivesSystem
        output.tutorialStage = cfg.tutorialStage
        output.cursorLocation = drivesSystem ? cursor.lastPosted : nil
        return output
    }

    private func perform(_ event: GestureEvent, anchor: SIMD2<Float>?, time: Double) {
        switch event {
        case .click:
            clicker.click(at: cursor.location, time: time)
        case .dragBegan:
            clicker.beginDrag(at: cursor.location)
        case .dragEnded:
            clicker.release(at: cursor.location)
        case .dictationBegan:
            // Click the field first so it has keyboard focus, even in a background window.
            clicker.click(at: cursor.location, time: time)
        case .dictationEnded:
            break // the app stops listening; text is typed from the main actor
        case .scrollBegan:
            if let anchor { scroller.begin(anchor: anchor, time: time) }
        case .scrollEnded:
            scroller.end(time: time)
        case .triggered:
            break // the gesture's action runs on the main actor (ActionPerformer), D-040
        }
    }

    private func releaseHeldInput(time: Double) {
        if clicker.isDown { clicker.release(at: cursor.location) }
        if scroller.isScrolling || scroller.isCoasting { scroller.cancel(time: time) }
    }

    /// Lets go of everything (mouse button, scroll) right now. Safe from any thread; blocks until done,
    /// so it can run during quit. Every "stop" path (toggle, quit, sleep, camera loss) calls this.
    func releaseAll() {
        let work = {
            _ = self.machine.releaseAll()
            self.releaseHeldInput(time: CACurrentMediaTime())
        }
        if DispatchQueue.getSpecific(key: Self.queueKey) != nil { work() } else { queue.sync(execute: work) }
    }

    private static let queueKey = DispatchSpecificKey<Bool>()

}

/// Hands values from a background queue to the main actor in order, without piling up one
/// main-queue block per value: values collect in a buffer that the main actor drains in one go.
final class MainActorMailbox<Value: Sendable>: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: [Value]())
    private let receive: @MainActor @Sendable ([Value]) -> Void

    init(receive: @escaping @MainActor @Sendable ([Value]) -> Void) {
        self.receive = receive
    }

    func post(_ value: Value) {
        let wasEmpty = state.withLock { buffer in
            buffer.append(value)
            return buffer.count == 1
        }
        guard wasEmpty else { return }
        DispatchQueue.main.async { [self] in
            let batch = state.withLock { buffer in
                defer { buffer.removeAll(keepingCapacity: true) }
                return buffer
            }
            MainActor.assumeIsolated { receive(batch) }
        }
    }
}
