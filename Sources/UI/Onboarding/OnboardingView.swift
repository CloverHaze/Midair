import SwiftUI

struct OnboardingView: View {
    @Environment(AppState.self) private var appState
    @Environment(SettingsStore.self) private var settings
    @Environment(PermissionsCenter.self) private var permissions
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var flow = OnboardingFlow()
    @State private var showPermissionWarning = false
    @State private var forward = true

    var body: some View {
        VStack(spacing: 0) {
            page
                .id(flow.step)
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                    removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, flow.step == .tutorial ? 0 : 48)
                .padding(.top, flow.step == .tutorial ? 0 : 36)
            if flow.step != .tutorial { footer }
        }
        .frame(width: 760, height: 560)
        .background(Theme.tutorialBackground)
        .environment(\.colorScheme, .dark)
        .alert("Midair needs Camera and Accessibility", isPresented: $showPermissionWarning) {
            Button("Continue anyway") { advance() }
            Button("Stay", role: .cancel) {}
        } message: {
            Text("Without them Midair can't see your hand or move the cursor. You can allow them later from Settings.")
        }
    }

    // MARK: Pages

    @ViewBuilder private var page: some View {
        switch flow.step {
        case .welcome: welcome
        case .privacy: privacy
        case .permissions: permissionsPage
        case .calibration: calibration
        case .tutorial: tutorial
        case .training: training
        }
    }

    private var welcome: some View {
        HStack(spacing: 40) {
            LandmarkHandView(poses: [.open, .pinch, .open, .fist, .thumbsUp])
                .frame(width: 260, height: 260)
            VStack(alignment: .leading, spacing: 18) {
                Text("Welcome to Midair").font(.largeTitle.weight(.bold))
                Text("Control your Mac with your hand, using the camera you already have.")
                    .font(.title3).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 10) {
                    Feature(symbol: "hand.point.up.left", text: "Point to move the cursor")
                    Feature(symbol: "hand.pinch", text: "Pinch to click, hold to drag")
                    Feature(symbol: "hand.raised.fingers.spread", text: "Make a fist and move to scroll")
                    Feature(symbol: "waveform", text: "Pinch over a text field and talk to type")
                }
            }
        }
    }

    private var privacy: some View {
        VStack(alignment: .leading, spacing: 22) {
            Header(symbol: "lock.shield", title: "Private by design",
                   subtitle: "Everything happens on this Mac. Nothing is ever sent anywhere.")
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 14) {
                Promise(label: "Camera frames", value: "Processed in memory, dropped right away, never saved")
                Promise(label: "Network", value: "Midair makes no network calls at all")
                Promise(label: "Analytics", value: "None. No accounts, no telemetry, no update checks")
                Promise(label: "Training data", value: "Only hand-point coordinates you record on purpose, deletable in one click")
            }
            Text("Midair is free and open source, so anyone can check this.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var permissionsPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Header(symbol: "checkmark.shield", title: "Permissions",
                   subtitle: "Camera and Accessibility are needed. Microphone and Speech are only for dictation.")
            VStack(spacing: 4) {
                ForEach(PermissionKind.allCases) { PermissionRow(kind: $0) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task {
            // Accessibility changes don't post a notification; poll while this page is visible.
            while !Task.isCancelled {
                permissions.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var calibration: some View {
        HStack(alignment: .top, spacing: 32) {
            CalibrationPanel(previewWidth: 320, compact: true)
                .frame(width: 320)
            VStack(alignment: .leading, spacing: 14) {
                Header(symbol: "scope", title: "Calibrate",
                       subtitle: "Move your open hand comfortably to each corner. Midair maps that range onto all your screens, so small movements reach everywhere.")
                Text("It takes about ten seconds. You can redo it any time from the Calibration section.")
                    .font(.callout).foregroundStyle(.secondary)
                if permissions.state(.camera) != .granted {
                    Label("Needs camera access (previous page).", systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(Theme.gold)
                }
            }
        }
        .onDisappear {
            // Leaving the page mid-routine discards it; the saved range is kept.
            if appState.calibrator.isRunning { appState.calibrator.cancel() }
        }
    }

    private var tutorial: some View {
        TutorialView(onExit: advance)
    }

    private var training: some View {
        HStack(spacing: 40) {
            LandmarkHandView(poses: [.pinch, .open], secondsPerPose: 0.9)
                .frame(width: 240, height: 240)
            VStack(alignment: .leading, spacing: 14) {
                Header(symbol: "brain", title: "Train my hand (optional)",
                       subtitle: "Gestures work right away. Recording a few seconds of each pose teaches Midair your own hand, camera angle and lighting.")
                Text("Only hand-point coordinates are stored, never images.")
                    .font(.callout).foregroundStyle(.secondary)
                Button { finish(opening: .training) } label: {
                    Label("Train my hand", systemImage: "brain")
                }
                .buttonStyle(.bordered).controlSize(.large)
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            if !flow.isFirst {
                Button("Back") { move { flow.back() } }
                    .keyboardShortcut(.leftArrow, modifiers: [])
            }
            Spacer()
            PageDots(count: OnboardingStep.allCases.count, index: flow.step.rawValue)
            Spacer()
            if flow.isLast {
                Button("Done") { finish(opening: .home) }
                    .buttonStyle(.borderedProminent).tint(Theme.cyan)
                    .keyboardShortcut(.defaultAction)
            } else {
                if flow.step == .calibration {
                    Button("Skip") { advance() }
                }
                Button("Continue") {
                    if flow.warnsBeforeContinuing(requiredPermissionsGranted: permissions.requiredGranted) {
                        showPermissionWarning = true
                    } else {
                        advance()
                    }
                }
                .buttonStyle(.borderedProminent).tint(Theme.cyan)
                .keyboardShortcut(.defaultAction)
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 28)
        .padding(.vertical, 18)
        .background(.black.opacity(0.25))
    }

    private func advance() { move { flow.next() } }

    private func move(_ change: () -> Void) {
        let before = flow.step.rawValue
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) {
            change()
            forward = flow.step.rawValue >= before
        }
    }

    private func finish(opening item: SidebarItem) {
        settings.hasCompletedOnboarding = true
        appState.selection = item
        openWindow(id: WindowID.main)
        dismissWindow(id: WindowID.onboarding)
        NSApp.activate()
    }
}

// MARK: - Pieces

private struct Header: View {
    var symbol: String
    var title: String
    var subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.largeTitle.weight(.bold))
                .labelStyle(TitleIconStyle())
            Text(subtitle).font(.title3).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct TitleIconStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.icon.foregroundStyle(Theme.cyan)
            configuration.title
        }
    }
}

private struct Feature: View {
    var symbol: String
    var text: String
    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: symbol).foregroundStyle(Theme.cyan).frame(width: 26)
        }
        .font(.body)
    }
}

private struct Promise: View {
    var label: String
    var value: String
    var body: some View {
        GridRow {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.cyan)
            Text(label).font(.headline)
            Text(value).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PageDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var count: Int
    var index: Int
    var body: some View {
        HStack(spacing: 7) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(i == index ? Theme.cyan : Color.white.opacity(0.25))
                    .frame(width: i == index ? 18 : 7, height: 7)
            }
        }
        .animation(reduceMotion ? nil : .smooth, value: index)
        .accessibilityElement()
        .accessibilityLabel("Page \(index + 1) of \(count)")
    }
}
