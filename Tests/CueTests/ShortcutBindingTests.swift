import Carbon.HIToolbox
import CoreGraphics
import IOKit.hidsystem
import Testing
@testable import Cue

@Test func holdUsesModifierFlagsUntilRelease() {
    let binding = ShortcutBinding.standard
    var shortcut = Shortcut(activation: .hold)
    let down = binding.input(type: .flagsChanged, code: kVK_RightCommand, flags: .maskCommand, pressed: false)
    #expect(shortcut.receive(down ?? .cancel, at: 1) == nil)
    #expect(binding.modifierIsDown(.maskCommand) == true)
    #expect(binding.modifierIsDown([]) == false)
    let left = CGEventFlags(rawValue: UInt64(NX_DEVICELCMDKEYMASK)).union(.maskCommand)
    #expect(binding.modifierIsDown(left) == false)
    #expect(binding.modifierIsDown([], hardware: .maskCommand) == true)
    #expect(binding.modifierIsDown([], hardware: left) == false)
    #expect(binding.modifierIsDown(left, hardware: .maskCommand) == false)
    #expect(binding.modifierIsDown(.maskShift, hardware: .maskCommand) == false)
    #expect(shortcut.receive(.tick, at: 1.3) == .start)
    let up = binding.input(type: .flagsChanged, code: kVK_RightCommand, flags: [], pressed: true)
    #expect(shortcut.receive(up ?? .cancel, at: 2) == .stop)
}

@Test func alternateModifierIsSideSpecific() throws {
    let option = try #require(ShortcutBinding.modifier(kVK_RightOption))
    let right = CGEventFlags(rawValue: UInt64(NX_DEVICERALTKEYMASK)).union(.maskAlternate)
    #expect(option.input(type: .flagsChanged, code: kVK_RightOption, flags: right, pressed: false) == .down)
    #expect(option.input(type: .flagsChanged, code: kVK_RightOption, flags: [], pressed: true) == .up)
    #expect(option.input(type: .flagsChanged, code: kVK_Option, flags: right, pressed: true) == .chord)
    #expect(option.input(type: .keyDown, code: kVK_ANSI_A, flags: right, pressed: true) == .chord)
}

@Test func shortcutRequiresExactModifiersAndStopsOnFirstRelease() throws {
    let mods: CGEventFlags = [.maskAlternate, .maskShift]
    let binding = try #require(ShortcutBinding.combination(key: kVK_Space, flags: mods, characters: " "))
    #expect(binding.label == "⌥⇧Space")
    #expect(binding.input(type: .keyDown, code: kVK_Space, flags: .maskAlternate, pressed: false) == .chord)
    #expect(binding.input(type: .keyDown, code: kVK_Space, flags: mods, pressed: false) == .down)
    #expect(binding.input(type: .keyUp, code: kVK_Space, flags: mods, pressed: true) == .up)
    #expect(binding.input(type: .flagsChanged, code: kVK_Shift, flags: .maskAlternate, pressed: true) == .up)
    #expect(binding.input(type: .keyUp, code: kVK_Space, flags: [], pressed: false) == nil)
    #expect(binding.input(type: .keyDown, code: kVK_Escape, flags: [], pressed: false) == .cancel)
}

@Test func normalTypingCannotBecomeAShortcut() {
    #expect(ShortcutBinding.combination(key: kVK_ANSI_A, flags: [], characters: "a") == nil)
    #expect(ShortcutBinding.combination(key: kVK_ANSI_A, flags: .maskShift, characters: "A") == nil)
    #expect(ShortcutBinding.combination(key: kVK_F12, flags: .maskSecondaryFn, characters: nil)?.label == "F12")
}
