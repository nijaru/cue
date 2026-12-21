import Testing
@testable import Cue

@Test func listenOnlyShortcutDoesNotImplyControlKeyCapture() {
    var status = SetupStatus(microphone: true, accessibility: true, inputMonitoring: true,
                             shortcutActive: true, modelInstalled: true)
    #expect(status.controlsUnavailable)
    status.shortcutEnabled = false // Menu-started dictation still needs controls.
    #expect(status.controlsUnavailable)
    status.controlsActive = true
    #expect(!status.controlsUnavailable)
    status.controlsActive = false
    status.accessibility = false // The permission row already explains this case.
    #expect(!status.controlsUnavailable)
}

@Test func firstLaunchOffersSetupOnlyForMissingRequirements() {
    var status = SetupStatus()
    #expect(status.shouldOfferSetup(hasLaunched: false))
    #expect(!status.shouldOfferSetup(hasLaunched: true))
    status.modelInstalled = true
    #expect(status.shouldOfferSetup(hasLaunched: false))
    status.microphone = true
    #expect(!status.shouldOfferSetup(hasLaunched: false))
    status.modelInstalled = false
    #expect(status.shouldOfferSetup(hasLaunched: false))
}

@Test func permissionGuideFollowsMissingAccessOnly() {
    var status = SetupStatus(microphone: true, modelInstalled: true)
    #expect(status.needsPermissions)
    #expect(PermissionGuide.Permission.accessibility.needed(for: status))
    #expect(PermissionGuide.Permission.inputMonitoring.needed(for: status))
    status.accessibility = true
    status.shortcutActive = true
    #expect(!status.needsPermissions)
    #expect(!PermissionGuide.Permission.inputMonitoring.needed(for: status))
    #expect(!PermissionGuide.Permission.accessibility.needed(for: status))
}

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

@Test func dockPresenceFollowsWindowsInMenuBarMode() {
    #expect(!Placement.menuBar.showsDock(hasWindows: false))
    #expect(Placement.menuBar.showsDock(hasWindows: true))
    #expect(Placement.both.showsDock(hasWindows: false))
    #expect(Placement.dock.showsDock(hasWindows: false))
}

@Test func visibilitySwitchesLeaveAnEntryPoint() {
    var placement = Placement.menuBar
    placement.inMenuBar = false
    #expect(placement == .dock)
    placement.inMenuBar = true
    #expect(placement == .both)
    placement.alwaysInDock = false
    #expect(placement == .menuBar)
    placement.alwaysInDock = true
    #expect(placement == .both)
    placement.inMenuBar = false
    placement.alwaysInDock = false
    #expect(placement == .menuBar)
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
