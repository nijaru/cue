import ServiceManagement
import SwiftUI

struct GeneralSettings: View {
    @Bindable var presence: AppPresence
    @State private var login = SMAppService.mainApp.status
    @State private var failure: String?
    @Bindable var updates: Updates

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
                    if updates.version != nil {
                        Button(updates.checking ? "Checking…" : "Check for Updates") {
                            Task { await updates.check() }
                        }
                        .disabled(updates.checking)
                    }
                }
                .padding(.vertical, 4)
                Toggle("Automatically check for updates", isOn: $updates.automatic)
                    .help("Check GitHub at launch and every 24 hours. Updates are installed manually.")
            } footer: {
                if updates.failed {
                    Text("Couldn’t check for updates. Try again later.")
                } else if let update = updates.result {
                    switch update {
                    case .current: Text("Cue is up to date.")
                    case .unpublished: Text("No public release found on GitHub.")
                    case .available(let version):
                        VStack(alignment: .leading, spacing: 4) {
                            Link("View Cue \(version) on GitHub ↗", destination: URL(string: "https://github.com/nijaru/cue/releases/tag/v\(version)")!)
                            Text("If you installed with Homebrew, use `brew upgrade --cask nijaru/tap/cue` instead.")
                                .textSelection(.enabled)
                        }
                    }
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
