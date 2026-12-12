import SwiftUI
import Observation

enum AppearancePreference: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// User preferences backed by UserDefaults. Thresholds join this in Phase 5.
/// The pipeline never reads this directly; it gets a `Sendable` snapshot.
@MainActor
@Observable
final class SettingsStore {
    static let shared = SettingsStore()

    private enum Key {
        static let hideDockIcon = "hideDockIcon"
        static let appearance = "appearance"
        static let showDebug = "showDebug"
        static let showPreview = "showPreview"
        static let showRing = "showRing"
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let cameraDeviceID = "cameraDeviceID"
        static let captureQuality = "captureQuality"
        static let lightweightMode = "lightweightMode"
        static let targetFrameRate = "targetFrameRate"
        static let trackingHand = "trackingHand"
        static let gestureTuning = "gestureTuning"
        static let minimumHandConfidence = "minimumHandConfidence"
        static let derivativeCutoff = "derivativeCutoff"
        static let scrollMomentumEnabled = "scrollMomentumEnabled"
        static let scrollMomentumTau = "scrollMomentumTau"
        static let scrollMomentumMinimum = "scrollMomentumMinimum"
        static let cursorEnabled = "cursorEnabled"
        static let filterMinCutoff = "filterMinCutoff"
        static let filterBeta = "filterBeta"
        static let calibration = "calibration"
        static let disabledGestures = "disabledGestures"
        static let reverseScroll = "reverseScroll"
        static let scrollSpeed = "scrollSpeed"
        static let dictationEnabled = "dictationEnabled"
        static let dictationLocale = "dictationLocale"
        static let insertionMode = "insertionMode"
        static let gestureActions = "gestureActions"
    }

    @ObservationIgnored private let defaults: UserDefaults

    var hideDockIcon: Bool {
        didSet {
            defaults.set(hideDockIcon, forKey: Key.hideDockIcon)
            ActivationPolicy.apply(hideDockIcon: hideDockIcon)
        }
    }

    var appearance: AppearancePreference {
        didSet {
            defaults.set(appearance.rawValue, forKey: Key.appearance)
            AppearanceController.apply(appearance)
        }
    }

    var showDebug: Bool { didSet { defaults.set(showDebug, forKey: Key.showDebug) } }
    var showPreview: Bool { didSet { defaults.set(showPreview, forKey: Key.showPreview) } }
    var showRing: Bool { didSet { defaults.set(showRing, forKey: Key.showRing) } }
    var hasCompletedOnboarding: Bool { didSet { defaults.set(hasCompletedOnboarding, forKey: Key.hasCompletedOnboarding) } }
    /// Empty means "automatic" (the built-in camera).
    var cameraDeviceID: String { didSet { defaults.set(cameraDeviceID, forKey: Key.cameraDeviceID) } }
    var captureQuality: CaptureQuality { didSet { defaults.set(captureQuality.rawValue, forKey: Key.captureQuality) } }

    static var lightweightDefault: Bool {
        #if arch(x86_64)
        true
        #else
        false
        #endif
    }

    static let frameRateChoices = [15, 20, 24, 30]
    var lightweightMode: Bool { didSet { defaults.set(lightweightMode, forKey: Key.lightweightMode) } }
    var targetFrameRate: Int { didSet { defaults.set(targetFrameRate, forKey: Key.targetFrameRate) } }
    var trackingHand: TrackingHand { didSet { defaults.set(trackingHand.rawValue, forKey: Key.trackingHand) } }
    var minimumHandConfidence: Double { didSet { defaults.set(minimumHandConfidence, forKey: Key.minimumHandConfidence) } }
    var derivativeCutoff: Double { didSet { defaults.set(derivativeCutoff, forKey: Key.derivativeCutoff) } }
    var scrollMomentumEnabled: Bool { didSet { defaults.set(scrollMomentumEnabled, forKey: Key.scrollMomentumEnabled) } }
    var scrollMomentumTau: Double { didSet { defaults.set(scrollMomentumTau, forKey: Key.scrollMomentumTau) } }
    var scrollMomentumMinimum: Double { didSet { defaults.set(scrollMomentumMinimum, forKey: Key.scrollMomentumMinimum) } }
    private var gestureTuning: GestureSettings {
        didSet { defaults.set(try? JSONEncoder().encode(gestureTuning), forKey: Key.gestureTuning) }
    }

