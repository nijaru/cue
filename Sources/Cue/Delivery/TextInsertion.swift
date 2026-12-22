import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Track editor identity, selection offsets and clipboard generation, never surrounding text.
@MainActor
final class TextInsertion {
    struct Editor {
        let pid: pid_t
        let identity: AnyHashable
        var selection: CFRange? = nil

        func matches(_ other: Editor?) -> Bool {
            guard let other else { return false }
            return pid == other.pid && identity == other.identity
                && selection?.location == other.selection?.location && selection?.length == other.selection?.length
        }
    }

    struct Focus {
        var editor: Editor?
        var secure = false
    }

    struct Target {
        let automatic: Bool
        let editor: Editor?
        let generation: Int?
    }

    private struct Continuation {
        let pid: pid_t
        let identity: AnyHashable
        let caret: Int?
        let generation: Int
        let expires: ContinuousClock.Instant
    }

    private var previous: Continuation?
    func interrupt() { previous = nil }

    private let inspect: @MainActor () -> Focus
    private let clipboard: PasteClipboard
    private let post: @MainActor (pid_t) -> Bool

    init(clipboard: PasteClipboard, inspect: @escaping @MainActor () -> Focus,
         post: @escaping @MainActor (pid_t) -> Bool) {
        self.clipboard = clipboard
        self.inspect = inspect
        self.post = post
    }

    static let system = TextInsertion(clipboard: PasteClipboard(.general), inspect: systemFocus, post: PasteShortcut.post)

    func finish() { clipboard.settle() }

    func target(automatic: Bool = true) -> Target {
        let focus = inspect()
        return Target(automatic: automatic, editor: automatic && !focus.secure ? focus.editor : nil,
                      generation: focus.secure ? nil : clipboard.generation)
    }

    func insert(_ text: String, into target: Target, unread: @escaping @MainActor () -> Void = {}) -> String? {
        let prior = previous
        interrupt()
        let current = inspect()
        let manual = "Not inserted. Choose Copy Last in Cue."
        let changed = "Clipboard changed. Choose Copy Last in Cue."
        guard !current.secure, let generation = target.generation else { return manual }
        guard clipboard.generation == generation else { return changed }

        func copy(_ message: String?) -> String? {
            guard clipboard.copy(text, expected: generation) else { return manual }
            return message
        }
        guard target.automatic else { return copy(nil) }
        guard Self.safeForTerminal(text) else {
            return copy("Control characters detected. Copied to clipboard.")
        }
        guard let editor = target.editor else { return copy("Couldn’t confirm the editor. Copied to clipboard.") }
        guard editor.matches(current.editor) else { return copy("Focus changed. Copied to clipboard.") }

        var output = text
        if let prior, prior.pid == editor.pid, prior.identity == editor.identity,
           prior.generation == generation, prior.caret == editor.selection?.location,
           (editor.selection?.length ?? 0) == 0, prior.expires > .now,
           let first = text.first, !first.isWhitespace, !".,!?;:%)]}…’、。！？，：；".contains(first),
           text.prefix(1).firstMatch(of: /[\p{Han}\p{Hiragana}\p{Katakana}]/) == nil {
            output = " " + text
        }

        let sent = clipboard.paste(output, expected: generation, post: {
            let latest = inspect()
            guard !latest.secure, editor.matches(latest.editor), clipboard.generation == generation else { return false }
            return post(editor.pid)
        }, unread: unread)
        guard sent else {
            if clipboard.generation != generation { return changed }
            return manual
        }
        if let last = text.last, !last.isWhitespace, !"([{“‘/".contains(last) {
            previous = Continuation(pid: editor.pid, identity: editor.identity,
                caret: editor.selection.map { $0.location + output.utf16.count },
                generation: generation, expires: .now + .seconds(90))
        }
        return nil
    }

    static func supports(role: String, subrole: String?, secureInput: Bool) -> Bool {
        !secureInput && subrole != kAXSecureTextFieldSubrole
            && [kAXTextAreaRole, kAXTextFieldRole, kAXComboBoxRole].contains(role)
    }

    // Terminal surfaces may expose a group rather than a writable text area.
    // Never replace terminal scrollback or paste a line break into a shell.
    static func terminalSurface(bundle: String?, role: String) -> Bool {
        guard let bundle, ["com.superlogical.rex", "com.apple.Terminal", "com.googlecode.iterm2",
                           "com.mitchellh.ghostty"].contains(bundle) else { return false }
        return [kAXTextAreaRole, kAXGroupRole, kAXScrollAreaRole, kAXUnknownRole].contains(role)
    }

    static func safeForTerminal(_ text: String) -> Bool {
        text.rangeOfCharacter(from: CharacterSet.controlCharacters.union(.newlines)) == nil
    }

    private static func systemFocus() -> Focus {
        guard !IsSecureEventInputEnabled() else { return Focus(secure: true) }
        guard AXIsProcessTrusted(), let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != getpid() else { return Focus() }
        let pid = front.processIdentifier
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.1)
        guard let element = child(app, kAXFocusedUIElementAttribute) else { return Focus() }
        AXUIElementSetMessagingTimeout(element, 0.1)
        guard let role = attribute(element, kAXRoleAttribute) as? String else { return Focus() }
        guard safeSubrole(element) else { return Focus(secure: true) }
        let terminal = terminalSurface(bundle: front.bundleIdentifier, role: role)
        let editor: AXUIElement
        if terminal || supports(role: role, subrole: nil, secureInput: false) {
            editor = element
        } else {
            // Web views can focus a descendant inside a contenteditable region.
            // Require an explicit editable ancestor; never paste into a bare web area.
            guard let ancestor = child(element, kAXEditableAncestorAttribute) else { return Focus() }
            AXUIElementSetMessagingTimeout(ancestor, 0.1)
            guard safeSubrole(ancestor) else { return Focus(secure: true) }
            editor = ancestor
        }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return Focus() }
        // The front application's focused AX element can be hosted by a web-content
        // process. Match that element across checks, but send the shortcut to the app.
        return Focus(editor: Editor(pid: pid, identity: editor, selection: terminal ? nil : selection(in: editor)))
    }

    private static func safeSubrole(_ element: AXUIElement) -> Bool {
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &value) {
        case .success: return value is String && value as? String != kAXSecureTextFieldSubrole
        case .attributeUnsupported, .noValue: return true
        default: return false
        }
    }

    private static func selection(in element: AXUIElement) -> CFRange? {
        guard let value = attribute(element, kAXSelectedTextRangeAttribute),
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range),
              range.location >= 0, range.location < Int.max / 2 else { return nil }
        return range
    }

    private static func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value
    }

    private static func child(_ element: AXUIElement, _ key: String) -> AXUIElement? {
        guard let value = attribute(element, key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
}
