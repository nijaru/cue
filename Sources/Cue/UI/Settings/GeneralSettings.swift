import ServiceManagement
import SwiftUI

struct GeneralSettings: View {
    @Bindable var presence: AppPresence
    @State private var login = SMAppService.mainApp.status
    @State private var failure: String?
    @ObservedObject var updates: Updates

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    CueAppIcon(size: 52)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("Cue")
                                .font(.title2.weight(.semibold))
                            if let version = updates.version {
                                StatusBadge(title: "v\(version)")
                            }
                        }
                        Text("On-device dictation for macOS")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    UpdateButton(updates: updates)
                }
                .padding(.vertical, 4)
                if updates.enabled {
                    Toggle("Automatically check for updates", isOn: Binding(
                        get: { updates.automatic }, set: updates.setAutomatic))
                    if updates.automatic {
                        Toggle("Automatically install updates", isOn: Binding(
                            get: { updates.install }, set: updates.setInstall))
                    }
                }
            } footer: {
                if !updates.enabled {
                    Text("Built from source. Rebuild Cue to update it.")
                }
            }

            Section("Presence") {
                Toggle("Show in menu bar", isOn: $presence.placement.inMenuBar)
                Toggle("Always show in Dock", isOn: $presence.placement.alwaysInDock)
            }

            Section("Startup") {
                Toggle("Launch at login", isOn: Binding(
                    get: { login == .enabled || login == .requiresApproval },
                    set: { enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() }
                            else { try SMAppService.mainApp.unregister() }
                            failure = nil
                        } catch {
                            failure = error.localizedDescription
                        }
                        login = SMAppService.mainApp.status
                    }
                ))
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    login = SMAppService.mainApp.status
                }

                if login == .requiresApproval {
                    LabeledContent("Approval needed") {
                        Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                if let failure {
                    Text(failure)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}
