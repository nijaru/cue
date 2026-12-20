import Testing
@testable import Cue

@Test func doubleTapAvailability() {
    #expect(Activation.tap.allowsTap)
    #expect(Activation.both.allowsTap)
    #expect(!Activation.hold.allowsTap)
}
