import SwiftUI

struct SettingsView: View {
    @Bindable var setup: Setup
    let presence: AppPresence
    @State private var guide = PermissionGuide()

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Setup.Page.allCases) { page in
                    SidebarItem(
                        page: page,
                        selected: setup.page == page,
                        showBadge: page == .dictation && setup.status.needsPermissions
                    ) {
                        setup.page = page
                    }
                }
                Spacer()
            }
            .padding(10)
            .frame(width: 164)
            .frame(maxHeight: .infinity)
            .background(.quaternary.opacity(0.35))

            Divider()

            Group {
                switch setup.page {
                case .general:
                    GeneralSettings(presence: presence, updates: setup.updates)
                case .dictation:
                    DictationSettings(setup: setup, guide: guide)
                case .models:
                    ModelSettings(setup: setup)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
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
        .task(id: setup.status.needsPermissions || (setup.status.shouldTryShortcut && !setup.status.shortcutActive)) {
            guard setup.status.needsPermissions || (setup.status.shouldTryShortcut && !setup.status.shortcutActive) else { return }
            while !Task.isCancelled {
                setup.pollPermissions()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

private struct SidebarItem: View {
    let page: Setup.Page
    let selected: Bool
    let showBadge: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: page.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(selected ? .white : .secondary)
                    .frame(width: 18)
                Text(page.title)
                    .font(.system(size: 13, weight: selected ? .medium : .regular))
                    .foregroundStyle(selected ? .white : .primary)
                Spacer(minLength: 4)
                if showBadge {
                    Circle()
                        .fill(selected ? .white : .orange)
                        .frame(width: 7, height: 7)
                        .accessibilityLabel("Permissions needed")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    private var background: Color {
        if selected { return Color.accentColor }
        if hovering { return Color.primary.opacity(0.06) }
        return .clear
    }
}
