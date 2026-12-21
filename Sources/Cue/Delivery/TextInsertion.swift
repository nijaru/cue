import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Track editor identity, selection offsets and clipboard generation, never surrounding text.
@MainActor
final class TextInsertion {
    enum Write { case inserted, unsupported, rejected, uncertain }

    struct Editor {
        let pid: pid_t
        let identity: AnyHashable
        let replaceSelection: @MainActor (String) -> Write
        var paste: (@MainActor (Int) -> Write)?
        var selection: CFRange? = nil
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

    struct Clipboard {
        let generation: @MainActor () -> Int
        let copy: @MainActor (String, Int) -> Int?

        static let system = Clipboard(generation: { NSPasteboard.general.changeCount }, copy: { text, expected in
            let board = NSPasteboard.general
            guard board.changeCount == expected, !IsSecureEventInputEnabled() else { return nil }
            let token = board.prepareForNewContents(with: .currentHostOnly)
            guard board.setString(text, forType: .string), board.changeCount == token else { return nil }
            return token
        })
    }

    private struct Continuation {
        let pid: pid_t
        let identity: AnyHashable
        let caret: Int?
        let generation: Int?
        let expires: ContinuousClock.Instant
    }

    private var previous: Continuation?
    func interrupt() { previous = nil }

    private let inspect: @MainActor () -> Focus
    private let clipboard: Clipboard?

    init(clipboard: Clipboard? = nil, focused: @escaping @MainActor () -> Editor?) {
        self.clipboard = clipboard
        inspect = { Focus(editor: focused()) }
    }

    init(clipboard: Clipboard, inspect: @escaping @MainActor () -> Focus) {
        self.clipboard = clipboard
        self.inspect = inspect
    }

    static let system = TextInsertion(clipboard: .system, inspect: systemFocus)

    func target(automatic: Bool = true) -> Target {
        let focus = inspect()
        return Target(automatic: automatic, editor: automatic && !focus.secure ? focus.editor : nil,
                      generation: focus.secure ? nil : clipboard?.generation())
    }

    func insert(_ text: String, into target: Target) -> String? {
        let prior = previous
        interrupt()
        let current = inspect()
        let manual = "Not inserted. Choose Copy Last in Cue."
        let changed = "Clipboard changed. Choose Copy Last in Cue."
        let moved = "Focus changed. Copied to clipboard."
        guard !current.secure else { return manual }
        var output = text
        func remember(_ generation: Int?) {
            guard let editor = current.editor, let last = text.last,
                  !last.isWhitespace, !"([{“‘/".contains(last) else { return }
            previous = Continuation(pid: editor.pid, identity: editor.identity,
                caret: editor.selection.map { $0.location + output.utf16.count },
                generation: generation, expires: .now + .seconds(90))
        }
        var fallback = "Couldn’t confirm the editor. Copied to clipboard."
        var write = Write.unsupported
        var paste: (@MainActor (Int) -> Write)?
        // An editor can embed a terminal. Never submit control input to either.
        if !Self.safeForTerminal(text) {
            fallback = "Control characters detected. Copied to clipboard."
        } else if let original = target.editor, let editor = current.editor,
                  original.pid == editor.pid, original.identity == editor.identity,
                  original.selection?.location == editor.selection?.location,
                  original.selection?.length == editor.selection?.length {
            if let prior, prior.pid == editor.pid, prior.identity == editor.identity,
               prior.generation == target.generation, prior.generation == clipboard?.generation(),
               prior.caret == editor.selection?.location, (editor.selection?.length ?? 0) == 0,
               prior.expires > .now, let first = text.first, !first.isWhitespace,
               !".,!?;:%)]}…’、。！？，：；".contains(first),
               text.prefix(1).firstMatch(of: /[\p{Han}\p{Hiragana}\p{Katakana}]/) == nil {
                output = " " + text
            }
            write = editor.replaceSelection(output)
            if write == .inserted {
                remember(target.generation)
                return nil
            }
            paste = editor.paste
            fallback = "Paste unavailable. Copied to clipboard."
        } else if target.editor != nil {
            fallback = moved
        }

        // Leave a usable copy on failure. Never overwrite a newer user copy or
        // retry a write that may already have landed (including an AX timeout).
        let payload = write == .unsupported && paste != nil ? output : text
        guard let generation = target.generation, let clipboard,
              clipboard.generation() == generation, let copied = clipboard.copy(payload, generation) else {
            if write == .uncertain { return "Check the editor before pasting again." }
            if let generation = target.generation, let clipboard, clipboard.generation() != generation {
                return changed
            }
            return manual
        }
        guard target.automatic else { return nil }
        if write == .unsupported, let paste {
            guard clipboard.generation() == copied else { return changed }
            write = paste(copied)
        }
        switch write {
        case .inserted:
            remember(copied)
            return nil
        case .unsupported, .rejected:
            guard clipboard.generation() == copied else { return changed }
            return write == .rejected ? moved : fallback
        case .uncertain:
            return clipboard.generation() == copied ? "Copied. Check the editor before pasting again."
                : "Clipboard changed. Check the editor before pasting again."
        }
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
        var owner: pid_t = 0
        guard AXUIElementGetPid(element, &owner) == .success, owner == pid,
              let role = attribute(element, kAXRoleAttribute) as? String else { return Focus() }
        var subrole: CFTypeRef?
        switch AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole) {
        case .success: guard subrole is String else { return Focus() }
        case .attributeUnsupported, .noValue: break
        default: return Focus()
        }
        if subrole as? String == kAXSecureTextFieldSubrole { return Focus(secure: true) }
        let terminal = terminalSurface(bundle: front.bundleIdentifier, role: role)
        guard terminal || supports(role: role, subrole: subrole as? String, secureInput: false),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return Focus() }

