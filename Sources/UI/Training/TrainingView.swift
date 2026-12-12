import SwiftUI
import Charts
import UniformTypeIdentifiers

struct TrainingView: View {
    @Environment(AppState.self) private var app
    @Environment(SettingsStore.self) private var settings
    @State private var selected = TrainingLabel.point
    @State private var guide: [TrainingLabel] = []
    @State private var startedCamera = false
    @State private var importing = false
    @State private var exporting = false
    @State private var document = TrainingDocument()
    @State private var confirmingThresholds = false

    private var training: TrainingController { app.training }
    private var recorder: SampleRecorder { training.recorder }

    var body: some View {
        Form {
            Section("Record your hand") {
                Text("Record two takes per pose to train and evaluate a model. Change your distance or angle between takes.")
                    .foregroundStyle(.secondary)
                recordingControls
                if let message = training.message { Text(message).foregroundStyle(.secondary) }
                if let error = app.trackingError { Text(error).foregroundStyle(.red) }
                ForEach(TrainingLabel.allCases) { label in
                    let takes = training.takes[label, default: 0]
                    let samples = training.counts[label, default: 0]
                    LabeledContent(label.title, value: "\(samples) samples · \(takes) takes")
                }
            }
            Section("Personal model") {
                modelControls
                if let result = training.result { report(result.report) }
            }
            if let suggestion = training.result?.suggestion {
                Section("Threshold suggestions") {
                    thresholds(suggestion)
                }
            }
            Section("Training data") {
                HStack {
                    Button("Import JSON…") { importing = true }
                    Button("Export JSON…") {
                        do {
                            document.data = try training.export()
                            exporting = true
                        } catch { training.message = error.localizedDescription }
                    }
                    .disabled(training.counts.isEmpty)
                }
                .disabled(training.busy || recorder.isRunning)
                DeleteTrainingButton()
            }
        }
        .formStyle(.grouped)
        .onAppear { app.setTrainingPreview(true) }
        .onDisappear {
            if startedCamera { app.setTracking(false) }
            app.setTrainingPreview(false)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= 25_000_000 else { throw TrainingError.invalidSamples }
                training.importArchive(try Data(contentsOf: url))
            } catch { training.message = error.localizedDescription }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: "Midair Training.json") { result in
            if case .failure(let error) = result { training.message = error.localizedDescription }
        }
    }

    private var recordingControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 20) {
                LivePreview(session: nil, hand: app.latestHand, imageSize: app.imageSize, showImage: false)
                    .frame(width: 230)
                    .accessibilityLabel(app.handDetected ? "Live hand skeleton" : "No hand detected")
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Pose", selection: $selected) {
                        ForEach(TrainingLabel.allCases) { Text($0.title).tag($0) }
                    }
                    .disabled(recorder.isRunning || !guide.isEmpty)
                    if let pose = examplePose {
                        LandmarkHandView(pose: pose)
                            .scaleEffect(x: selected == .thumbRight ? -1 : 1, y: 1)
                            .frame(width: 84, height: 84)
                            .accessibilityHidden(true)
                    }
                    if selected == .none {
                        Text("Relax your hand, mimic typing, and slowly open and close your fingers.")
                    } else {
                        Text("Hold the pose and gently vary your hand’s distance, angle, and position.")
                    }
                    if let label = recorder.label {
                        Text(recorder.countingDown
                             ? "\(label.title) starts in \(recorder.seconds)…"
                             : "Recording \(label.title) · \(recorder.seconds)s left · \(recorder.frameCount) samples")
                            .monospacedDigit()
                            .foregroundStyle(Theme.gold)
                    } else if !guide.isEmpty {
                        Text("Take \(17 - guide.count) of 16").foregroundStyle(.secondary)
                    }
                }
            }
            HStack {
                if app.phase != .running {
                    Button("Start camera") {
                        startedCamera = true
                        app.setTracking(true)
                    }
                    .disabled(app.phase == .starting)
                } else {
                    Button(guide.isEmpty ? "Record take" : "Record next take", action: record)
                        .buttonStyle(.borderedProminent)
                        .disabled(recorder.isRunning || training.busy)
                    if guide.isEmpty {
                        Button("Train all") {
                            guide = TrainingLabel.allCases + TrainingLabel.allCases
                            selected = guide[0]
                        }
                        .disabled(recorder.isRunning || training.busy)
                    }
                }
                if recorder.isRunning || !guide.isEmpty {
                    Button("Cancel") {
                        recorder.cancel()
                        guide = []
                    }
                }
            }
            Text("Camera preview pauses system gestures while Training is open.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var examplePose: HandPose? {
        switch selected {
        case .point: .open
        case .pinch: .pinch
        case .fist: .fist
        case .thumbLeft, .thumbRight: .thumbSideways
        case .thumbsUp: .thumbsUp
        case .peace: .peace
        case .none: nil
        }
    }

    private func record() {
        training.message = nil
        recorder.start(selected) { samples in
            training.save(samples)
            guard samples.count >= 12, !guide.isEmpty else { return }
            guide.removeFirst()
            if let next = guide.first { selected = next }
            else { Task { await training.train(deep: false, settings: settings.gestureSettings) } }
        }
    }

    private var modelControls: some View {
        @Bindable var settings = settings
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button(training.result == nil ? "Train model" : "Retrain") {
                    Task { await training.train(deep: false, settings: settings.gestureSettings) }
                }
                .disabled(!training.canTrain)
                Button("Deep training") {
                    Task { await training.train(deep: true, settings: settings.gestureSettings) }
                }
                .disabled(!training.canTrain)
                if training.result != nil {
                    Button("Reset to built-in") { training.reset(deleteSamples: false) }
                }
            }
            .disabled(training.busy || recorder.isRunning)
            if training.busy {
                if let progress = training.progress { ProgressView("Training neural network…", value: progress) }
                else { ProgressView("Preparing personal model…") }
            } else if !training.canTrain {
                Text("Record at least two clear takes for every pose.").foregroundStyle(.secondary)
            }
            Slider(value: $settings.personalInfluence, in: 0...1, step: 0.05) {
                Text("Personal model influence · " + settings.personalInfluence.formatted(.percent))
            }
            .disabled(training.result == nil)
            Text("At 0%, gesture scores use built-in rules. Separately applied thresholds stay in effect until reset.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func report(_ report: ModelReport) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(report.heldOutCount) samples from held-out takes")
                .foregroundStyle(.secondary)
            HStack {
                LabeledContent("Built-in accuracy", value: percent(report.rules.accuracy))
                LabeledContent("Personal accuracy", value: percent(report.personal.accuracy))
            }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 24, verticalSpacing: 7) {
                GridRow { Text("Pose").bold(); Text("Built-in").bold(); Text("Personal").bold() }
                ForEach(TrainingLabel.allCases) { label in
                    GridRow {
                        Text(label.title)
                        Text(percent(report.rules.accuracy(for: label)))
                        Text(percent(report.personal.accuracy(for: label)))
                    }
                }
            }
            ConfusionChart(title: "Built-in rules", matrix: report.rules)
            ConfusionChart(title: "Personal model", matrix: report.personal)
        }
    }

    private func thresholds(_ suggestion: ThresholdSuggestion) -> some View {
        let current = settings.gestureSettings
        return VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Pinch enter / exit", value: values(current.pinchEnter, current.pinchExit,
                                                              suggestion.pinchEnter, suggestion.pinchExit))
            LabeledContent("Fist enter / exit", value: values(current.fistEnter, current.fistExit,
                                                             suggestion.fistEnter, suggestion.fistExit))
            Button("Apply suggested thresholds…") { confirmingThresholds = true }
                .confirmationDialog("Apply personal pinch and fist thresholds?", isPresented: $confirmingThresholds) {
                    Button("Apply thresholds") { settings.personalThresholds = suggestion }
                }
            if settings.personalThresholds != nil {
                Button("Restore built-in thresholds") { settings.personalThresholds = nil }
            }
        }
    }

    private func percent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(0))) }

    private func values(_ oldEnter: Float, _ oldExit: Float, _ newEnter: Float, _ newExit: Float) -> String {
        String(format: "%.2f / %.2f → %.2f / %.2f", oldEnter, oldExit, newEnter, newExit)
    }
}

