import SwiftUI

/// One card per gesture: what it looks like, what it does, on/off, and live feedback.
struct GesturesView: View {
    @Environment(AppState.self) private var appState
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        @Bindable var appState = appState
        @Bindable var settings = settings
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                testModeBar
                if let warning = hotKeyWarning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.gold)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.gold.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 16)], spacing: 16) {
                    ForEach(GestureCard.all) { card in
                        GestureCardView(card: card,
                                        live: isLive(card),
                                        tested: appState.testMode && appState.testedKinds.contains(card.testKey),
                                        onTest: { appState.startGestureTest(card.testKey) })
                    }
                }
                HStack {
                    Spacer()
                    Button("Reset actions to defaults") { settings.resetGestureActions() }
                        .disabled(settings.gestureActions.isEmpty)
                }
                GroupBox("Scrolling") {
                    VStack(alignment: .leading, spacing: 10) {
                        LabeledContent("Speed") {
                            HStack {
                                Text("Slow").font(.caption).foregroundStyle(.secondary)
                                Slider(value: $settings.scrollSpeed, in: 0.25...3)
                                Text("Fast").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Toggle("Reverse direction", isOn: $settings.reverseScroll)
                        Text("By default the page moves with your fist, as if you were grabbing it.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(4)
                }
            }
            .padding(24)
        }
        .onDisappear { appState.testMode = false }
        .onAppear { hotKeys = SymbolicHotKeys.current() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            hotKeys = SymbolicHotKeys.current()
        }
    }

    @State private var hotKeys: [String: Any]?

    /// Warns when a gesture relies on a system shortcut that's switched off.
    private var hotKeyWarning: String? {
        let needed = ActionRegistry.remappable
            .filter(settings.isEnabled)
            .compactMap { SymbolicHotKeys.requirement(for: settings.action(for: $0)) }
        guard let off = Set(needed).sorted(by: { $0.rawValue < $1.rawValue })
            .first(where: { !SymbolicHotKeys.entry($0, in: hotKeys).enabled }) else { return nil }
        return SymbolicHotKeys.disabledMessage(off)
    }

    private var testModeBar: some View {
        @Bindable var appState = appState
        return HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: $appState.testMode) {
                    Text("Test mode").font(.headline)
                }
                .toggleStyle(.switch)
                .tint(Theme.gold)
                Text(appState.testMode
                     ? "Gestures are recognized but do nothing. Cards tick off as you do them."
                     : "Try gestures safely: nothing is clicked, scrolled or switched.")
                    .font(.callout).foregroundStyle(.secondary)
                if appState.testMode && !appState.trackingEnabled {
                    Button("Turn tracking on") { appState.setTracking(true) }
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                GestureChip(text: appState.currentGesture, active: appState.handDetected)
                if appState.testMode {
                    ForEach(appState.testLog.prefix(4)) { entry in
                        Text(entry.text).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(minWidth: 160, alignment: .trailing)
        }
        .padding(16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
    }

    private func isLive(_ card: GestureCard) -> Bool {
        guard appState.handDetected else { return false }
        switch (card.id, appState.gestureState) {
        case ("move", .hover): return true
        case ("click", .pinchPending): return true
        case ("drag", .dragging): return true
        case ("dictate", .dictating): return true
        case ("scroll", .scrolling): return true
        case (_, .holding(let k, _)), (_, .cooldown(let k, _)): return card.toggles.contains(k)
        default: return false
        }
    }
}

struct GestureCard: Identifiable, Sendable {
    var id: String
    var title: String
    var how: String
    var action: String
    var poses: [HandPose]
    /// The gesture kinds this card's switch turns on and off (empty: always on).
    var toggles: [GestureKind]
    var testKey: String
    /// The card's switch controls dictation instead of gesture kinds.
    var togglesDictation = false
    /// For held gestures: the action is chosen with a menu instead of fixed text.
    var remaps: GestureKind?

    static let all: [GestureCard] = [
        GestureCard(id: "move", title: "Move", how: "Open hand, palm to the camera.",
                    action: "The cursor follows your index knuckle.", poses: [.open, .open.offset(dx: 0.08, dy: -0.04)],
                    toggles: [], testKey: "point"),
        GestureCard(id: "click", title: "Click", how: "Tap thumb and index together. Keep the other fingers open.",
                    action: "Click. Tap twice for a double-click.", poses: [.open, .pinch], toggles: [.pinch], testKey: "click"),
        GestureCard(id: "drag", title: "Drag", how: "Pinch and hold for a moment, move, then let go.",
                    action: "Hold the mouse button down while you move.", poses: [.pinch, .pinch.offset(dx: 0.1, dy: 0)],
                    toggles: [.pinch], testKey: "drag"),
        GestureCard(id: "dictate", title: "Dictate", how: "Point at a text field, then pinch and hold. Speak, and let go when you're done.",
                    action: "Types what you say, on this Mac only.", poses: [.pinch], toggles: [], testKey: "dictate",
                    togglesDictation: true),
        GestureCard(id: "scroll", title: "Scroll", how: "Make a fist and move it, like grabbing the page.",
                    action: "Scrolls. Let go mid-move to coast.", poses: [.open, .fist, .fist.offset(dx: 0, dy: -0.08)],
                    toggles: [.fist], testKey: "fist"),
        GestureCard(id: "thumb-left", title: "Thumb left", how: "Fist with your thumb pointing to your left. Hold still.",
                    action: "", poses: [.thumbSideways], toggles: [.thumbLeft], testKey: "thumbLeft", remaps: .thumbLeft),
        GestureCard(id: "thumb-right", title: "Thumb right", how: "Fist with your thumb pointing to your right. Hold still.",
                    action: "", poses: [.thumbSideways.mirrored()], toggles: [.thumbRight], testKey: "thumbRight", remaps: .thumbRight),
        GestureCard(id: "thumbs-up", title: "Thumbs up", how: "Fist with your thumb up. Hold still.",
                    action: "", poses: [.thumbsUp], toggles: [.thumbsUp], testKey: "thumbsUp", remaps: .thumbsUp),
        GestureCard(id: "peace", title: "Peace", how: "Index and middle finger up in a V. Hold still.",
                    action: "", poses: [.peace], toggles: [.peace], testKey: "peace", remaps: .peace),
    ]
}

private struct GestureCardView: View {
    var card: GestureCard
    var live: Bool
    var tested: Bool
    var onTest: () -> Void

    @Environment(SettingsStore.self) private var settings

    private var actionText: String { card.remaps.map { settings.action(for: $0).title } ?? card.action }

    private var enabled: Bool {
        card.togglesDictation ? settings.dictationEnabled : card.toggles.allSatisfy(settings.isEnabled)
    }

    @ViewBuilder private var sensitivity: some View {
        let values = settings.gestureSettings
        switch card.testKey {
        case "point":
            TuningSlider("Minimum filter cutoff", value: settings.filterMinCutoff, in: 0.2...3, step: 0.05, unit: " Hz") {
                settings.filterMinCutoff = $0
            }
        case "click":
            TuningSlider("Pinch enter", value: Double(values.pinchEnter), in: 0.12...0.34, step: 0.01) {
                settings.setGestureTuning(\.pinchEnter, to: Float($0), replacesPersonalThreshold: true)
            }
        case "drag", "dictate":
            hold("Pinch hold", \.dragDelay, range: 0.20...1.25)
        case "fist":
            TuningSlider("Fist enter", value: Double(values.fistEnter), in: 0.55...0.95, step: 0.01) {
                settings.setGestureTuning(\.fistEnter, to: Float($0), replacesPersonalThreshold: true)
            }
        case "thumbLeft", "thumbRight":
            hold("Hold duration", \.holdDesktopSwitch, range: 0.30...1.5)
        case "thumbsUp":
            hold("Hold duration", \.holdThumbsUp, range: 0.25...1.5)
        default:
            hold("Hold duration", \.holdPeace, range: 0.45...1.8)
        }
    }

    private func hold(_ label: String, _ key: WritableKeyPath<GestureSettings, Double>,
                      range: ClosedRange<Double>) -> some View {
        TuningSlider(label, value: settings.gestureSettings[keyPath: key], in: range, step: 0.01, unit: " s") {
            settings.setGestureTuning(key, to: $0)
        }
    }

    private func setEnabled(_ on: Bool) -> Bool {
        if card.togglesDictation {
            settings.dictationEnabled = on
        } else {
            for kind in card.toggles { settings.setEnabled(kind, on) }
        }
        return enabled
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 12).fill(Theme.tutorialBackground)
                LandmarkHandView(poses: card.poses, secondsPerPose: 1.0, color: live ? Theme.gold : Theme.cyan)
                    .padding(10)
                    .opacity(enabled ? 1 : 0.35)
                if tested {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2).foregroundStyle(Theme.gold)
                        .padding(8)
                        .accessibilityLabel("Done in test mode")
                }
            }
            .frame(height: 150)

            HStack {
                Text(card.title).font(.headline)
                Spacer()
                if card.togglesDictation || !card.toggles.isEmpty {
                    ModelToggle(value: enabled, apply: setEnabled) { Text("Enabled") }
                        .toggleStyle(.switch).labelsHidden().controlSize(.small)
                        .accessibilityLabel("\(card.title) enabled")
                }
            }
            Text(card.how).font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            if let kind = card.remaps {
                ActionPicker(kind: kind)
                if kind == .peace, settings.action(for: .peace) != .stopTracking {
                    Text("You can still turn tracking off with ⌘T or the menu bar.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text(card.action).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            DisclosureGroup("Sensitivity") { sensitivity }
            Button("Test", action: onTest)
                .disabled(!enabled)
                .accessibilityLabel("Test \(card.title)")
                .accessibilityHint("Starts safe practice with system actions paused.")
        }
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(live ? Theme.gold : .clear, lineWidth: 2))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(card.title). \(card.how) \(actionText)\(enabled ? "" : " Off.")")
    }
}
