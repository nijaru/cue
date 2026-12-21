import Testing
@testable import Cue

@Test func setupTracksPermissionsAndShortcutPreference() {
    var status = SetupStatus()
    #expect(!status.canRecord)
    #expect(status.needsSetup)

    status.microphone = true
    status.modelInstalled = true
    #expect(status.canRecord)
    status.shortcutEnabled = false
    #expect(status.needsSetup)

    status.accessibility = true
    #expect(!status.needsSetup)
    status.shortcutEnabled = true
    #expect(status.needsSetup)
    status.inputMonitoring = true
    #expect(status.needsSetup)
    status.shortcutActive = true
    #expect(!status.needsSetup)

    status.accessibility = false
    #expect(status.needsSetup)
    #expect(status.canRecord)
    status.microphone = false
    #expect(!status.canRecord)
}
