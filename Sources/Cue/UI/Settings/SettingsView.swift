import SwiftUI

struct SettingsView: View {
    @Bindable var setup: Setup
    let presence: AppPresence

    var body: some View {
        TabView(selection: $setup.page) {
            Tab("General", systemImage: "gearshape", value: Setup.Page.general) {
                GeneralSettings(presence: presence, updates: setup.updates)
            }
            Tab("Dictation", systemImage: "waveform", value: Setup.Page.dictation) {
                DictationSettings(setup: setup)
            }
            .badge(setup.status.needsPermissions ? Text("!").accessibilityLabel("Permissions needed") : nil)
            Tab("Models", systemImage: "square.stack.3d.up", value: Setup.Page.models) {
                ModelSettings(setup: setup)
            }
        }
        // Fit the selected form, leaving room for the window toolbar on short displays.
        .frame(width: 460)
        .frame(maxHeight: NSScreen.main.map { $0.visibleFrame.height - 100 })
        .fixedSize(horizontal: false, vertical: true)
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
