import SwiftUI

@MainActor @Observable
final class CleanupSettings {
    private(set) var enabled: Bool
    private(set) var models: [CleanupModel]
    private(set) var selected: CleanupModel
    var installed: Bool { selected.asset.installed }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let models = [CleanupModel.emberon] + CleanupModel.imports()
        let id = defaults.string(forKey: "cleanupModel")
        let selected = models.first { $0.id == id } ?? .emberon
        self.models = models
        self.selected = selected
        enabled = defaults.bool(forKey: "cleanupEnabled") && selected.asset.installed
            && (id == nil || selected.id == id)
    }

    func importModel(_ url: URL) {
        guard task == nil else { return }
        error = nil
        task = Task {
            defer { finish() }
            do { _ = try await Cleanup.shared.importModel(from: url) }
            catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }

    func select(_ model: CleanupModel) {
        guard task == nil else { return }
        error = nil
        selected = model
        defaults.set(model.id, forKey: "cleanupModel")
        if !installed { save(false) }
        Task { await Cleanup.shared.release() }
    }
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
                    guard !selected.imported else { throw CocoaError(.fileNoSuchFile) }
                    progress = 0
                    try await Cleanup.asset.install(from: Cleanup.download) { fraction in
                        Task { @MainActor in
                            if let progress = self.progress { self.progress = max(progress, fraction) }
                        }
                    } commit: { try Cleanup.asset.publish($0) }
                    progress = nil
                }
                try await Cleanup.shared.prepare(selected)
                try Task.checkCancellation()
                save(true)
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
                await Cleanup.shared.release()
            }
        }
    }

    func remove(_ model: CleanupModel) {
        guard task == nil else { return }
        if selected.id == model.id { save(false); select(.emberon) }
        error = nil
        task = Task {
            defer { finish() }
            do { try await Cleanup.shared.remove(model) }
            catch { self.error = error.localizedDescription }
        }
    }

    private func save(_ value: Bool) {
        if value { defaults.set(selected.id, forKey: "cleanupModel") }
        enabled = value
        defaults.set(value, forKey: "cleanupEnabled")
    }

    private func finish() {
        models = [CleanupModel.emberon] + CleanupModel.imports()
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
                    if value && !settings.selected.imported && !settings.installed { confirm = true }
                    else { settings.setEnabled(value) }
                }))
            }
        } footer: {
            if let error = settings.error {
                Text(error).foregroundStyle(.red)
            } else {
                if settings.selected.imported {
                    Text("Corrects punctuation with \(settings.selected.name).")
                } else {
                    Text("Removes filler words and fixes punctuation in English dictation.")
                }
            }
        }
        .confirmationDialog("Enable Cleanup?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Download & Enable") { settings.setEnabled(true) }
        } message: {
            Text("Download Emberon-2 (200 MB) for local cleanup. Turning cleanup off keeps the model on this Mac.")
        }
    }
}
