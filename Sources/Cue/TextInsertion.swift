import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Keep an editor identity, never its contents. Only address that element;
/// simulated keystrokes could land in a different app after the focus check.
@MainActor
struct TextInsertion {
    struct Editor {
        let pid: pid_t
        let identity: AnyHashable
        let replaceSelection: @MainActor (String) -> Bool
    }

    let focused: @MainActor () -> Editor?

    func insert(_ text: String, into original: Editor?) -> String? {
        guard let original, let current = focused(),
              current.pid == original.pid, current.identity == original.identity else {
            return "Not inserted. Use Copy Last."
        }
        // A timeout doesn't tell us whether the editor applied the edit. Never retry.
        guard current.replaceSelection(text) else { return "Check the editor before pasting again." }
        return nil
    }

    static func supports(role: String, subrole: String?, secureInput: Bool) -> Bool {
        !secureInput && subrole != kAXSecureTextFieldSubrole
            && [kAXTextAreaRole, kAXTextFieldRole, kAXComboBoxRole].contains(role)
    }

    static func systemFocus() -> Editor? {
        guard AXIsProcessTrusted(), let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              pid != getpid() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.05)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let element = value as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.05)
        var owner: pid_t = 0
        var role: CFTypeRef?
        var subrole: CFTypeRef?
        var writable = DarwinBoolean(false)
        let selected = kAXSelectedTextAttribute as CFString
        guard AXUIElementGetPid(element, &owner) == .success, owner == pid,
              AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role) == .success,
              let role = role as? String else { return nil }
        switch AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole) {
        case .success: guard subrole is String else { return nil }
        case .attributeUnsupported, .noValue: break
        default: return nil
        }
        guard supports(role: role, subrole: subrole as? String, secureInput: IsSecureEventInputEnabled()),
              AXUIElementIsAttributeSettable(element, selected, &writable) == .success, writable.boolValue,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return nil }
        return Editor(pid: pid, identity: element) { text in
            var focused: CFTypeRef?
            guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
                  let focused, CFEqual(focused, element), !IsSecureEventInputEnabled(),
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return false }
            return AXUIElementSetAttributeValue(element, selected, text as CFString) == .success
        }
    }
}
