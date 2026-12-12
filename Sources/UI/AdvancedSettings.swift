import SwiftUI

struct AdvancedSettings: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        DisclosureGroup("Pose thresholds") {
            threshold("Pinch enter", \.pinchEnter, in: 0.12...0.34, personal: true)
            threshold("Pinch exit", \.pinchExit, in: 0.35...0.75, personal: true)
            threshold("Other fingers open to start pinch", \.otherFingersEnter, in: 0.46...0.95)
            threshold("Other fingers open to keep pinch", \.otherFingersExit, in: 0.15...0.45)
            threshold("Fist enter", \.fistEnter, in: 0.55...0.95, personal: true)
            threshold("Fist exit", \.fistExit, in: 0.15...0.54, personal: true)
            threshold("Held pose enter", \.discreteEnter, in: 0.55...0.95)
            threshold("Held pose exit", \.discreteExit, in: 0.15...0.54)
            threshold("Closing-fist extension drop", \.closingDrop, in: 0.07...0.22)
            threshold("Maximum hand speed for a held pose", \.maxHoldSpeed, in: 0.5...2.5, unit: " hand sizes/s")
            TuningSlider("Minimum hand confidence", value: settings.minimumHandConfidence, in: 0.35...0.95, step: 0.01) {
                settings.minimumHandConfidence = $0
            }
        }
        DisclosureGroup("Gesture timing") {
            TuningSlider("Pinch confirmation", value: Double(settings.gestureSettings.pinchCommitFrames),
                         in: 3...8, step: 1, unit: " frames") {
                settings.setGestureTuning(\.pinchCommitFrames, to: Int($0))
            }
            timing("Pinch hold for drag", \.dragDelay, in: 0.20...1.25)
            timing("Desktop switch hold", \.holdDesktopSwitch, in: 0.30...1.5)
            timing("Thumbs-up hold", \.holdThumbsUp, in: 0.25...1.5)
            timing("Peace hold", \.holdPeace, in: 0.45...1.8)
            timing("Held gesture cooldown", \.cooldown, in: 0.3...2)
            timing("Closing-fist time window", \.closingWindow, in: 0.1...0.35)
            timing("Hand-loss release delay", \.lostTimeout, in: 0.07...0.25)
        }
        DisclosureGroup("Filtering and scrolling") {
            TuningSlider("One Euro minimum cutoff", value: settings.filterMinCutoff, in: 0.2...3, step: 0.05, unit: " Hz") {
                settings.filterMinCutoff = $0
            }
            TuningSlider("One Euro beta", value: settings.filterBeta, in: 0...40, step: 0.5) { settings.filterBeta = $0 }
            TuningSlider("One Euro derivative cutoff", value: settings.derivativeCutoff, in: 0.25...4, step: 0.05, unit: " Hz") {
                settings.derivativeCutoff = $0
            }
            TuningSlider("Scroll speed", value: settings.scrollSpeed, in: 0.25...3, step: 0.05, unit: "×") {
                settings.scrollSpeed = $0
            }
            Toggle("Scroll momentum", isOn: $settings.scrollMomentumEnabled)
            TuningSlider("Momentum decay time", value: settings.scrollMomentumTau, in: 0.1...1, step: 0.01, unit: " s") {
                settings.scrollMomentumTau = $0
            }
            .disabled(!settings.scrollMomentumEnabled)
            TuningSlider("Minimum momentum speed", value: settings.scrollMomentumMinimum, in: 20...250, step: 5, unit: " px/s") {
                settings.scrollMomentumMinimum = $0
            }
            .disabled(!settings.scrollMomentumEnabled)
        }
        Button("Reset advanced settings to defaults") { settings.resetAdvanced() }
    }

    private func threshold(_ title: String, _ key: WritableKeyPath<GestureSettings, Float>,
                           in range: ClosedRange<Double>, unit: String = "", personal: Bool = false) -> some View {
        TuningSlider(title, value: Double(settings.gestureSettings[keyPath: key]), in: range, step: 0.01, unit: unit) {
            settings.setGestureTuning(key, to: Float($0), replacesPersonalThreshold: personal)
        }
    }

    private func timing(_ title: String, _ key: WritableKeyPath<GestureSettings, Double>,
                        in range: ClosedRange<Double>) -> some View {
        TuningSlider(title, value: settings.gestureSettings[keyPath: key], in: range, step: 0.01, unit: " s") {
            settings.setGestureTuning(key, to: $0)
        }
    }
}
