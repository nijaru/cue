import SwiftUI

@MainActor @Observable
final class CleanupSettings {
    private(set) var enabled = UserDefaults.standard.bool(forKey: "cleanupEnabled") && Cleanup.asset.installed
    private(set) var installed = Cleanup.asset.installed
    private(set) var task: Task<Void, Never>?
    private(set) var progress: Double?
    private(set) var error: String?

    func setEnabled(_ value: Bool) {
        guard task == nil else { return }
        error = nil
        if !value {
            save(false)
            Task { await Cleanup.shared.release() }
            return
        }
        task = Task {
            defer { finish() }
            do {
                if !installed {
                    progress = 0
                    try await Cleanup.asset.install(from: Cleanup.download) { fraction in
                        Task { @MainActor in
                            if let progress = self.progress { self.progress = max(progress, fraction) }
                        }
                    } commit: { try Cleanup.asset.publish($0) }
                    progress = nil
                }
                try await Cleanup.shared.prepare()
                try Task.checkCancellation()
                save(true)
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
                await Cleanup.shared.release()
            }
        }
    }

    func remove() {
        guard task == nil else { return }
        save(false)
        error = nil
        task = Task {
            defer { finish() }
            do { try await Cleanup.shared.remove() }
            catch { self.error = error.localizedDescription }
        }
    }

    private func save(_ value: Bool) {
        enabled = value
        UserDefaults.standard.set(value, forKey: "cleanupEnabled")
    }

    private func finish() {
        installed = Cleanup.asset.installed
        progress = nil
        task = nil
    }
}

struct CleanupToggle: View {
    let settings: CleanupSettings
    @State private var confirm = false

    var body: some View {
        Section {
            if let task = settings.task {
                LabeledContent("Cleanup") {
                    ProgressView(value: settings.progress).frame(width: 90)
                    Button("Cancel") { task.cancel() }.controlSize(.small)
                }
            } else {
                Toggle("Cleanup", isOn: Binding(get: { settings.enabled }, set: { value in
                    if value && !settings.installed { confirm = true }
                    else { settings.setEnabled(value) }
                }))
            }
        } footer: {
            if let error = settings.error {
                Text(error).foregroundStyle(.red)
            } else {
                Text("Removes fillers and tidies punctuation in English dictation. Adds a short delay.")
            }
        }
        .confirmationDialog("Enable Cleanup?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Download & Enable") { settings.setEnabled(true) }
        } message: {
            Text("Download Emberon-2 (200 MB) for local cleanup. Turning cleanup off keeps the model on this Mac.")
        }
    }
}