        func stillFocused() -> Bool {
            guard let current = child(app, kAXFocusedUIElementAttribute), CFEqual(current, element),
                  !IsSecureEventInputEnabled(), NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
            else { return false }
            return true
        }

        return Focus(editor: Editor(pid: pid, identity: element, replaceSelection: { text in
            if terminal { return .unsupported }
            let selected = kAXSelectedTextAttribute as CFString
            var writable = DarwinBoolean(false)
            guard AXUIElementIsAttributeSettable(element, selected, &writable) == .success,
                  writable.boolValue else { return .unsupported }
            guard stillFocused() else { return .rejected }
            switch AXUIElementSetAttributeValue(element, selected, text as CFString) {
            case .success: return .inserted
            case .attributeUnsupported, .notImplemented: return .unsupported
            default: return .uncertain
            }
        }, paste: { generation in
            guard let item = pasteItem(in: app) else { return .unsupported }
            guard stillFocused() else { return .rejected }
            guard NSPasteboard.general.changeCount == generation else { return .unsupported }
            return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success ? .inserted : .uncertain
        }, selection: terminal ? nil : selection(in: element)))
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

    // Exact title pairs only. A shortcut alone could invoke a different command.
    private static let pasteTitles = [
        "Edit": "Paste", "Bearbeiten": "Einsetzen", "Édition": "Coller",
        "Edición": "Pegar", "Editar": "Colar",
        "Modifica": "Incolla", "Wijzig": "Plak", "Edycja": "Wklej",
        "編集": "ペースト", "编辑": "粘贴", "編輯": "貼上", "편집": "붙여넣기",
    ]

    static func pasteIndex(menu: String, items: [String?]) -> Int? {
        guard let title = pasteTitles[menu] else { return nil }
        let matches = items.indices.filter { items[$0] == title }
        return matches.count == 1 ? matches.first : nil
    }

    // Address the editor's own Paste command. Don't send global keys or Return.
    private static func pasteItem(in app: AXUIElement) -> AXUIElement? {
        func children(_ item: AXUIElement) -> [AXUIElement] {
            attribute(item, kAXChildrenAttribute) as? [AXUIElement] ?? []
        }
        guard let bar = child(app, kAXMenuBarAttribute) else { return nil }
        let menus = children(bar).compactMap { item -> (AXUIElement, String)? in
            guard let title = attribute(item, kAXTitleAttribute) as? String,
                  pasteTitles[title] != nil else { return nil }
            return (item, title)
        }
        guard menus.count == 1, let (edit, title) = menus.first,
              let menu = children(edit).first else { return nil }
        let items = children(menu)
        let titles = items.map { attribute($0, kAXTitleAttribute) as? String }
        guard let index = pasteIndex(menu: title, items: titles),
              attribute(items[index], kAXEnabledAttribute) as? Bool == true else { return nil }
        return items[index]
    }
}