private struct ConfusionChart: View {
    var title: String
    var matrix: ConfusionMatrix
    private let labels = TrainingLabel.allCases

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            Chart {
                ForEach(labels) { actual in
                    ForEach(labels) { predicted in
                        let count = matrix[actual, predicted]
                        RectangleMark(x: .value("Predicted", predicted.title), y: .value("Recorded", actual.title))
                            .foregroundStyle(by: .value("Samples", count))
                            .annotation(position: .overlay) { Text("\(count)").font(.caption2.monospacedDigit()) }
                            .accessibilityLabel("Recorded \(actual.title), predicted \(predicted.title)")
                            .accessibilityValue("\(count) samples")
                    }
                }
            }
            .chartForegroundStyleScale(range: Gradient(colors: [.gray.opacity(0.12), Theme.cyan.opacity(0.7)]))
            .chartXAxisLabel("Predicted pose")
            .chartYAxisLabel("Recorded pose")
            .frame(height: 290)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(title) confusion matrix")
    }
}

struct DeleteTrainingButton: View {
    @Environment(AppState.self) private var app
    @State private var showing = false

    var body: some View {
        Button("Delete all training data…", role: .destructive) { showing = true }
            .disabled(app.training.busy || app.training.recorder.isRunning)
            .confirmationDialog("Delete all training data?", isPresented: $showing) {
                Button("Delete all training data", role: .destructive) { app.training.reset(deleteSamples: true) }
            } message: {
                Text("This removes recorded landmarks and personal models from Midair.")
            }
    }
}

private struct TrainingDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var data = Data()

    init() {}
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
