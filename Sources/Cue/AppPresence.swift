import ServiceManagement
import SwiftUI

enum Placement: String, CaseIterable {
    case menuBar, both, dock

    var title: String {
        switch self {
        case .menuBar: "Menu Bar"
        case .both: "Menu Bar and Dock"
        case .dock: "Dock"
        }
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

    var inMenuBar: Bool {
        get { placement != .dock }
        set {
            guard newValue != inMenuBar else { return }
            placement = newValue ? .both : .dock
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) { updateDock() }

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
        Section("General") {
            Picker("Show Cue in", selection: $presence.placement) {
                ForEach(Placement.allCases, id: \.self) { place in Text(place.title).tag(place) }
            }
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
