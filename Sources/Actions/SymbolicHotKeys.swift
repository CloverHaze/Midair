import Foundation

/// The system's own shortcuts (System Settings → Keyboard → Keyboard Shortcuts), read from
/// `com.apple.symbolichotkeys`, so Midair presses whatever the user has set and knows when one is off.
enum SymbolicHotKeys {
    enum ID: Int, CaseIterable, Sendable {
        case missionControl = 32
        case appWindows = 33
        case showDesktop = 36
        case spaceLeft = 79
        case spaceRight = 81

        var title: String {
            switch self {
            case .missionControl: "Mission Control"
            case .appWindows: "Application windows"
            case .showDesktop: "Show Desktop"
            case .spaceLeft: "Move left a space"
            case .spaceRight: "Move right a space"
            }
        }

        /// macOS defaults, used when the user never changed the shortcut (no entry stored).
        var defaultCombo: KeyCombo {
            let ctrlFnArrow: UInt64 = 0x840000 // control + fn, as macOS stores arrow shortcuts
            switch self {
            case .missionControl: return KeyCombo(keyCode: 126, modifiers: ctrlFnArrow, keyLabel: "↑")
            case .appWindows: return KeyCombo(keyCode: 125, modifiers: ctrlFnArrow, keyLabel: "↓")
            case .showDesktop: return KeyCombo(keyCode: 103, modifiers: 0x800000, keyLabel: "F11")
            case .spaceLeft: return KeyCombo(keyCode: 123, modifiers: ctrlFnArrow, keyLabel: "←")
            case .spaceRight: return KeyCombo(keyCode: 124, modifiers: ctrlFnArrow, keyLabel: "→")
            }
        }
    }

    struct Entry: Equatable, Sendable {
        var enabled: Bool
        var combo: KeyCombo
    }

    /// Pure parse of the `AppleSymbolicHotKeys` dictionary (tested).
    static func entry(_ id: ID, in hotKeys: [String: Any]?) -> Entry {
        guard let raw = hotKeys?[String(id.rawValue)] as? [String: Any] else {
            return Entry(enabled: true, combo: id.defaultCombo)
        }
        let enabled = (raw["enabled"] as? Bool) ?? ((raw["enabled"] as? Int).map { $0 != 0 } ?? true)
        guard let value = raw["value"] as? [String: Any],
              let params = value["parameters"] as? [Int], params.count >= 3,
              params[1] >= 0, params[1] < 0xFFFF else {
            return Entry(enabled: enabled, combo: id.defaultCombo)
        }
        let code = UInt16(params[1])
        let scalar = params[0] < 0xFFFF ? UnicodeScalar(params[0]).map { String(Character($0)) } : nil
        return Entry(enabled: enabled,
                     combo: KeyCombo(keyCode: code, modifiers: UInt64(params[2]),
                                     keyLabel: KeyCombo.label(forKeyCode: code, characters: scalar)))
    }

    static func current() -> [String: Any]? {
        CFPreferencesAppSynchronize("com.apple.symbolichotkeys" as CFString)
        return CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString) as? [String: Any]
    }

    /// The hot key an action relies on, if any.
    static func requirement(for action: GestureAction) -> ID? {
        switch action {
        case .desktopLeft: .spaceLeft
        case .desktopRight: .spaceRight
        default: nil
        }
    }

    static func disabledMessage(_ id: ID) -> String {
        "“\(id.title)” is turned off. Turn it on in System Settings → Keyboard → Keyboard Shortcuts → Mission Control."
    }
}
