import SwiftUI
import AVFoundation
import Observation

/// Global, main-actor UI state. The tracking pipeline publishes snapshots into this.
@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    enum TrackingPhase: Equatable { case off, starting, running }

    var selection: SidebarItem? = .home
    private(set) var phase: TrackingPhase = .off
    var trackingEnabled: Bool { phase != .off }

    // Live status from the pipeline.
    private(set) var currentGesture: String = "—"
    private(set) var latestHand: HandFrame?
    private(set) var cursorSample: CursorSample?
    private(set) var gestureState: GestureState = .idle
    private(set) var scores: GestureScores?
    /// Gestures screen test mode: gestures are recognized and shown, but nothing happens on the system.
    var testMode = false {
        didSet {
            guard oldValue != testMode else { return }
            if testMode {
                controller.releaseAll()
                dictation.cancel()
                training.corrections.clearHistory()
            } else {
                testLog = []
                testedKinds = []
                testTarget = nil
            }
            controller.update(pipelineConfig)
        }
    }
    /// What test mode has seen, newest first.
    private(set) var testLog: [TestLogEntry] = []
    private(set) var testedKinds: Set<String> = []

    private var testTarget: String?

    func startGestureTest(_ key: String) {
        testTarget = key
        testMode = true
        controller.update(pipelineConfig)
        testedKinds.remove(key)
        if !trackingEnabled { setTracking(true) }
    }

    struct TestLogEntry: Identifiable, Equatable {
        let id = UUID()
        var text: String
        var date: Date
    }
    var handDetected: Bool { latestHand != nil }
    private(set) var metrics: MetricsSnapshot = .zero
    private(set) var imageSize = CGSize(width: 640, height: 480)
    private(set) var cameraName: String?
    private(set) var trackingError: String?
    /// The running capture session, for the preview layer only.
    private(set) var previewSession: AVCaptureSession?

    var detectionFPS: Double { metrics.fps }
    var visionMilliseconds: Double { metrics.visionMilliseconds }
    var estimatedLatencyMilliseconds: Double {
        metrics.estimatedEndToEndMilliseconds(displayRefreshHz: displayRefreshHz)
    }

    let recorder = FixtureRecorder()
    let training = TrainingController()
    let tutorial = TutorialController()
    let usage = UsageController()
    private(set) var tutorialActive = false
    @ObservationIgnored private var usageSaveTask: Task<Void, Never>?

    func setTutorialActive(_ on: Bool) {
        guard on != tutorialActive else { return }
        tutorialActive = on
        if on {
            controller.releaseAll()
            dictation.cancel()
            training.corrections.clearHistory()
            RingOverlayController.shared.hide()
            tutorial.start()
        } else { tutorial.stop() }
        controller.update(pipelineConfig)
    }

    private func recordUsage(_ gesture: String, latency: Double = 0, undo: Bool = false) {
        usage.record(gesture, latency: latency, undo: undo)
        guard usageSaveTask == nil else { return }
        usageSaveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self else { return }
            self.usageSaveTask = nil
            if self.selection == .stats { self.usage.reload() }
            else { self.usage.flush() }
        }
    }
    private(set) var trainingPreview = false
    private(set) var ruleScores: GestureScores?
    private(set) var personalProbabilities: [Float]?

    func setTrainingPreview(_ on: Bool) {
        guard on != trainingPreview else { return }
        trainingPreview = on
        if on {
            controller.releaseAll()
            dictation.cancel()
            training.corrections.clearHistory()
        } else { training.recorder.cancel() }
        controller.update(pipelineConfig)
    }
    let calibrator = CalibrationController()
    let dictation = DictationService.shared
    @ObservationIgnored private lazy var performer = ActionPerformer()
    private(set) var screenLayout = ScreenLayout.current()

    @ObservationIgnored private let controller = TrackingController()
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var displayRefreshHz: Double = 60
    @ObservationIgnored private var screenObserver: NSObjectProtocol?
    @ObservationIgnored private var workspaceObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var resumeAfterWake = false

    init() {
        training.corrections.onUndo = { [weak self] gesture in self?.recordUsage(gesture, undo: true) }
        controller.onFailure = { [weak self] message in
            guard let self, self.trackingEnabled else { return }
            self.fail(message)
        }
        controller.onStall = { [weak self] in
            guard let self else { return }
            self.dictation.cancel()
            self.clearFrameState()
            if self.tutorialActive { self.tutorial.interrupt() }
        }
        controller.onOutputs = { [weak self] batch in self?.apply(batch) }
        dictation.onMessage = { RingOverlayController.shared.show(message: $0) }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspaceObservers = [
            workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.prepareForSleep() }
            },
            workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.resumeFromSleep() }
            }
        ]
        trackPipelineConfig()
        trackCaptureConfig()
    }

    /// The snapshot the pipeline runs with. Reading it inside `withObservationTracking` means any
    /// change to the settings, screens or calibration state pushes a new snapshot.
    var pipelineConfig: PipelineConfig {
        let s = SettingsStore.shared
        return PipelineConfig(
            minimumHandConfidence: tutorialActive ? 0.5 : Float(s.minimumHandConfidence),
            handPreference: s.trackingHand,
            filter: s.filterParameters,
            calibration: s.calibration,
            screens: screenLayout,
            driveInput: phase == .running && s.cursorEnabled && !calibrator.isRunning && !testMode && !trainingPreview && !tutorialActive,
            gestures: tutorialActive ? GestureSettings() : s.gestureSettings,
            scrollGain: SettingsStore.baseScrollGain * s.scrollSpeed,
            reverseScroll: s.reverseScroll,
            scrollMomentumEnabled: s.scrollMomentumEnabled,
            scrollMomentumTau: s.scrollMomentumTau,
            scrollMomentumMinimum: s.scrollMomentumMinimum,
            doubleClickInterval: NSEvent.doubleClickInterval,
            dictationEnabled: s.dictationEnabled,
            tutorialStage: tutorial.stage,
            simulateTextInput: testMode && testTarget == "dictate",
            personalModel: training.result?.model,
            personalInfluence: trainingPreview || tutorialActive ? 0 : Float(s.personalInfluence)
        )
    }

    private func trackPipelineConfig() {
        let config = withObservationTracking { pipelineConfig } onChange: { [weak self] in
            Task { @MainActor in self?.trackPipelineConfig() }
        }
        controller.update(config)
    }

    private func trackCaptureConfig() {
        let config = withObservationTracking { SettingsStore.shared.captureConfig } onChange: { [weak self] in
            Task { @MainActor in self?.trackCaptureConfig() }
        }
        // The first subscription establishes a baseline; subsequent preference changes restart capture.
        if let lastCaptureConfig, lastCaptureConfig != config { restartIfRunning() }
        lastCaptureConfig = config
    }

    @ObservationIgnored private var lastCaptureConfig: CaptureConfig?

    private func prepareForSleep() {
        let wasTracking = trackingEnabled
        dictation.cancel()
        setTracking(false)
        resumeAfterWake = wasTracking
        usage.flush()
    }

    private func resumeFromSleep() {
        screensChanged()
        guard resumeAfterWake else { return }
        resumeAfterWake = false
        setTracking(true)
    }

    private func screensChanged() {
        let layout = ScreenLayout.current()
        if layout != screenLayout {
            controller.releaseAll()
            screenLayout = layout
            controller.update(pipelineConfig)
        }
        displayRefreshHz = TrackingController.displayRefreshHz
    }

    var statusLine: String {
        switch phase {
        case .off: trackingError == nil ? "Tracking off" : "Tracking off: camera problem"
        case .starting: "Starting camera…"
        case .running: String(format: "%.0f fps · ~%.0f ms", detectionFPS, estimatedLatencyMilliseconds)
        }
    }

    func setTracking(_ on: Bool) {
        resumeAfterWake = false
        guard on != trackingEnabled else { return }
        generation += 1
        let gen = generation
        if on {
            phase = .starting
            trackingError = nil
            displayRefreshHz = TrackingController.displayRefreshHz
            Task { await start(generation: gen) }
        } else {
            controller.stop()
            dictation.cancel()
            phase = .off
            clearLive()
            recorder.cancel()
        }
    }

    func toggleTracking() { setTracking(!trackingEnabled) }

    /// Restarts the camera with new settings if tracking is on.
    func restartIfRunning() {
        guard trackingEnabled else { return }
        generation += 1
        let gen = generation
        controller.stop()
        dictation.cancel()
        phase = .starting
        clearLive()
        Task { await start(generation: gen) }
    }

    /// Releases held input immediately and flushes local counters before termination.
    func shutdown() {
        controller.releaseAll()
        dictation.cancel()
        tutorial.stop()
        setTracking(false)
        usage.flush()
    }

    func dismissError() { trackingError = nil }

    private func start(generation gen: Int) async {
        guard await TrackingController.ensureCameraAccess() else {
            guard gen == generation else { return }
            fail("Camera access is off. Turn it on in System Settings → Privacy & Security → Camera.")
            PermissionsCenter.shared.refresh()
            return
        }
        guard gen == generation else { return }
        do {
            let info = try await controller.start(SettingsStore.shared.captureConfig, pipelineConfig: { self.pipelineConfig })
            guard gen == generation else { return } // turned off (or restarted) while starting
            cameraName = info.deviceName
            previewSession = controller.session
            phase = .running
            controller.update(pipelineConfig)
        } catch {
            guard gen == generation else { return }
            fail(error.localizedDescription)
        }
    }

    private func fail(_ message: String) {
        generation += 1
        controller.stop()
        dictation.cancel()
        recorder.cancel()
        Log.capture.error("Tracking failed: \(message, privacy: .public)")
        trackingError = message
        phase = .off
        clearLive()
    }

    private func clearFrameState() {
        latestHand = nil
        cursorSample = nil
        gestureState = .idle
        scores = nil
        ruleScores = nil
        personalProbabilities = nil
        RingOverlayController.shared.hide()
        currentGesture = "—"
        metrics = .zero
    }

    private func clearLive() {
        clearFrameState()
        training.recorder.cancel()
        training.corrections.clearHistory()
        calibrator.cancel()
        if tutorialActive { tutorial.interrupt() }
        previewSession = nil
        cameraName = nil
    }

    private func apply(_ batch: [PipelineOutput]) {
        guard phase == .running, let last = batch.last else { return }
        let driving = pipelineConfig.driveInput
        let accessibilityGranted = PermissionsCenter.shared.state(.accessibility) == .granted
        let settings = SettingsStore.shared
        var stop = false
        for output in batch {
            if tutorialActive {
                tutorial.consume(output, locale: settings.resolvedDictationLocale)
                continue
            }
            recorder.append(output.hand)
            training.recorder.append(output.hand)
            if driving && output.droveInput { training.corrections.append(output.hand) }
            calibrator.feed(output.cursor, at: output.hand?.timestamp ?? 0)
            for event in output.events {
                if testMode { logTest(event) }
                guard driving, output.droveInput else { continue }
                let latency = output.metrics.estimatedEndToEndMilliseconds(displayRefreshHz: displayRefreshHz)
                switch event {
                case .triggered(let kind):
                    let action = settings.action(for: kind)
                    switch performer.perform(action) {
                    case .done:
                        if action != .none && (!action.postsKeyEvent || accessibilityGranted) {
                            recordUsage(kind.title, latency: latency)
                            training.corrections.didFire(kind.title, at: output.hand?.timestamp ?? 0)
                        }
                    case .stopTracking:
                        recordUsage(kind.title, latency: latency)
                        stop = true
                    case .failed(let message): RingOverlayController.shared.show(message: message)
                    }
                case .click, .dragBegan, .scrollBegan:
                    let title = event == .click ? "Click" : event == .dragBegan ? "Drag" : "Scroll"
                    if accessibilityGranted {
                        recordUsage(title, latency: latency)
                        training.corrections.didFire(title, at: output.hand?.timestamp ?? 0)
                    }
                case .dictationBegan:
                    dictation.begin(locale: settings.resolvedDictationLocale, mode: settings.insertionMode,
                                    onFirstText: { [weak self] in
                                        if accessibilityGranted { self?.recordUsage("Dictation", latency: latency) }
                                    })
                case .dictationEnded:
                    dictation.end()
                default:
                    break
                }
            }
        }
        latestHand = last.hand
        cursorSample = last.cursor
        scores = last.scores
        ruleScores = last.ruleScores
        personalProbabilities = last.personalProbabilities
        metrics = last.metrics
        if imageSize != last.imageSize { imageSize = last.imageSize }
        if gestureState != last.state { gestureState = last.state }
        if testMode, last.state == .hover, let s = last.scores, s[.point] >= 0.7 { testedKinds.insert("point") }
        updateRing(last)
        let gesture = last.hand == nil ? "—" : last.state.title
        if gesture != currentGesture { currentGesture = gesture }
        if stop {
            Log.gestures.info("Gesture: tracking off")
            setTracking(false)
        }
    }

    private func logTest(_ event: GestureEvent) {
        let (text, key): (String, String) = switch event {
        case .click: ("Click", "click")
        case .dragBegan: ("Drag started", "drag")
        case .dragEnded: ("Drag ended", "drag")
        case .dictationBegan: ("Dictation would start", "dictate")
        case .dictationEnded: ("Dictation would end", "dictate")
        case .scrollBegan: ("Scroll started", "fist")
        case .scrollEnded: ("Scroll ended", "fist")
        case .triggered(let k): (k.title, k.rawValue)
        }
        testedKinds.insert(key)
        testLog.insert(TestLogEntry(text: text, date: Date()), at: 0)
        if testLog.count > 12 { testLog.removeLast(testLog.count - 12) }
    }

    /// The ring marks where the hand put the cursor, so it shows only while the cursor is really driven.
    private func updateRing(_ output: PipelineOutput) {
        let show = !tutorialActive && SettingsStore.shared.showRing && output.hand != nil
            && PermissionsCenter.shared.state(.accessibility) == .granted
        RingOverlayController.shared.update(at: show ? output.cursorLocation : nil, layout: screenLayout,
                                            state: output.state, levels: dictation.levels)
    }
}
