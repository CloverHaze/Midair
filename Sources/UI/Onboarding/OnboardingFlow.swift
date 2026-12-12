import Foundation

/// The onboarding pages and navigation. Pure, so it can be unit tested.
enum OnboardingStep: Int, CaseIterable, Sendable {
    case welcome, privacy, permissions, calibration, tutorial, training

    var title: String {
        switch self {
        case .welcome: "Welcome to Midair"
        case .privacy: "Private by design"
        case .permissions: "Permissions"
        case .calibration: "Calibrate"
        case .tutorial: "Learn the gestures"
        case .training: "Train my hand"
        }
    }
}

struct OnboardingFlow: Equatable, Sendable {
    private(set) var step: OnboardingStep = .welcome

    var isFirst: Bool { step == .welcome }
    var isLast: Bool { step == OnboardingStep.allCases.last }
    var progress: Double { Double(step.rawValue) / Double(OnboardingStep.allCases.count - 1) }

    /// The user can always continue; missing required permissions just get a warning.
    /// (Principle: never trap someone in setup. Home shows what's missing.)
    func warnsBeforeContinuing(requiredPermissionsGranted: Bool) -> Bool {
        step == .permissions && !requiredPermissionsGranted
    }

    mutating func next() {
        if let n = OnboardingStep(rawValue: step.rawValue + 1) { step = n }
    }

    mutating func back() {
        if let p = OnboardingStep(rawValue: step.rawValue - 1) { step = p }
    }

    mutating func go(to s: OnboardingStep) { step = s }
}
