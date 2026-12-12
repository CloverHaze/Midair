import XCTest
@testable import Midair

final class KeyComboTests: XCTestCase {
    func testDisplayOrderAndLabels() {
        let k = KeyCombo(keyCode: 40, modifiers: CGEventFlags([.maskCommand, .maskShift, .maskControl, .maskAlternate]).rawValue, keyLabel: "K")
        XCTAssertEqual(k.display, "⌃⌥⇧⌘K")
        XCTAssertEqual(KeyCombo.label(forKeyCode: 123, characters: nil), "←")
        XCTAssertEqual(KeyCombo.label(forKeyCode: 49, characters: " "), "Space")
        XCTAssertEqual(KeyCombo.label(forKeyCode: 103, characters: nil), "F11")
        XCTAssertEqual(KeyCombo.label(forKeyCode: 0, characters: "a"), "A")
    }

    func testShortcutRules() {
        let cmd = CGEventFlags.maskCommand.rawValue
        XCTAssertEqual(ShortcutRules.check(KeyCombo(keyCode: 0, modifiers: 0, keyLabel: "A")),
                       .rejected("Add ⌘, ⌥, ⌃ or ⇧, so a gesture can't type a plain letter."))
        XCTAssertEqual(ShortcutRules.check(KeyCombo(keyCode: 0, modifiers: cmd, keyLabel: "A")), .ok)
        XCTAssertNotEqual(ShortcutRules.check(KeyCombo(keyCode: 12, modifiers: cmd, keyLabel: "Q")), .ok, "⌘Q is refused")
        XCTAssertEqual(ShortcutRules.check(KeyCombo(keyCode: 12, modifiers: cmd | CGEventFlags.maskShift.rawValue, keyLabel: "Q")), .ok)
        XCTAssertEqual(ShortcutRules.check(KeyCombo(keyCode: 96, modifiers: 0, keyLabel: "F5")), .ok, "function keys alone are fine")
    }
}

final class SymbolicHotKeysTests: XCTestCase {
    func testMissingEntryMeansDefaultAndEnabled() {
        let e = SymbolicHotKeys.entry(.spaceLeft, in: nil)
        XCTAssertTrue(e.enabled)
        XCTAssertEqual(e.combo.keyCode, 123)
        XCTAssertTrue(e.combo.flags.contains(.maskControl))
    }

    func testDisabledEntry() {
        let dict: [String: Any] = ["79": ["enabled": false, "value": ["parameters": [65535, 123, 8650752], "type": "standard"]]]
        XCTAssertFalse(SymbolicHotKeys.entry(.spaceLeft, in: dict).enabled)
        XCTAssertTrue(SymbolicHotKeys.entry(.spaceRight, in: dict).enabled, "other entries unaffected")
    }

    func testCustomShortcutIsUsed() {
        // User changed "Move right a space" to ⌥⌘→ ... stored as enabled 1 (Int), keycode 124.
        let mods = Int(CGEventFlags([.maskAlternate, .maskCommand]).rawValue)
        let dict: [String: Any] = ["81": ["enabled": 1, "value": ["parameters": [65535, 124, mods], "type": "standard"]]]
        let e = SymbolicHotKeys.entry(.spaceRight, in: dict)
        XCTAssertTrue(e.enabled)
        XCTAssertEqual(e.combo.keyCode, 124)
        XCTAssertEqual(e.combo.flags, [.maskAlternate, .maskCommand])
        XCTAssertEqual(e.combo.display, "⌥⌘→")
    }

    /// What this Mac actually stores when the shortcut was toggled but never changed: `{enabled = 1;}`.
    func testEnabledFlagWithoutValueUsesDefaultCombo() {
        let dict: [String: Any] = ["79": ["enabled": NSNumber(value: 1)], "81": ["enabled": NSNumber(value: 0)]]
        XCTAssertEqual(SymbolicHotKeys.entry(.spaceLeft, in: dict), .init(enabled: true, combo: SymbolicHotKeys.ID.spaceLeft.defaultCombo))
        XCTAssertFalse(SymbolicHotKeys.entry(.spaceRight, in: dict).enabled)
    }

    func testMalformedEntryFallsBackToDefaultCombo() {
        let dict: [String: Any] = ["79": ["enabled": true, "value": ["parameters": [65535]]]]
        XCTAssertEqual(SymbolicHotKeys.entry(.spaceLeft, in: dict).combo, SymbolicHotKeys.ID.spaceLeft.defaultCombo)
    }

    func testRequirements() {
        XCTAssertEqual(SymbolicHotKeys.requirement(for: .desktopLeft), .spaceLeft)
        XCTAssertNil(SymbolicHotKeys.requirement(for: .missionControl), "Mission Control is launched directly")
    }
}

@MainActor
final class FakeSystemActions: SystemActions {
    var opened: [String] = []
    var missionControlArgs: [String?] = []
    var media: [Int32] = []
    var installed: Set<String> = ["com.apple.Safari"]

    func openApp(bundleID: String) -> Bool {
        guard installed.contains(bundleID) else { return false }
        opened.append(bundleID)
        return true
    }
    func missionControl(argument: String?) { missionControlArgs.append(argument) }
    func mediaKey(_ key: Int32) { media.append(key) }
}

@MainActor
final class ActionPerformerTests: XCTestCase {
    private var poster: RecordingEventPoster!
    private var system: FakeSystemActions!

    private func performer(hotKeys: [String: Any]? = nil) -> ActionPerformer {
        poster = RecordingEventPoster()
        system = FakeSystemActions()
        return ActionPerformer(poster: poster, system: system, hotKeys: { hotKeys })
    }

