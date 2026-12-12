import AppKit
import SwiftUI
import Observation

/// A small click-through ring that follows the hand-driven cursor, on every Space and over
/// full-screen apps. One small panel that moves, rather than a transparent window per screen (D-021).
@MainActor
final class RingOverlayController {
    static let shared = RingOverlayController()
    static let size: CGFloat = 64

    private var panel: NSPanel?
    private var messagePanel: NSPanel?
    private let model = RingModel()
    private let message = RingMessageModel()
    private var lastCocoaPoint: CGPoint?
    private var messageGeneration = 0

    /// `point` is in CG global coordinates; nil hides the ring. `levels` drive the dictation waveform.
    func update(at point: CGPoint?, layout: ScreenLayout, state: GestureState = .hover, levels: [Float] = []) {
        guard let point else { hide(); return }
        model.apply(state)
        if state == .dictating, levels != model.levels { model.levels = levels }
        let panel = panel ?? makePanel(size: Self.size, content: AnyView(RingView(model: model)))
        if self.panel == nil { self.panel = panel }
        let cocoa = layout.cocoaPoint(fromCG: point)
        lastCocoaPoint = cocoa
        panel.setFrameOrigin(NSPoint(x: cocoa.x - Self.size / 2, y: cocoa.y - Self.size / 2))
        if !panel.isVisible { panel.orderFrontRegardless() }
        positionMessage()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    /// A short note under the ring (or at the bottom of the main screen) that fades after a few seconds.
    func show(message text: String, seconds: Double = 4) {
        message.text = text
        let p = messagePanel ?? makePanel(size: 0, content: AnyView(RingMessageView(model: message)))
        if messagePanel == nil {
            p.setContentSize(NSSize(width: 360, height: 64))
            messagePanel = p
        }
        positionMessage()
        p.orderFrontRegardless()
        messageGeneration += 1
        let gen = messageGeneration
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, gen == self.messageGeneration else { return }
            self.messagePanel?.orderOut(nil)
        }
    }

    private func positionMessage() {
        guard let p = messagePanel else { return }
        let size = p.frame.size
        if let c = lastCocoaPoint, panel?.isVisible == true {
            p.setFrameOrigin(NSPoint(x: c.x - size.width / 2, y: c.y - Self.size / 2 - size.height))
        } else if let screen = NSScreen.main?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: screen.midX - size.width / 2, y: screen.minY + 40))
        }
    }

    private func makePanel(size: CGFloat, content: AnyView) -> NSPanel {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: size, height: size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.level = NSWindow.Level(Int(CGWindowLevelForKey(.overlayWindow)))
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.contentView = NSHostingView(rootView: content)
        p.setAccessibilityElement(false)
        return p
    }
}

/// Ring appearance. Phase 5 adds gesture states (pinch, drag, scroll), Phase 6 the dictation waveform.
@MainActor
@Observable
final class RingModel {
    var tint: Color = Theme.cyan
    var filled = false
    var diameter: CGFloat = 40
    var dictating = false
    var levels: [Float] = []

    func apply(_ state: GestureState) {
        let isDictating = state == .dictating
        if isDictating != dictating { dictating = isDictating }
        let (t, f, d): (Color, Bool, CGFloat) = switch state {
        case .pinchPending: (Theme.gold, false, 30)
        case .dragging: (Theme.gold, true, 30)
        case .dictating: (Theme.recording, false, 56)
        case .scrolling: (.white, false, 48)
        case .holding, .cooldown: (Theme.gold, false, 44)
        case .idle, .hover: (Theme.cyan, false, 40)
        }
        if t != tint { tint = t }
        if f != filled { filled = f }
        if d != diameter { diameter = d }
    }
}

struct RingView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var model: RingModel

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(model.tint, lineWidth: 3)
                .background(Circle().fill(model.tint.opacity(model.filled ? 0.45 : (model.dictating ? 0.25 : 0.12))))
                .frame(width: model.diameter, height: model.diameter)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: model.diameter)
            if model.dictating { Waveform(levels: model.levels).frame(width: 34, height: 26) }
        }
        .frame(width: RingOverlayController.size, height: RingOverlayController.size)
        .accessibilityHidden(true)
    }
}

/// Live microphone level, newest on the right.
private struct Waveform: View {
    var levels: [Float]

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(Array(levels.suffix(8).enumerated()), id: \.offset) { _, level in
                Capsule().fill(.white)
                    .frame(width: 2.5, height: max(3, CGFloat(level) * 26))
            }
        }
    }
}

@MainActor
@Observable
final class RingMessageModel {
    var text = ""
}

private struct RingMessageView: View {
    var model: RingMessageModel

    var body: some View {
        Text(model.text)
            .font(.callout)
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Capsule().fill(.black.opacity(0.8)))
            .frame(width: 360, height: 64)
    }
}
