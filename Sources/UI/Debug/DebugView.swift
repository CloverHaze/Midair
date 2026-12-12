import SwiftUI

/// Developer view: live landmarks, timing, and fixture recording.
struct DebugView: View {
    @Environment(AppState.self) private var appState
    @State private var showImage = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 10) {
                        preview
                        HStack {
                            Toggle("Show camera image", isOn: $showImage)
                            Spacer()
                            ModelToggle(value: appState.trackingEnabled, apply: { on in
                                appState.setTracking(on)
                                return appState.trackingEnabled
                            }) { Text("Tracking") }
                                .toggleStyle(.switch)
                        }
                    }
                    .frame(minWidth: 360, maxWidth: 520)

                    VStack(alignment: .leading, spacing: 16) {
                        timing
                        handInfo
                        cursorInfo
                        scoresInfo
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                GroupBox("Cursor filter (live)") {
                    CursorFeelControls().padding(4)
                }
                FixtureRecorderPanel(recorder: appState.recorder, trackingRunning: appState.phase == .running)
                LandmarkTable(hand: appState.latestHand)
            }
            .padding(24)
        }
    }

    private var preview: some View {
        LivePreview(session: appState.previewSession, hand: appState.latestHand,
                    imageSize: appState.imageSize, showImage: showImage)
            .overlay { AnchorOverlay(sample: appState.cursorSample) }
            .overlay {
                if !appState.trackingEnabled {
                    Text("Tracking is off (⌘T)").foregroundStyle(.secondary)
                }
            }
    }

    private var timing: some View {
        let m = appState.metrics
        let running = appState.phase == .running
        return GroupBox("Timing") {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                row("Detection", running ? String(format: "%.1f fps", m.fps) : "—")
                row("Vision", running ? String(format: "%.1f ms", m.visionMilliseconds) : "—")
                row("Pipeline (capture → done)", running ? String(format: "%.1f ms", m.pipelineMilliseconds) : "—")
                row("Estimated hand → cursor", running ? String(format: "~%.0f ms", appState.estimatedLatencyMilliseconds) : "—")
                row("Frame size", running ? "\(Int(appState.imageSize.width)) × \(Int(appState.imageSize.height))" : "—")
                row("Camera", appState.cameraName ?? "—")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
    }

    private var handInfo: some View {
        let hand = appState.latestHand
        return GroupBox("Hand") {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                row("Detected", hand == nil ? "No" : "Yes")
                row("Chirality", hand?.chirality.title ?? "—")
                row("Confidence", hand.map { String(format: "%.2f", $0.confidence) } ?? "—")
                row("Wrist", hand.map { coords($0.points[0]) } ?? "—")
                row("Index tip", hand.map { coords($0.points[8]) } ?? "—")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
    }

    private var scoresInfo: some View {
        GroupBox("Rule classifier · \(appState.gestureState.title)") {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(GestureKind.allCases) { kind in
                    HStack(spacing: 8) {
                        Text(kind.title).frame(width: 90, alignment: .leading)
                        ProgressView(value: Double(appState.ruleScores?[kind] ?? 0))
                            .tint(appState.ruleScores?.best.kind == kind ? Theme.gold : Theme.cyan)
                        Text(String(format: "%.2f", appState.ruleScores?[kind] ?? 0)).monospacedDigit().frame(width: 36)
                        if let personal = appState.personalProbabilities {
                            Text("Personal " + personal[kind.index].formatted(.percent.precision(.fractionLength(0))))
                                .monospacedDigit().frame(width: 100, alignment: .trailing)
                        }
                    }
                    .font(.caption)
                }
            }
            .padding(4)
        }
    }

    private var cursorInfo: some View {
        let c = appState.cursorSample
        return GroupBox("Cursor anchor (index knuckle)") {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                row("Raw", c.map { coords($0.raw) } ?? "—")
                row("Filtered", c.map { coords($0.filtered) } ?? "—")
                row("In range", c.map { coords($0.normalized) } ?? "—")
                row("Screen", c.map { String(format: "%.0f, %.0f", $0.screen.x, $0.screen.y) } ?? "—")
                row("Displays", "\(appState.screenLayout.screens.count)")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
        }
    }

    private func coords(_ p: SIMD2<Float>) -> String { String(format: "%.3f, %.3f", p.x, p.y) }
}

