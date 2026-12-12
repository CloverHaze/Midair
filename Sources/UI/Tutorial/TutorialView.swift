import SwiftUI

struct TutorialView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startedCamera = false
    var onExit: () -> Void

    private var tutorial: TutorialController { app.tutorial }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if tutorial.finished {
                ContentUnavailableView {
                    Label("Practice complete", systemImage: "checkmark.circle")
                        .foregroundStyle(Theme.cyan)
                } actions: {
                    Button("Practice again") { tutorial.start() }
                    Button("Done", action: onExit)
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.cyan)
                }
            } else {
                HStack {
                    Text("Gesture practice").font(.title2.bold())
                    Spacer()
                    Button("Exit practice", action: onExit)
                        .keyboardShortcut(.cancelAction)
                }

                HStack(spacing: 8) {
                    ForEach(TutorialStep.allCases, id: \.self) { step in
                        Capsule()
                            .fill(step == tutorial.step ? Theme.cyan : .white.opacity(0.15))
                            .frame(height: 4)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Step \(tutorial.step.rawValue + 1) of \(TutorialStep.allCases.count)")

                HStack(alignment: .center, spacing: 22) {
                    instructions
                        .frame(minWidth: 165, idealWidth: 195, maxWidth: 235)
                    MockWindowView(step: tutorial.step, progress: tutorial.progress, transcript: tutorial.transcript,
                                   speechStatus: speechStatus)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxHeight: .infinity)

                HStack {
                    if app.phase == .off {
                        Button("Start camera") {
                            startedCamera = true
                            app.setTracking(true)
                        }
                        .buttonStyle(.borderedProminent).tint(Theme.cyan)
                    } else if app.phase == .starting {
                        ProgressView().controlSize(.small)
                        Text("Starting camera…").foregroundStyle(.secondary)
                    } else {
                        Label(app.handDetected ? "Hand detected" : "Show your hand to the camera",
                              systemImage: app.handDetected ? "hand.raised.fill" : "hand.raised")
                            .font(.callout)
                            .foregroundStyle(app.handDetected ? Theme.cyan : .secondary)
                    }
                    Spacer()
                    if tutorial.progress.complete {
                        Button(tutorial.step == .send ? "Finish" : "Next step") { tutorial.advance() }
                            .buttonStyle(.borderedProminent).tint(Theme.cyan)
                            .keyboardShortcut(.defaultAction)
                    } else {
                        Button("Skip step") { tutorial.skip() }
                    }
                }
                if let error = app.trackingError ?? (tutorial.step == .speak ? tutorial.dictation.lastError : nil) {
                    Text(error).font(.callout).foregroundStyle(Theme.gold)
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.tutorialBackground)
        .environment(\.colorScheme, .dark)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: tutorial.step)
        .onAppear { app.setTutorialActive(true) }
        .onDisappear {
            if startedCamera { app.setTracking(false) }
            app.setTutorialActive(false)
        }
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 10) {
            LandmarkHandView(poses: examplePoses, color: tutorial.progress.complete ? Theme.gold : Theme.cyan)
                .frame(maxWidth: 150, maxHeight: 132)
                .accessibilityHidden(true)
            Text(tutorial.step.title).font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
            Text(tutorial.step.instruction)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if tutorial.progress.complete {
                Label("Step complete", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.cyan)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var examplePoses: [HandPose] {
        switch tutorial.step {
        case .point: [.open, .open.offset(dx: 0.08, dy: -0.06)]
        case .pinch, .speak: [.open, .pinch]
        case .fist: [.fist, .fist.offset(dx: 0, dy: -0.10)]
        case .thumb: [.thumbSideways, .thumbSideways.mirrored()]
        case .send: [.thumbsUp]
        }
    }

    private var speechStatus: String? {
        guard tutorial.step == .speak else { return nil }
        switch tutorial.dictation.phase {
        case .idle: return nil
        case .preparing(let progress):
            return "Preparing speech · \(progress.formatted(.percent.precision(.fractionLength(0))))"
        case .listening: return "Listening…"
        case .finishing: return "Finishing transcript…"
        }
    }
}
