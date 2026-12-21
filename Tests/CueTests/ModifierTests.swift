import Carbon.HIToolbox
import CoreGraphics
import IOKit.hidsystem
import Testing
@testable import Cue

@Test func sideSpecificTransitions() {
    func input(_ code: Int, _ flags: CGEventFlags) -> Shortcut.Input? {
        ShortcutBinding.standard.input(type: .flagsChanged, code: code, flags: flags, pressed: false)
    }
    let right = CGEventFlags(rawValue: UInt64(NX_DEVICERCMDKEYMASK)).union(.maskCommand)
    let left = CGEventFlags(rawValue: UInt64(NX_DEVICELCMDKEYMASK)).union(.maskCommand)
    #expect(input(kVK_RightCommand, right) == .down)
    #expect(input(kVK_RightCommand, []) == .up)
    #expect(input(kVK_Command, right) == .chord)
    #expect(input(kVK_RightCommand, .maskCommand) == .down)
    #expect(input(kVK_Command, .maskCommand) == .chord)
    for flags: CGEventFlags in [left, right.union(left), right.union(.maskShift)] {
        #expect(input(kVK_RightCommand, flags) == .chord)
    }
}