    /// Master switch for cursor movement (tracking can stay on for Debug and calibration).
    var cursorEnabled: Bool { didSet { defaults.set(cursorEnabled, forKey: Key.cursorEnabled) } }
    /// One Euro filter: lower = steadier when still.
    var filterMinCutoff: Double { didSet { defaults.set(filterMinCutoff, forKey: Key.filterMinCutoff) } }
    /// One Euro filter: higher = less lag on fast moves.
    var filterBeta: Double { didSet { defaults.set(filterBeta, forKey: Key.filterBeta) } }
    var calibration: Calibration {
        didSet { defaults.set(try? JSONEncoder().encode(calibration), forKey: Key.calibration) }
    }

    var disabledGestures: Set<GestureKind> {
        didSet { defaults.set(disabledGestures.map(\.rawValue).sorted(), forKey: Key.disabledGestures) }
    }
    var reverseScroll: Bool { didSet { defaults.set(reverseScroll, forKey: Key.reverseScroll) } }
    /// Multiplier on the base scroll gain (0.25…3).
    var scrollSpeed: Double { didSet { defaults.set(scrollSpeed, forKey: Key.scrollSpeed) } }

    static let baseScrollGain: Double = 4000

    /// Only the gestures the user changed; the rest use `ActionRegistry.defaultAction`.
    var gestureActions: [GestureKind: GestureAction] {
        didSet { defaults.set(try? JSONEncoder().encode(gestureActions), forKey: Key.gestureActions) }
    }

    func action(for kind: GestureKind) -> GestureAction { ActionRegistry.action(for: kind, in: gestureActions) }

    func setAction(_ action: GestureAction, for kind: GestureKind) {
        gestureActions[kind] = action == ActionRegistry.defaultAction(for: kind) ? nil : action
    }

    func resetGestureActions() { gestureActions = [:] }

    var dictationEnabled: Bool { didSet { defaults.set(dictationEnabled, forKey: Key.dictationEnabled) } }
    /// Locale identifier; empty = the system language.
    var dictationLocale: String { didSet { defaults.set(dictationLocale, forKey: Key.dictationLocale) } }
    var insertionMode: InsertionMode { didSet { defaults.set(insertionMode.rawValue, forKey: Key.insertionMode) } }

    var resolvedDictationLocale: Locale {
        dictationLocale.isEmpty ? Locale.current : Locale(identifier: dictationLocale)
    }

    func isEnabled(_ kind: GestureKind) -> Bool { !disabledGestures.contains(kind) }

    func setEnabled(_ kind: GestureKind, _ on: Bool) {
        if on { disabledGestures.remove(kind) } else { disabledGestures.insert(kind) }
    }

    var personalInfluence: Double {
        didSet { defaults.set(personalInfluence, forKey: "personalInfluence") }
    }
    var personalThresholds: ThresholdSuggestion? {
        didSet { defaults.set(try? JSONEncoder().encode(personalThresholds), forKey: "personalThresholds") }
    }

    var gestureSettings: GestureSettings {
        var g = gestureTuning
        g.disabled = disabledGestures
        if let thresholds = personalThresholds {
            g.pinchEnter = thresholds.pinchEnter
            g.pinchExit = thresholds.pinchExit
            g.fistEnter = thresholds.fistEnter
            g.fistExit = thresholds.fistExit
        }
        return g
    }

    func setGestureTuning<Value>(_ key: WritableKeyPath<GestureSettings, Value>, to value: Value,
                                 replacesPersonalThreshold: Bool = false) {
        if replacesPersonalThreshold, personalThresholds != nil {
            var current = gestureSettings
            current.disabled = []
            current[keyPath: key] = value
            gestureTuning = current
            personalThresholds = nil
        } else {
            gestureTuning[keyPath: key] = value
        }
    }

    func resetAdvanced() {
        gestureTuning = GestureSettings()
        personalThresholds = nil
        minimumHandConfidence = 0.5
        scrollSpeed = 1
        scrollMomentumEnabled = true
        scrollMomentumTau = 0.35
        scrollMomentumMinimum = 60
        resetFilter()
    }

    static let defaultFilter = OneEuroFilter2D.Parameters()

    var filterParameters: OneEuroFilter2D.Parameters {
        OneEuroFilter2D.Parameters(minCutoff: filterMinCutoff, beta: filterBeta,
                                   derivativeCutoff: derivativeCutoff)
    }

    func resetFilter() {
        filterMinCutoff = Self.defaultFilter.minCutoff
        filterBeta = Self.defaultFilter.beta
        derivativeCutoff = Self.defaultFilter.derivativeCutoff
    }

