import AppKit
import CoreGraphics

/// Things that aren't key presses: launching apps and media keys. A protocol so tests can record them.
@MainActor
protocol SystemActions: AnyObject {
    /// Returns false if no app with that bundle ID is installed.
    func openApp(bundleID: String) -> Bool
    /// Launches Mission Control; argument "2" shows the app's windows, "1" shows the desktop.
    func missionControl(argument: String?)
    func mediaKey(_ key: Int32)
}

/// Carries out a gesture's action on the main actor. Pure dispatch: everything system-facing goes
/// through `EventPoster` (keys) and `SystemActions` (apps, media).
@MainActor
final class ActionPerformer {
    enum Outcome: Equatable {
        case done
        case stopTracking
        case failed(String)
    }

    // NX_KEYTYPE_* (IOKit/hidsystem/ev_keymap.h)
    static let soundUp: Int32 = 0, soundDown: Int32 = 1, mute: Int32 = 7
    static let play: Int32 = 16, next: Int32 = 17, previous: Int32 = 18

    private let poster: EventPoster
    private let system: SystemActions
    private let hotKeys: () -> [String: Any]?

    init(poster: EventPoster = CGEventPoster(), system: SystemActions = WorkspaceActions(),
         hotKeys: @escaping () -> [String: Any]? = SymbolicHotKeys.current) {
        self.poster = poster
        self.system = system
        self.hotKeys = hotKeys
    }

    func perform(_ action: GestureAction) -> Outcome {
        switch action {
        case .desktopLeft: return press(.spaceLeft)
        case .desktopRight: return press(.spaceRight)
        case .missionControl: system.missionControl(argument: nil)
        case .appExpose: system.missionControl(argument: "2")
        case .showDesktop: system.missionControl(argument: "1")
        case .playPause: system.mediaKey(Self.play)
        case .nextTrack: system.mediaKey(Self.next)
        case .previousTrack: system.mediaKey(Self.previous)
        case .volumeUp: system.mediaKey(Self.soundUp)
        case .volumeDown: system.mediaKey(Self.soundDown)
        case .mute: system.mediaKey(Self.mute)
        case .shortcut(let k): poster.key(CGKeyCode(k.keyCode), flags: k.flags)
        case .openApp(let id, let name):
            if !system.openApp(bundleID: id) { return .failed("\(name) isn't installed any more.") }
        case .stopTracking: return .stopTracking
        case .none: break
        }
        return .done
    }

    /// Presses the system shortcut as the user has it set, or explains that it's off.
    private func press(_ id: SymbolicHotKeys.ID) -> Outcome {
        let entry = SymbolicHotKeys.entry(id, in: hotKeys())
        guard entry.enabled else { return .failed(SymbolicHotKeys.disabledMessage(id)) }
        poster.key(CGKeyCode(entry.combo.keyCode), flags: entry.combo.flags)
        return .done
    }
}

final class WorkspaceActions: SystemActions {
    static let missionControlBundleID = "com.apple.exposelauncher"

    func openApp(bundleID: String) -> Bool {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return false }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        return true
    }

    func missionControl(argument: String?) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.missionControlBundleID) else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        if let argument { config.arguments = [argument] }
        NSWorkspace.shared.openApplication(at: url, configuration: config)
    }

    func mediaKey(_ key: Int32) {
        for down in [true, false] {
            let state: Int = down ? 0xA : 0xB
            let event = NSEvent.otherEvent(
                with: .systemDefined, location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                timestamp: 0, windowNumber: 0, context: nil,
                subtype: 8, data1: (Int(key) << 16) | (state << 8), data2: -1)
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}
