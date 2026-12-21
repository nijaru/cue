import SwiftUI

struct SettingsView: View {
    @Bindable var setup: Setup
    let presence: AppPresence
    @State private var guide = PermissionGuide()

    var body: some View {
        NavigationSplitView {
            List(Setup.Page.allCases, selection: Binding(
                get: { setup.page },
                set: { if let page = $0 { setup.page = page } }
            )) { page in
                HStack(spacing: 8) {
                    Label(page.title, systemImage: page.symbol)
                    Spacer(minLength: 4)
                    if page == .dictation && setup.status.needsPermissions {
                        Circle()
                            .fill(.orange)
                            .frame(width: 7, height: 7)
                            .accessibilityLabel("Permissions needed")
                    }
                }
                .tag(page)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(164)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch setup.page {
                case .general:
                    GeneralSettings(presence: presence)
                case .dictation:
                    DictationSettings(setup: setup, guide: guide)
                case .models:
                    ModelSettings(setup: setup)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationSplitViewStyle(.balanced)
        .frame(width: 620, height: 450)
        .onChange(of: setup.status) { guide.refresh(setup.status) }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)) { notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != getpid(),
                  app.bundleIdentifier != "com.apple.systempreferences" else { return }
            guide.dismiss()
        }
        .onDisappear { guide.dismiss() }
        // System Settings grants access asynchronously, often while Cue is inactive.
        .task {
            while !Task.isCancelled {
                setup.pollPermissions()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}
