import AppKit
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

@Test func permissionRequirementsDoNotDependOnShortcutRegistration() {
    var status = SetupStatus(microphone: true, modelInstalled: true)
    #expect(status.needsPermissions)
    status.accessibility = true
    #expect(!status.needsPermissions)
    #expect(status.controlsUnavailable)
    status.shortcutActive = true
    #expect(!status.needsPermissions)
    status.microphone = false
    #expect(status.needsPermissions)
}

@Test func menuDictationDoesNotRequireKeyboardOrAccessibilityAccess() {
    var status = SetupStatus()
    #expect(!status.canRecord)
    status.microphone = true
    #expect(!status.canRecord)
    status.modelInstalled = true
    #expect(status.canRecord)
    #expect(!status.shouldTryShortcut)
    status.shortcutEnabled = false
    #expect(status.canRecord)
}

@MainActor @Test func permissionIconOwnsTheDragInsteadOfThePanel() throws {
    _ = NSApplication.shared
    let panel = PermissionGuide.makePanel {}
    #expect(!panel.isMovable)
    #expect(!panel.isMovableByWindowBackground)
    let content = try #require(panel.contentView)
    content.layoutSubtreeIfNeeded()
    func findIcon(_ view: NSView) -> PermissionDragIcon? {
        if let icon = view as? PermissionDragIcon { return icon }
        for child in view.subviews {
            if let icon = findIcon(child) { return icon }
        }
        return nil
    }
    let icon = try #require(findIcon(content))
    #expect(!icon.mouseDownCanMoveWindow)
    let center = NSPoint(x: icon.bounds.midX, y: icon.bounds.midY)
    #expect(content.hitTest(icon.convert(center, to: content.superview)) === icon)
}

@Test func permissionCardStaysBesideSettingsOnItsDisplay() {
    let screen = CGRect(x: -1440, y: 32, width: 1440, height: 900)
    let size = CGSize(width: 256, height: 210)
    let window = CGRect(x: -1100, y: 120, width: 720, height: 660)
    let right = PermissionGuide.placement(size: size, window: window, screen: screen)
    #expect(right.minX == window.maxX + 4)
    #expect(right.midY == window.midY)
    let moved = window.offsetBy(dx: 320, dy: 0)
    let left = PermissionGuide.placement(size: size, window: moved, screen: screen)
    #expect(left.maxX == moved.minX - 4)
    #expect(screen.contains(left))
    let narrow = PermissionGuide.placement(size: size, window: screen, screen: screen)
    #expect(narrow.minX == screen.minX)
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
    status.accessibility = false
    status.inputMonitoring = true
    #expect(status.shouldTryShortcut)
    status.shortcutEnabled = false
    #expect(!status.shouldTryShortcut)
}
