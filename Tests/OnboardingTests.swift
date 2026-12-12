import XCTest
@testable import Midair

final class OnboardingTests: XCTestCase {
    func testStepsInOrder() {
        XCTAssertEqual(OnboardingStep.allCases, [.welcome, .privacy, .permissions, .calibration, .tutorial, .training])
    }

    func testNavigationClampsAtEnds() {
        var flow = OnboardingFlow()
        flow.back()
        XCTAssertEqual(flow.step, .welcome)
        XCTAssertTrue(flow.isFirst)
        for _ in 0..<20 { flow.next() }
        XCTAssertEqual(flow.step, .training)
        XCTAssertTrue(flow.isLast)
        XCTAssertEqual(flow.progress, 1)
    }

    func testWarnsOnlyOnPermissionsPageWhenMissing() {
        var flow = OnboardingFlow()
        XCTAssertFalse(flow.warnsBeforeContinuing(requiredPermissionsGranted: false))
        flow.go(to: .permissions)
        XCTAssertTrue(flow.warnsBeforeContinuing(requiredPermissionsGranted: false))
        XCTAssertFalse(flow.warnsBeforeContinuing(requiredPermissionsGranted: true))
    }

    func testRequiredPermissions() {
        XCTAssertEqual(PermissionKind.allCases.filter(\.isRequired), [.camera, .accessibility])
    }

    @MainActor
    func testSpeechAuthorizationReplyCanArriveOnBackgroundQueue() async {
        let status = await PermissionsCenter.requestSpeechAuthorization { reply in
            DispatchQueue.global().async {
                reply(.authorized)
            }
        }
        XCTAssertEqual(PermissionState(status), .granted)
    }

    func testSettingsDeepLinksAreLocalSystemSettingsURLs() {
        for kind in PermissionKind.allCases {
            XCTAssertEqual(kind.settingsURL.scheme, "x-apple.systempreferences", "\(kind) must never link to the web")
            XCTAssertTrue(kind.settingsURL.absoluteString.contains("Privacy_"))
        }
    }
}
