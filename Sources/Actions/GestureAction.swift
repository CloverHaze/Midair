import Foundation
import CoreGraphics

/// A key plus modifiers, as recorded or as macOS stores a system shortcut.
struct KeyCombo: Codable, Hashable, Sendable {
    var keyCode: UInt16
    /// `CGEventFlags` raw value (same bits as `NSEvent.ModifierFlags`).
    var modifiers: UInt64
    /// What the key shows, e.g. "K" or "←", captured when recorded.
    var keyLabel: String

    var flags: CGEventFlags { CGEventFlags(rawValue: modifiers) }

    /// "⌃⌥⇧⌘K" order, like menus.
    var display: String {
        var s = ""
        if flags.contains(.maskControl) { s += "⌃" }
        if flags.contains(.maskAlternate) { s += "⌥" }
        if flags.contains(.maskShift) { s += "⇧" }
        if flags.contains(.maskCommand) { s += "⌘" }
        return s + keyLabel
    }

    /// Only the four user modifiers, for checking that a shortcut has at least one.
    var hasCommandModifier: Bool {
        !flags.intersection([.maskControl, .maskAlternate, .maskShift, .maskCommand]).isEmpty
    }

    /// Names for keys whose character isn't useful as a label.
    static func label(forKeyCode code: UInt16, characters: String?) -> String {
        switch code {
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        case 36: return "↩"
        case 48: return "⇥"
        case 49: return "Space"
        case 51: return "⌫"
        case 117: return "⌦"
        case 53: return "⎋"
        case 115: return "Home"
        case 119: return "End"
        case 116: return "Page Up"
        case 121: return "Page Down"
        default:
            if let f = functionKeys[code] { return f }
            let c = (characters ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            return c.isEmpty ? "Key \(code)" : c
        }
    }

    static let functionKeys: [UInt16: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
    ]
    var isFunctionKey: Bool { Self.functionKeys[keyCode] != nil }
}

/// What a held gesture does (D-039).
enum GestureAction: Codable, Hashable, Sendable {
    case desktopLeft, desktopRight
    case missionControl, appExpose, showDesktop
    case playPause, nextTrack, previousTrack, volumeUp, volumeDown, mute
    case shortcut(KeyCombo)
    case openApp(bundleID: String, name: String)
    case stopTracking
    case none

    /// The fixed choices offered in menus (shortcut and app are picked separately).
    static let simple: [GestureAction] = [
        .desktopLeft, .desktopRight, .missionControl, .appExpose, .showDesktop,
        .playPause, .nextTrack, .previousTrack, .volumeUp, .volumeDown, .mute, .stopTracking, .none,
    ]

    var postsKeyEvent: Bool {
        switch self {
        case .desktopLeft, .desktopRight, .shortcut, .playPause, .nextTrack, .previousTrack, .volumeUp, .volumeDown, .mute: true
        default: false
        }
    }

    var title: String {
        switch self {
        case .desktopLeft: "Desktop to the left"
        case .desktopRight: "Desktop to the right"
        case .missionControl: "Mission Control"
        case .appExpose: "App windows (App Exposé)"
        case .showDesktop: "Show desktop"
        case .playPause: "Play / pause"
        case .nextTrack: "Next track"
        case .previousTrack: "Previous track"
        case .volumeUp: "Volume up"
        case .volumeDown: "Volume down"
        case .mute: "Mute"
        case .shortcut(let k): "Press \(k.display)"
        case .openApp(_, let name): "Open \(name)"
        case .stopTracking: "Turn tracking off"
        case .none: "Do nothing"
        }
    }

    var symbol: String {
        switch self {
        case .desktopLeft: "arrow.left.square"
        case .desktopRight: "arrow.right.square"
        case .missionControl: "rectangle.3.group"
        case .appExpose: "macwindow.on.rectangle"
        case .showDesktop: "menubar.dock.rectangle"
        case .playPause: "playpause"
        case .nextTrack: "forward"
        case .previousTrack: "backward"
        case .volumeUp: "speaker.wave.3"
        case .volumeDown: "speaker.wave.1"
        case .mute: "speaker.slash"
        case .shortcut: "keyboard"
        case .openApp: "app"
        case .stopTracking: "hand.raised.slash"
        case .none: "nosign"
        }
    }
}

/// Default actions and lookups. The user's choices live in `SettingsStore.gestureActions`.
enum ActionRegistry {
    static let remappable: [GestureKind] = GestureKind.discrete

    static func defaultAction(for kind: GestureKind) -> GestureAction {
        switch kind {
        case .thumbLeft: .desktopLeft
        case .thumbRight: .desktopRight
        case .thumbsUp: .missionControl
        case .peace: .stopTracking
        case .point, .pinch, .fist: .none
        }
    }

    static func action(for kind: GestureKind, in mapping: [GestureKind: GestureAction]) -> GestureAction {
        mapping[kind] ?? defaultAction(for: kind)
    }

    /// One-line description of the fixed gestures for the Gestures screen.
    static func describe(_ kind: GestureKind) -> String {
        switch kind {
        case .point: "Moves the cursor"
        case .pinch: "Click; hold to drag"
        case .fist: "Scroll"
        default: defaultAction(for: kind).title
        }
    }
}
