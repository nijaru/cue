import AppKit
import CueCore
import Observation

enum Placement: String {
    case menuBar, both, dock

    var inMenuBar: Bool {
        get { self != .dock }
        set { if newValue != inMenuBar { self = newValue ? .both : .dock } }
    }

    var alwaysInDock: Bool {
        get { self != .menuBar }
        set { if newValue != alwaysInDock { self = newValue ? .both : .menuBar } }
    }

    func showsDock(hasWindows: Bool) -> Bool { self != .menuBar || hasWindows }
}

@MainActor
@Observable
final class AppPresence: NSObject, NSApplicationDelegate {
    enum Window { case settings, transcript }

    @ObservationIgnored private var windows: Set<Window> = []
    @ObservationIgnored var reopen: (() -> Void)?
    @ObservationIgnored var prepareToQuit: (() -> Void)?

    var placement = Placement(rawValue: UserDefaults.standard.string(forKey: "placement") ?? "") ?? .menuBar {
        didSet {
            guard placement != oldValue else { return }
            UserDefaults.standard.set(placement.rawValue, forKey: "placement")
            updateDock()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        prepareToQuit?()
        Task { @MainActor in
            await Cleanup.shared.shutdown()
            await Transcription.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let icon = CueAppIcon.image { NSApp.applicationIconImage = icon }
        updateDock()
    }

    // Dismissing the dictation pill can close the last window. The shortcut
    // and menu bar must keep working until the user explicitly quits.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if windows.isEmpty {
            Task { @MainActor [weak self] in self?.reopen?() }
        }
        return true
    }

    func show(_ window: Window) {
        windows.insert(window)
        scheduleDockUpdate()
    }

    func close(_ window: Window) {
        windows.remove(window)
        scheduleDockUpdate()
    }

    private func scheduleDockUpdate() {
        Task { @MainActor [weak self] in self?.updateDock() }
    }

    private func updateDock() {
        let policy: NSApplication.ActivationPolicy = placement.showsDock(hasWindows: !windows.isEmpty) ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
    }
}
