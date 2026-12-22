import SwiftUI

struct SettingsView: View {
    @Bindable var setup: Setup
    let presence: AppPresence

    var body: some View {
        SettingsLayout {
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
            .frame(maxHeight: NSScreen.main.map { $0.visibleFrame.height - 100 })
        }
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

/// AppKit sizes windows in whole points. Propose the rounded size back to the
/// form so a fractional row height doesn't become a half-point scroll range.
private struct SettingsLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews[0].sizeThatFits(.unspecified)
        return CGSize(width: ideal.width.rounded(.up), height: ideal.height.rounded(.up))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
    }
}
