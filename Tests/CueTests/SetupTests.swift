import Testing
@testable import Cue

@Test func menuDictationDoesNotRequireKeyboardOrAccessibilityAccess() {
    var status = SetupStatus()
    #expect(!status.canRecord)
    status.microphone = true
    #expect(!status.canRecord)
    status.modelInstalled = true
    #expect(status.canRecord)
    #expect(!status.shouldTryShortcut)
    #expect(status.needsInputMonitoring)
    status.shortcutEnabled = false
    #expect(!status.needsInputMonitoring)
    #expect(status.canRecord)
}

@Test func shortcutCanUseEitherGrant() {
    var status = SetupStatus(microphone: true, accessibility: true, modelInstalled: true)
    #expect(status.shouldTryShortcut)
    #expect(status.needsInputMonitoring)
    status.shortcutActive = true
    #expect(!status.needsInputMonitoring)
    status.accessibility = false
    status.inputMonitoring = true
    #expect(status.shouldTryShortcut)
    #expect(!status.needsInputMonitoring)
    status.shortcutEnabled = false
    #expect(!status.shouldTryShortcut)
}
