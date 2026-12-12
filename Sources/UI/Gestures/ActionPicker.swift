import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Menu for choosing what a held gesture does, including "Keyboard shortcut…" and "Open app…".
struct ActionPicker: View {
    var kind: GestureKind
    @Environment(SettingsStore.self) private var settings
    @State private var recording = false

    var body: some View {
        let current = settings.action(for: kind)
        Menu {
            ForEach(GestureAction.simple, id: \.self) { action in
                Button { settings.setAction(action, for: kind) } label: {
                    Label(action.title + (action == ActionRegistry.defaultAction(for: kind) ? " (default)" : ""),
                          systemImage: action.symbol)
                }
            }
            Divider()
            Button { recording = true } label: { Label("Keyboard shortcut…", systemImage: "keyboard") }
            Button { pickApp() } label: { Label("Open app…", systemImage: "app") }
        } label: {
            Label(current.title, systemImage: current.symbol)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("Action for \(kind.title): \(current.title)")
        .sheet(isPresented: $recording) {
            ShortcutRecorderSheet { combo in
                if let combo { settings.setAction(.shortcut(combo), for: kind) }
                recording = false
            }
        }
    }

    private func pickApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Choose"
        panel.message = "Choose the app this gesture opens"
        guard panel.runModal() == .OK, let url = panel.url,
              let id = Bundle(url: url)?.bundleIdentifier else { return }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        settings.setAction(.openApp(bundleID: id, name: name), for: kind)
    }
}

/// Captures the next key press (with modifiers) while it's on screen. Esc cancels.
struct ShortcutRecorderSheet: View {
    var done: (KeyCombo?) -> Void
    @State private var combo: KeyCombo?
    @State private var hint = "Press the shortcut…"
    @State private var monitor: Any?

    var body: some View {
        VStack(spacing: 16) {
            Text("Record a keyboard shortcut").font(.headline)
            Text(combo?.display ?? "—")
                .font(.system(size: 34, weight: .medium, design: .rounded))
                .frame(minWidth: 200, minHeight: 56)
                .background(RoundedRectangle(cornerRadius: 10).fill(.background.secondary))
                .accessibilityLabel(combo.map { "Shortcut \($0.display)" } ?? "No shortcut yet")
            Text(hint).font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Cancel", role: .cancel) { finish(nil) }
                    .keyboardShortcut(.cancelAction)
                Button("Use Shortcut") { finish(combo) }
                    .buttonStyle(.borderedProminent)
                    .disabled(combo == nil)
            }
        }
        .padding(24)
        .frame(width: 360)
        .onAppear(perform: startMonitoring)
        .onDisappear(perform: stopMonitoring)
    }

    private func startMonitoring() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Esc
                finish(nil)
                return nil
            }
            let flags = event.modifierFlags.intersection([.control, .option, .shift, .command, .function, .numericPad])
            let candidate = KeyCombo(keyCode: event.keyCode, modifiers: UInt64(flags.rawValue),
                                     keyLabel: KeyCombo.label(forKeyCode: event.keyCode, characters: event.charactersIgnoringModifiers))
            switch ShortcutRules.check(candidate) {
            case .ok:
                combo = candidate
                hint = "Press Use Shortcut, or press another."
            case .rejected(let why):
                hint = why
            }
            return nil // swallow while recording
        }
    }

    private func stopMonitoring() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func finish(_ value: KeyCombo?) {
        stopMonitoring()
        done(value)
    }
}

/// What makes a usable gesture shortcut. Pure (tested).
enum ShortcutRules {
    enum Result: Equatable { case ok, rejected(String) }

    static func check(_ combo: KeyCombo) -> Result {
        if combo.isFunctionKey { return .ok }
        guard combo.hasCommandModifier else {
            return .rejected("Add ⌘, ⌥, ⌃ or ⇧, so a gesture can't type a plain letter.")
        }
        // ⌘Q / ⌘W from a misfire would be painful; allow, but only with an extra modifier.
        let plainCommand = combo.flags.intersection([.maskControl, .maskAlternate, .maskShift, .maskCommand]) == .maskCommand
        if plainCommand, [12, 13].contains(combo.keyCode) { // Q, W
            return .rejected("⌘Q and ⌘W are too risky for a gesture. Add another modifier.")
        }
        return .ok
    }
}
