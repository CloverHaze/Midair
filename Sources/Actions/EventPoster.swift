import CoreGraphics

/// Scroll gesture phases, so apps get smooth, trackpad-like scrolling (and their own rubber-banding).
enum ScrollPhase: Equatable, Sendable {
    case began, changed, ended
    case momentumBegan, momentum, momentumEnded
}

/// Everything Midair does to the system's input goes through this, so tests can use a recording fake.
protocol EventPoster: Sendable {
    /// `dragging` posts a left-mouse-dragged event instead of a plain move.
    func moveCursor(to point: CGPoint, dragging: Bool)
    func mouseButton(down: Bool, at point: CGPoint, clickCount: Int)
    /// Pixel deltas. Positive dy scrolls content down (shows what's above); positive dx shows what's left.
    func scroll(dx: Int32, dy: Int32, phase: ScrollPhase)
    func key(_ code: CGKeyCode, flags: CGEventFlags)
    /// Where the system cursor is now.
    func currentLocation() -> CGPoint
}

/// Posts real CGEvents. Needs the Accessibility permission; without it macOS drops them silently.
struct CGEventPoster: EventPoster {
    func moveCursor(to point: CGPoint, dragging: Bool) {
        CGEvent(mouseEventSource: nil, mouseType: dragging ? .leftMouseDragged : .mouseMoved,
                mouseCursorPosition: point, mouseButton: .left)?
            .post(tap: .cghidEventTap)
    }

    func mouseButton(down: Bool, at point: CGPoint, clickCount: Int) {
        guard let e = CGEvent(mouseEventSource: nil, mouseType: down ? .leftMouseDown : .leftMouseUp,
                              mouseCursorPosition: point, mouseButton: .left) else { return }
        e.setIntegerValueField(.mouseEventClickState, value: Int64(max(1, clickCount)))
        e.post(tap: .cghidEventTap)
    }

    func scroll(dx: Int32, dy: Int32, phase: ScrollPhase) {
        guard let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                              wheel1: dy, wheel2: dx, wheel3: 0) else { return }
        e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        // Values from IOKit's IOHIDEventTypes / CGEventTypes (kCGScrollPhase*, kCGMomentumScrollPhase*).
        switch phase {
        case .began: e.setIntegerValueField(.scrollWheelEventScrollPhase, value: 1)
        case .changed: e.setIntegerValueField(.scrollWheelEventScrollPhase, value: 2)
        case .ended: e.setIntegerValueField(.scrollWheelEventScrollPhase, value: 4)
        case .momentumBegan: e.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 1)
        case .momentum: e.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 2)
        case .momentumEnded: e.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 3)
        }
        e.post(tap: .cghidEventTap)
    }

    func key(_ code: CGKeyCode, flags: CGEventFlags) {
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { continue }
            e.flags = flags
            e.post(tap: .cghidEventTap)
        }
    }

    func currentLocation() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }
}
