import ApplicationServices
import CoreGraphics

/// Is the cursor over somewhere you can type? Asked once when a pinch starts.
/// Needs the Accessibility permission (which Midair already requires).
enum AXFocus {
    static let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
    /// Roles whose value is settable but that aren't text, even if they report a string value.
    static let nonTextRoles: Set<String> = ["AXSlider", "AXCheckBox", "AXRadioButton", "AXPopUpButton",
                                            "AXIncrementor", "AXColorWell", "AXDisclosureTriangle", "AXStaticText"]

    /// Pure decision for one element (tested).
    static func isTextInput(role: String?, subrole: String?, valueSettable: Bool, valueIsString: Bool) -> Bool {
        if let role, textRoles.contains(role) { return true }
        if subrole == "AXSearchField" || subrole == "AXSecureTextField" { return true }
        if let role, nonTextRoles.contains(role) { return false }
        return valueSettable && valueIsString
    }

    /// `point` is in CG global coordinates (top-left origin), which is also what AX uses.
    /// Checks the element and up to three ancestors (web text fields often report a child element).
    static func isTextInput(at point: CGPoint) -> Bool {
        let system = AXUIElementCreateSystemWide()
        // Never let a hung app stall the tracking pipeline.
        AXUIElementSetMessagingTimeout(system, 0.05)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
              var element = hit else { return false }
        for _ in 0..<4 {
            if check(element) { return true }
            guard let parent: AXUIElement = attribute(element, kAXParentAttribute) else { break }
            element = parent
        }
        return false
    }

    private static func check(_ e: AXUIElement) -> Bool {
        let role: String? = attribute(e, kAXRoleAttribute)
        let subrole: String? = attribute(e, kAXSubroleAttribute)
        var settable = DarwinBoolean(false)
        let settableOK = AXUIElementIsAttributeSettable(e, kAXValueAttribute as CFString, &settable) == .success
        var value: CFTypeRef?
        let isString = AXUIElementCopyAttributeValue(e, kAXValueAttribute as CFString, &value) == .success
            && value.map { CFGetTypeID($0) == CFStringGetTypeID() } == true
        return isTextInput(role: role, subrole: subrole, valueSettable: settableOK && settable.boolValue, valueIsString: isString)
    }

    private static func attribute<T>(_ e: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success else { return nil }
        return value as? T
    }
}