private struct FixtureRecorderPanel: View {
    @Bindable var recorder: FixtureRecorder
    var trackingRunning: Bool

    var body: some View {
        GroupBox("Fixture recorder") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Saves landmark coordinates only (never images) as JSON test fixtures. Hold the gesture, or for `near_miss`, do something that must NOT trigger.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Picker("Label", selection: $recorder.label) {
                        ForEach(FixtureRecorder.suggestedLabels, id: \.self) { Text($0).tag($0) }
                        if !FixtureRecorder.suggestedLabels.contains(recorder.label) { Text(recorder.label).tag(recorder.label) }
                    }
                    .frame(maxWidth: 220)
                    .disabled(recorder.isRecording)

                    if recorder.isRecording {
                        Button { recorder.stopAndSave() } label: { Label("Stop and save", systemImage: "stop.circle.fill") }
                            .tint(.red)
                        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                            Text("\(recorder.frames.count) frames · \(elapsed)")
                                .monospacedDigit().foregroundStyle(.secondary)
                        }
                    } else {
                        Button { recorder.start() } label: { Label("Record", systemImage: "record.circle") }
                            .disabled(!trackingRunning)
                    }
                    Spacer()
                    Button("Show in Finder") { recorder.revealLastSaved() }
                }
                if let url = recorder.lastSavedURL {
                    Text("Saved \(url.lastPathComponent)").font(.caption).foregroundStyle(.secondary)
                }
                if let error = recorder.lastError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
                if !trackingRunning && !recorder.isRecording {
                    Text("Turn tracking on to record.").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
    }

    private var elapsed: String {
        guard let start = recorder.startedAt else { return "0.0 s" }
        return String(format: "%.1f s / %.0f s max", Date().timeIntervalSince(start), FixtureRecorder.maxSeconds)
    }
}

/// Per-landmark coordinates and Vision confidence.
private struct LandmarkTable: View {
    var hand: HandFrame?

    private static let names = [
        "Wrist",
        "Thumb CMC", "Thumb MP", "Thumb IP", "Thumb tip",
        "Index MCP", "Index PIP", "Index DIP", "Index tip",
        "Middle MCP", "Middle PIP", "Middle DIP", "Middle tip",
        "Ring MCP", "Ring PIP", "Ring DIP", "Ring tip",
        "Little MCP", "Little PIP", "Little DIP", "Little tip",
    ]

    var body: some View {
        GroupBox("Landmarks (user space)") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12)], alignment: .leading, spacing: 4) {
                ForEach(0..<HandFrame.landmarkCount, id: \.self) { i in
                    HStack(spacing: 8) {
                        Text("\(i)").monospacedDigit().foregroundStyle(.tertiary).frame(width: 18, alignment: .trailing)
                        Text(Self.names[i]).frame(width: 82, alignment: .leading)
                        if let hand {
                            Text(String(format: "%.3f %.3f", hand.points[i].x, hand.points[i].y)).monospacedDigit()
                            ProgressView(value: Double(hand.pointConfidences[i]))
                                .frame(width: 40)
                                .accessibilityLabel("Confidence")
                        } else {
                            Text("—").foregroundStyle(.secondary)
                        }
                    }
                    .font(.caption)
                }
            }
            .padding(4)
        }
    }
}

/// Raw (gold) vs filtered (white ring) cursor anchor, drawn in user space over the preview.
private struct AnchorOverlay: View {
    var sample: CursorSample?

    var body: some View {
        Canvas { ctx, size in
            guard let s = sample else { return }
            func pt(_ p: SIMD2<Float>) -> CGPoint { CGPoint(x: CGFloat(p.x) * size.width, y: CGFloat(p.y) * size.height) }
            let r = pt(s.raw), f = pt(s.filtered)
            ctx.fill(Path(ellipseIn: CGRect(x: r.x - 4, y: r.y - 4, width: 8, height: 8)), with: .color(Theme.gold))
            ctx.stroke(Path(ellipseIn: CGRect(x: f.x - 9, y: f.y - 9, width: 18, height: 18)), with: .color(.white), lineWidth: 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
