import Carbon.HIToolbox
import CoreGraphics
import IOKit.hidsystem
import Testing
@testable import Cue

@Test func sideSpecificTransitions() {
    let right = CGEventFlags(rawValue: UInt64(NX_DEVICERCMDKEYMASK)).union(.maskCommand)
    let left = CGEventFlags(rawValue: UInt64(NX_DEVICELCMDKEYMASK)).union(.maskCommand)
    #expect(Shortcut.Input.modifier(key: kVK_RightCommand, flags: right) == .down)
    #expect(Shortcut.Input.modifier(key: kVK_RightCommand, flags: []) == .up)
    #expect(Shortcut.Input.modifier(key: kVK_Command, flags: right) == .chord)
    for flags: CGEventFlags in [left, right.union(left), right.union(.maskShift), .maskCommand] {
        #expect(Shortcut.Input.modifier(key: kVK_RightCommand, flags: flags) == .chord)
    }
}
