import Foundation

enum TutorialStep: Int, CaseIterable, Sendable {
    case point, pinch, fist, thumb, speak, send

    var title: String {
        switch self {
        case .point: "Point"
        case .pinch: "Pinch"
        case .fist: "Fist"
        case .thumb: "Thumb"
        case .speak: "Speak"
        case .send: "Send"
        }
    }

    var instruction: String {
        switch self {
        case .point: "Open your hand and guide the ring onto the target."
        case .pinch: "Aim at the gold title bar. Pinch and hold, drag the window onto the outline, then release."
        case .fist: "Make a fist and move it up or down to scroll the document."
        case .thumb: "Make a fist with your thumb pointing left or right. Hold still to switch desktops."
        case .speak: "Aim at the message field, then pinch and hold. When it says Listening, speak a sentence and release."
        case .send: "Hold a thumbs-up to send the practice message."
        }
    }
}

struct TutorialStage: Equatable, Sendable {
    var step: TutorialStep
    var id = UUID()
}

struct TutorialProgress: Equatable {
    static let pointTarget = SIMD2<Float>(0.73, 0.34)
    static let windowOrigin = SIMD2<Float>(0.29, 0.40)
    static let windowTarget = SIMD2<Float>(0.71, 0.59)
    static let messageField = CGRect(x: 0.13, y: 0.69, width: 0.74, height: 0.20)

    private(set) var pointer: SIMD2<Float>?
    private(set) var window = windowOrigin
    private(set) var scroll: Float = 0
    private(set) var desktop = 1
    private(set) var complete = false
    private(set) var dragging = false
    private(set) var speaking = false
    private var grabOffset: SIMD2<Float>?
    private var scrollAnchor: Float?

    mutating func consume(step: TutorialStep, position: SIMD2<Float>?, state: GestureState,
                          isPointing: Bool, events: [GestureEvent]) {
        guard !complete else { return }
        let previousPointer = pointer
        if case .pinchPending = state {
            pointer = previousPointer ?? position
        } else {
            pointer = position
        }

        switch step {
        case .point:
            if let p = position, isPointing, state == .hover, length(p - Self.pointTarget) <= 0.09 {
                complete = true
            }
        case .pinch:
            if events.contains(.dragBegan), let p = previousPointer ?? position {
                let distance = p - window
                if abs(distance.x) <= 0.20, (-0.15 ... -0.038).contains(distance.y) {
                    grabOffset = window - p
                    dragging = true
                }
            }
            if let offset = grabOffset, let position {
                let next = position + offset
                window = SIMD2(min(0.79, max(0.21, next.x)), min(0.81, max(0.19, next.y)))
            }
            if events.contains(.dragEnded) {
                complete = dragging && position != nil && length(window - Self.windowTarget) <= 0.12
                grabOffset = nil
                dragging = false
            }
        case .fist:
            guard state == .scrolling, let p = position else { scrollAnchor = nil; return }
            if scrollAnchor == nil { scrollAnchor = p.y }
            scroll = p.y - (scrollAnchor ?? p.y)
            if abs(scroll) >= 0.20 { complete = true }
        case .thumb:
            if events.contains(.triggered(.thumbLeft)) { desktop = 0; complete = true }
            if events.contains(.triggered(.thumbRight)) { desktop = 2; complete = true }
        case .speak:
            if events.contains(.dictationBegan) { speaking = true }
            if events.contains(.dictationEnded) { speaking = false }
        case .send:
            if events.contains(.triggered(.thumbsUp)) { complete = true }
        }
    }

    mutating func receivedSpeech(_ text: String) {
        if !speaking && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { complete = true }
    }

    mutating func interrupt() {
        pointer = nil
        dragging = false
        speaking = false
        grabOffset = nil
        scrollAnchor = nil
    }
}
