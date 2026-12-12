import SwiftUI

/// Sidebar section: calibration plus the cursor settings that go with it.
struct CalibrationView: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Hold your open hand where it's comfortable, then move it to each corner of that range. Midair stretches the range over all your screens, so small movements reach everywhere.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                CalibrationPanel(previewWidth: 520)
                GroupBox("Cursor feel") {
                    CursorFeelControls()
                        .padding(4)
                }
            }
            .padding(24)
            .frame(maxWidth: 760, alignment: .leading)
        }
    }
}

/// The live preview, the four-corner routine and its buttons. Used here and in onboarding.
struct CalibrationPanel: View {
    var previewWidth: CGFloat = 520
    var compact = false

    @Environment(AppState.self) private var appState
    @Environment(SettingsStore.self) private var settings

    private var calibrator: CalibrationController { appState.calibrator }

    var body: some View {
        let layout = compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                             : AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
        layout {
            ZStack {
                LivePreview(session: appState.previewSession, hand: appState.latestHand,
                            imageSize: appState.imageSize, showImage: settings.showPreview, lineWidth: 1.5)
                CalibrationOverlay(
                    calibration: shownCalibration,
                    target: currentCorner,
                    captured: calibrator.capturedCorners,
                    anchor: appState.cursorSample?.filtered,
                    progress: calibrator.progress
                )
                .aspectRatio(appState.imageSize.width / max(appState.imageSize.height, 1), contentMode: .fit)
                if !appState.trackingEnabled {
                    Text("Tracking is off").foregroundStyle(.secondary)
                }
            }
            .frame(width: previewWidth)

            Text(instruction)
                .font(compact ? .callout : .body)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.updatesFrequently)
            buttons
        }
    }

    private var currentCorner: CalibrationSession.Corner? {
        if case .running(let c) = calibrator.state { c } else { nil }
    }

    /// The range drawn on the preview: the new result while reviewing, otherwise the saved one.
    private var shownCalibration: Calibration {
        if case .review(let c) = calibrator.state { c } else { settings.calibration }
    }

    private var instruction: String {
        switch calibrator.state {
        case .idle:
            settings.calibration == .standard
                ? "Using the default range (the gold box). Calibrate to fit your own reach."
                : "Your saved range is the gold box. Recalibrate if the cursor can't reach an edge comfortably."
        case .running(let corner):
            appState.latestHand == nil
                ? "Show your open hand to the camera."
                : "Move your hand to the \(corner.title) of your comfortable range and hold still."
        case .review:
            "Done. The gold box is your new range. Save it to start using it."
        case .failed(let message):
            message
        }
    }

    @ViewBuilder private var buttons: some View {
        HStack(spacing: 10) {
            switch calibrator.state {
            case .idle, .failed:
                Button {
                    if !appState.trackingEnabled { appState.setTracking(true) }
                    calibrator.start()
                } label: {
                    Label(isFailed ? "Try again" : "Start calibration", systemImage: "scope")
                }
                .buttonStyle(.borderedProminent).tint(Theme.gold)
                if settings.calibration != .standard {
                    Button("Reset to default") { settings.calibration = .standard }
                }
            case .running:
                Button("Cancel", role: .cancel) { calibrator.cancel() }
                ProgressView(value: calibrator.progress)
                    .frame(width: 120)
                    .accessibilityLabel("Hold progress")
            case .review:
                Button("Save") { calibrator.save(into: settings) }
                    .buttonStyle(.borderedProminent).tint(Theme.gold)
                    .keyboardShortcut(.defaultAction)
                Button("Try again") { calibrator.start() }
                Button("Discard", role: .cancel) { calibrator.cancel() }
            }
        }
        .controlSize(compact ? .regular : .large)
    }

    private var isFailed: Bool { if case .failed = calibrator.state { true } else { false } }
}

/// Draws the calibrated range, the target corner, captured corners and the live anchor, in user space.
struct CalibrationOverlay: View {
    var calibration: Calibration
    var target: CalibrationSession.Corner?
    var captured: [CalibrationSession.Corner: SIMD2<Float>]
    var anchor: SIMD2<Float>?
    var progress: Double

    var body: some View {
        Canvas { ctx, size in
            func pt(_ p: SIMD2<Float>) -> CGPoint { CGPoint(x: CGFloat(p.x) * size.width, y: CGFloat(p.y) * size.height) }

            let rect = CGRect(origin: pt(SIMD2(calibration.minX, calibration.minY)),
                              size: CGSize(width: CGFloat(calibration.width) * size.width,
                                           height: CGFloat(calibration.height) * size.height))
            ctx.stroke(Path(roundedRect: rect, cornerRadius: 6), with: .color(Theme.gold.opacity(target == nil ? 0.9 : 0.35)),
                       style: StrokeStyle(lineWidth: 2, dash: [6, 4]))

            if let target {
                // Corner bracket at the matching corner of the preview.
                let inset: CGFloat = 14, arm: CGFloat = min(size.width, size.height) * 0.14
                let u = target.unitPoint
                let cx = u.x == 0 ? inset : size.width - inset
                let cy = u.y == 0 ? inset : size.height - inset
                let sx: CGFloat = u.x == 0 ? 1 : -1, sy: CGFloat = u.y == 0 ? 1 : -1
                var bracket = Path()
                bracket.move(to: CGPoint(x: cx + sx * arm, y: cy))
                bracket.addLine(to: CGPoint(x: cx, y: cy))
                bracket.addLine(to: CGPoint(x: cx, y: cy + sy * arm))
                ctx.stroke(bracket, with: .color(Theme.gold), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }

            for p in captured.values {
                let c = pt(p)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - 6, y: c.y - 6, width: 12, height: 12)), with: .color(Theme.gold))
            }

            if let anchor {
                let c = pt(anchor)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10)), with: .color(.white))
                if target != nil {
                    var ring = Path()
                    ring.addArc(center: c, radius: 16, startAngle: .degrees(-90),
                                endAngle: .degrees(-90 + 360 * progress), clockwise: false)
                    ctx.stroke(ring, with: .color(Theme.gold), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Cursor on/off and One Euro filter sliders. Shared by Calibration, Settings and Debug.
struct CursorFeelControls: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Move the cursor with my hand", isOn: $settings.cursorEnabled)
            LabeledContent("Steadiness") {
                HStack {
                    Text("Steady").font(.caption).foregroundStyle(.secondary)
                    // Lower min cutoff = steadier; the slider runs steady → quick, so invert it.
                    TuningSlider("Steadiness", value: 3.2 - settings.filterMinCutoff, in: 0.2...3.0, step: 0.05) {
                        settings.filterMinCutoff = 3.2 - $0
                    }
                    .labelsHidden()
                    Text("Quick").font(.caption).foregroundStyle(.secondary)
                }
            }
            .accessibilityHint("Lower is steadier when your hand is still, higher responds faster to small moves.")
            LabeledContent("Fast-move catch-up") {
                HStack {
                    Text("Less").font(.caption).foregroundStyle(.secondary)
                    Slider(value: $settings.filterBeta, in: 0...40)
                    Text("More").font(.caption).foregroundStyle(.secondary)
                }
            }
            .accessibilityHint("Higher reduces lag when you move your hand quickly.")
            HStack {
                Text(String(format: "min cutoff %.2f Hz · beta %.1f", settings.filterMinCutoff, settings.filterBeta))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                Button("Reset") { settings.resetFilter() }.controlSize(.small)
            }
        }
    }
}