    func testDesktopSwitchPressesTheSystemShortcut() {
        let p = performer()
        XCTAssertEqual(p.perform(.desktopLeft), .done)
        XCTAssertEqual(p.perform(.desktopRight), .done)
        XCTAssertEqual(poster.keys.map(\.0), [123, 124])
        XCTAssertTrue(poster.keys.allSatisfy { $0.1.contains(.maskControl) })
    }

    func testDesktopSwitchUsesTheUsersCustomShortcut() {
        let mods = Int(CGEventFlags([.maskAlternate, .maskCommand]).rawValue)
        let p = performer(hotKeys: ["79": ["enabled": true, "value": ["parameters": [65535, 0, mods]]]])
        _ = p.perform(.desktopLeft)
        XCTAssertEqual(poster.keys.first?.0, 0)
        XCTAssertEqual(poster.keys.first?.1, [.maskAlternate, .maskCommand])
    }

    func testDisabledSystemShortcutExplainsInsteadOfPressing() {
        let p = performer(hotKeys: ["81": ["enabled": false]])
        guard case .failed(let message) = p.perform(.desktopRight) else { return XCTFail("should fail") }
        XCTAssertTrue(message.contains("Move right a space"))
        XCTAssertTrue(poster.keys.isEmpty)
    }

    func testMissionControlFamilyLaunchesMissionControl() {
        let p = performer()
        _ = p.perform(.missionControl)
        _ = p.perform(.appExpose)
        _ = p.perform(.showDesktop)
        XCTAssertEqual(system.missionControlArgs, [nil, "2", "1"])
        XCTAssertTrue(poster.keys.isEmpty)
    }

    func testMediaKeys() {
        let p = performer()
        for a: GestureAction in [.playPause, .nextTrack, .previousTrack, .volumeUp, .volumeDown, .mute] { _ = p.perform(a) }
        XCTAssertEqual(system.media, [16, 17, 18, 0, 1, 7])
    }

    func testShortcutOpenAppStopAndNothing() {
        let p = performer()
        let combo = KeyCombo(keyCode: 40, modifiers: CGEventFlags([.maskCommand, .maskShift]).rawValue, keyLabel: "K")
        XCTAssertEqual(p.perform(.shortcut(combo)), .done)
        XCTAssertEqual(poster.keys.first?.0, 40)
        XCTAssertEqual(poster.keys.first?.1, [.maskCommand, .maskShift])
        XCTAssertEqual(p.perform(.openApp(bundleID: "com.apple.Safari", name: "Safari")), .done)
        XCTAssertEqual(system.opened, ["com.apple.Safari"])
        XCTAssertEqual(p.perform(.openApp(bundleID: "com.example.gone", name: "Gone")), .failed("Gone isn't installed any more."))
        XCTAssertEqual(p.perform(.stopTracking), .stopTracking)
        XCTAssertEqual(p.perform(.none), .done)
        XCTAssertEqual(poster.keys.count, 1)
    }
}

@MainActor
final class GestureMappingSettingsTests: XCTestCase {
    private func store() -> (SettingsStore, UserDefaults) {
        let d = UserDefaults(suiteName: "MidairTests-\(UUID().uuidString)")!
        return (SettingsStore(defaults: d), d)
    }

    func testDefaults() {
        let (s, _) = store()
        XCTAssertEqual(s.action(for: .thumbLeft), .desktopLeft)
        XCTAssertEqual(s.action(for: .thumbRight), .desktopRight)
        XCTAssertEqual(s.action(for: .thumbsUp), .missionControl)
        XCTAssertEqual(s.action(for: .peace), .stopTracking)
        XCTAssertEqual(ActionRegistry.remappable, [.thumbLeft, .thumbRight, .thumbsUp, .peace])
    }

    func testRemapPersistsAndResetRestores() {
        let (s, d) = store()
        let combo = KeyCombo(keyCode: 1, modifiers: CGEventFlags.maskCommand.rawValue, keyLabel: "S")
        s.setAction(.shortcut(combo), for: .thumbsUp)
        s.setAction(.openApp(bundleID: "com.apple.Safari", name: "Safari"), for: .peace)
        let reloaded = SettingsStore(defaults: d)
        XCTAssertEqual(reloaded.action(for: .thumbsUp), .shortcut(combo))
        XCTAssertEqual(reloaded.action(for: .peace), .openApp(bundleID: "com.apple.Safari", name: "Safari"))
        reloaded.resetGestureActions()
        XCTAssertEqual(SettingsStore(defaults: d).action(for: .thumbsUp), .missionControl)
    }

    func testChoosingTheDefaultStoresNothing() {
        let (s, _) = store()
        s.setAction(.playPause, for: .thumbsUp)
        s.setAction(.missionControl, for: .thumbsUp)
        XCTAssertTrue(s.gestureActions.isEmpty)
    }

    func testEveryActionRoundTripsThroughJSON() throws {
        let all = GestureAction.simple + [.shortcut(KeyCombo(keyCode: 3, modifiers: 0x100000, keyLabel: "F")),
                                          .openApp(bundleID: "com.x", name: "X")]
        let data = try JSONEncoder().encode(all)
        XCTAssertEqual(try JSONDecoder().decode([GestureAction].self, from: data), all)
        let mapping: [GestureKind: GestureAction] = [.peace: .mute]
        let json = String(decoding: try JSONEncoder().encode(mapping), as: UTF8.self)
        XCTAssertTrue(json.contains("\"peace\""), "mapping is a readable object: \(json)")
    }
}