    var captureConfig: CaptureConfig {
        let fps = Self.frameRateChoices.contains(targetFrameRate) ? targetFrameRate : 30
        return CaptureConfig(deviceID: cameraDeviceID.isEmpty ? nil : cameraDeviceID,
                             quality: lightweightMode ? .standard : captureQuality,
                             frameRate: lightweightMode ? min(20, fps) : fps)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        personalInfluence = defaults.object(forKey: "personalInfluence") == nil
            ? 0.35 : min(1, max(0, defaults.double(forKey: "personalInfluence")))
        personalThresholds = defaults.data(forKey: "personalThresholds").flatMap {
            try? JSONDecoder().decode(ThresholdSuggestion.self, from: $0)
        }
        defaults.register(defaults: [
            Key.hideDockIcon: false,
            Key.appearance: AppearancePreference.system.rawValue,
            Key.showDebug: false,
            Key.showPreview: true,
            Key.showRing: true,
            Key.hasCompletedOnboarding: false,
            Key.cameraDeviceID: "",
            Key.captureQuality: CaptureQuality.standard.rawValue,
            Key.lightweightMode: Self.lightweightDefault,
            Key.targetFrameRate: 30,
            Key.trackingHand: TrackingHand.either.rawValue,
            Key.minimumHandConfidence: 0.5,
            Key.derivativeCutoff: Self.defaultFilter.derivativeCutoff,
            Key.scrollMomentumEnabled: true,
            Key.scrollMomentumTau: 0.35,
            Key.scrollMomentumMinimum: 60.0,
            Key.cursorEnabled: true,
            Key.filterMinCutoff: Self.defaultFilter.minCutoff,
            Key.filterBeta: Self.defaultFilter.beta,
            Key.reverseScroll: false,
            Key.scrollSpeed: 1.0,
            Key.dictationEnabled: true,
            Key.dictationLocale: "",
            Key.insertionMode: InsertionMode.type.rawValue,
        ])
        hideDockIcon = defaults.bool(forKey: Key.hideDockIcon)
        appearance = AppearancePreference(rawValue: defaults.string(forKey: Key.appearance) ?? "") ?? .system
        showDebug = defaults.bool(forKey: Key.showDebug)
        showPreview = defaults.bool(forKey: Key.showPreview)
        showRing = defaults.bool(forKey: Key.showRing)
        hasCompletedOnboarding = defaults.bool(forKey: Key.hasCompletedOnboarding)
        cameraDeviceID = defaults.string(forKey: Key.cameraDeviceID) ?? ""
        captureQuality = CaptureQuality(rawValue: defaults.string(forKey: Key.captureQuality) ?? "") ?? .standard
        lightweightMode = defaults.bool(forKey: Key.lightweightMode)
        let savedFrameRate = defaults.integer(forKey: Key.targetFrameRate)
        targetFrameRate = Self.frameRateChoices.contains(savedFrameRate) ? savedFrameRate : 30
        trackingHand = TrackingHand(rawValue: defaults.string(forKey: Key.trackingHand) ?? "") ?? .either
        gestureTuning = defaults.data(forKey: Key.gestureTuning)
            .flatMap { try? JSONDecoder().decode(GestureSettings.self, from: $0) } ?? GestureSettings()
        minimumHandConfidence = defaults.double(forKey: Key.minimumHandConfidence)
        derivativeCutoff = defaults.double(forKey: Key.derivativeCutoff)
        scrollMomentumEnabled = defaults.bool(forKey: Key.scrollMomentumEnabled)
        scrollMomentumTau = defaults.double(forKey: Key.scrollMomentumTau)
        scrollMomentumMinimum = defaults.double(forKey: Key.scrollMomentumMinimum)
        cursorEnabled = defaults.bool(forKey: Key.cursorEnabled)
        filterMinCutoff = defaults.double(forKey: Key.filterMinCutoff)
        filterBeta = defaults.double(forKey: Key.filterBeta)
        disabledGestures = Set((defaults.stringArray(forKey: Key.disabledGestures) ?? []).compactMap(GestureKind.init(rawValue:)))
        reverseScroll = defaults.bool(forKey: Key.reverseScroll)
        scrollSpeed = defaults.double(forKey: Key.scrollSpeed)
        dictationEnabled = defaults.bool(forKey: Key.dictationEnabled)
        dictationLocale = defaults.string(forKey: Key.dictationLocale) ?? ""
        insertionMode = InsertionMode(rawValue: defaults.string(forKey: Key.insertionMode) ?? "") ?? .type
        gestureActions = defaults.data(forKey: Key.gestureActions)
            .flatMap { try? JSONDecoder().decode([GestureKind: GestureAction].self, from: $0) } ?? [:]
        calibration = defaults.data(forKey: Key.calibration)
            .flatMap { try? JSONDecoder().decode(Calibration.self, from: $0) }
            .flatMap { $0.isValid ? $0 : nil } ?? .standard
    }
}
