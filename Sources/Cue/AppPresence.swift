import ServiceManagement
import SwiftUI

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
final class AppPresence: NSObject, NSApplicationDelegate, ObservableObject {
    enum Window { case settings, transcript }
    private var windows: Set<Window> = []
    var reopen: (() -> Void)?
    @Published var placement = Placement(rawValue: UserDefaults.standard.string(forKey: "placement") ?? "") ?? .menuBar {
        didSet {
            UserDefaults.standard.set(placement.rawValue, forKey: "placement")
            updateDock()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) { updateDock() }

    // Dismissing the dictation pill can close the last window. The shortcut
    // and menu bar must keep working until the user explicitly quits.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if windows.isEmpty { reopen?() }
        return true
    }

    func show(_ window: Window) {
        windows.insert(window)
        updateDock()
    }

    func close(_ window: Window) {
        windows.remove(window)
        updateDock()
    }

    private func updateDock() {
        let policy: NSApplication.ActivationPolicy = placement.showsDock(hasWindows: !windows.isEmpty) ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
    }
}

struct GeneralSettings: View {
    @ObservedObject var presence: AppPresence
    @State private var login = SMAppService.mainApp.status
    @State private var failure: String?

    var body: some View {
        Section {
            HStack(spacing: 14) {
                Image(systemName: "waveform")
                    .font(.system(size: 32, weight: .medium))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cue").font(.title.bold())
                    Text("On-device dictation").foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 6)
        }
        Section {
            Toggle("Show in menu bar", isOn: $presence.placement.inMenuBar)
            Toggle("Always show in Dock", isOn: $presence.placement.alwaysInDock)
            Toggle("Launch at login", isOn: Binding(
                get: { login == .enabled || login == .requiresApproval },
                set: { enabled in
                    do {
                        if enabled { try SMAppService.mainApp.register() }
                        else { try SMAppService.mainApp.unregister() }
                        failure = nil
                    } catch { failure = error.localizedDescription }
                    login = SMAppService.mainApp.status
                }))
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                login = SMAppService.mainApp.status
            }
            if login == .requiresApproval {
                Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
            }
            if let failure { Text(failure).foregroundStyle(.secondary) }
        }
    }
}
