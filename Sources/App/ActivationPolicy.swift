import AppKit
import SwiftUI

@MainActor
enum ActivationPolicy {
    static func apply(hideDockIcon: Bool) {
        let target: NSApplication.ActivationPolicy = hideDockIcon ? .accessory : .regular
        guard NSApp.activationPolicy() != target else { return }
        NSApp.setActivationPolicy(target)
        if !hideDockIcon { NSApp.activate() }
    }
}

@MainActor
enum AppearanceController {
    static func apply(_ appearance: AppearancePreference) {
        switch appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
