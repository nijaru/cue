import AppKit
import Carbon.HIToolbox

/// Resolve the Command layer (including Dvorak–QWERTY ⌘), not a physical US V.
@MainActor
enum PasteShortcut {
    static let tag = Int64.random(in: 1...Int64.max)

    static func keyCode() -> CGKeyCode? {
        let layouts = [TISCopyCurrentKeyboardLayoutInputSource(), TISCopyCurrentASCIICapableKeyboardLayoutInputSource()]
            .compactMap { $0?.takeRetainedValue() }
        for source in layouts {
            guard let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { continue }
            let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
            guard let bytes = CFDataGetBytePtr(data) else { continue }
            let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
            let keyboard = UInt32(LMGetKbdType())
            defer { withExtendedLifetime(source) {} }
            for key in UInt16(0)..<128 {
                var state: UInt32 = 0
                var length = 0
                var output = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(layout, key, UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8),
                                            keyboard, OptionBits(kUCKeyTranslateNoDeadKeysMask),
                                            &state, output.count, &length, &output)
                if status == noErr, length == 1, output[0] == 0x76 || output[0] == 0x56 { return key }
            }
        }
        return nil
    }

    static func events(for key: CGKeyCode) -> [CGEvent]? {
        guard let source = CGEventSource(stateID: .privateState) else { return nil }
        let command = CGKeyCode(kVK_Command)
        var events: [CGEvent] = []
        for (code, down) in [(command, true), (key, true), (key, false), (command, false)] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return nil }
            event.flags = code == command && !down ? [] : .maskCommand
            event.setIntegerValueField(.eventSourceUserData, value: tag)
            events.append(event)
        }
        return events
    }

    static func post(to pid: pid_t) -> Bool {
        guard let key = keyCode(), let events = events(for: key),
              !IsSecureEventInputEnabled(), NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              CGPreflightPostEventAccess() else { return false }
        // Address only the verified app, even if another app activates during dispatch.
        for event in events { event.postToPid(pid) }
        return true
    }
}
