import AppKit
import Carbon.HIToolbox
import IOKit.hidsystem

/// A side-specific modifier or a physical key with an exact set of modifiers.
struct ShortcutBinding: Equatable, Codable {
    let key: Int
    let modifiers: UInt64
    let label: String

    static var saved: Self? {
        get {
            let defaults = UserDefaults.standard
            guard defaults.object(forKey: "shortcutEnabled") as? Bool != false else { return nil }
            guard let data = defaults.data(forKey: "shortcutBinding") else { return .standard }
            return try? JSONDecoder().decode(Self.self, from: data)
        }
        set {
            let defaults = UserDefaults.standard
            defaults.set(newValue != nil, forKey: "shortcutEnabled")
            if let newValue { defaults.set(try? JSONEncoder().encode(newValue), forKey: "shortcutBinding") }
        }
    }

    static let standard = ShortcutBinding(key: kVK_RightCommand, modifiers: 0, label: "Right ⌘")
    static let mask: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand]

    private static let sides: [Int: (String, CGEventFlags, Int32, Int32)] = [
        kVK_Command: ("Left ⌘", .maskCommand, NX_DEVICELCMDKEYMASK, NX_DEVICERCMDKEYMASK),
        kVK_RightCommand: ("Right ⌘", .maskCommand, NX_DEVICERCMDKEYMASK, NX_DEVICELCMDKEYMASK),
        kVK_Option: ("Left ⌥", .maskAlternate, NX_DEVICELALTKEYMASK, NX_DEVICERALTKEYMASK),
        kVK_RightOption: ("Right ⌥", .maskAlternate, NX_DEVICERALTKEYMASK, NX_DEVICELALTKEYMASK),
        kVK_Control: ("Left ⌃", .maskControl, NX_DEVICELCTLKEYMASK, NX_DEVICERCTLKEYMASK),
        kVK_RightControl: ("Right ⌃", .maskControl, NX_DEVICERCTLKEYMASK, NX_DEVICELCTLKEYMASK),
        kVK_Shift: ("Left ⇧", .maskShift, NX_DEVICELSHIFTKEYMASK, NX_DEVICERSHIFTKEYMASK),
        kVK_RightShift: ("Right ⇧", .maskShift, NX_DEVICERSHIFTKEYMASK, NX_DEVICELSHIFTKEYMASK),
    ]

    static func modifier(_ key: Int) -> Self? {
        guard let side = sides[key] else { return nil }
        return Self(key: key, modifiers: 0, label: side.0)
    }

    static func combination(key: Int, flags: CGEventFlags, characters: String?) -> Self? {
        let mods = flags.intersection(mask)
        let functions = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8,
                         kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15,
                         kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
        let name: String
        if let index = functions.firstIndex(of: key) {
            name = "F\(index + 1)"
        } else {
            guard !mods.subtracting(.maskShift).isEmpty, let characters, characters.count == 1,
                  !characters.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
            else { return nil }
            name = key == kVK_Space ? "Space" : characters.uppercased()
        }
        let symbols: [(CGEventFlags, String)] = [(.maskControl, "⌃"), (.maskAlternate, "⌥"),
                                                 (.maskShift, "⇧"), (.maskCommand, "⌘")]
        let prefix = symbols.filter { mods.contains($0.0) }.map(\.1).joined()
        return Self(key: key, modifiers: mods.rawValue, label: prefix + name)
    }

    // Modifier transitions are flagsChanged, not ordinary key-down events.
    // The virtual key identifies the side even when the event lacks NX bits.
    func modifierIsDown(_ flags: CGEventFlags, hardware: @autoclosure () -> CGEventFlags = []) -> Bool? {
        guard let (_, mask, _, opposite) = Self.sides[key] else { return nil }
        // Respect explicit side information. When the session reports no
        // modifiers, allow a physical hold confirmed by the keyboard.
        let state = flags.intersection(Self.mask).isEmpty ? hardware() : flags
        return state.intersection(Self.mask) == mask && state.rawValue & UInt64(opposite) == 0
    }

    func input(type: CGEventType, code: Int, flags: CGEventFlags, pressed: Bool) -> Shortcut.Input? {
        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel: return .pointer
        default: break
        }
        if type == .keyDown && code == kVK_Escape { return .cancel }
        let mods = flags.intersection(Self.mask)
        if let (_, mask, own, opposite) = Self.sides[key] {
            if type == .keyUp { return nil }
            guard type == .flagsChanged, code == key, !flags.contains(.maskSecondaryFn),
                  flags.rawValue & UInt64(opposite) == 0 else { return .chord }
            if mods == mask { return .down }
            guard mods.isEmpty, flags.rawValue & UInt64(own) == 0 else { return .chord }
            return .up
        }
        switch type {
        case .flagsChanged:
            // Releasing the modifiers before the main key also ends a hold.
            guard pressed else { return nil }
            return mods.rawValue & ~modifiers == 0 ? .up : .chord
        case .keyDown: return code == key && mods.rawValue == modifiers ? .down : .chord
        case .keyUp: return pressed && code == key ? .up : nil
        default: return .chord
        }
    }
}
