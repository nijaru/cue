import CueCore
import SwiftUI

// Transfers outlive the Settings window, including progress, cancellation and errors.
@MainActor @Observable
final class ModelOperation {
    var task: Task<Void, Never>?
    var pending: SpeechModel?
    var progress: Double?
    var failure: String?
}

struct ModelSettings: View {
    @ObservedObject var setup: Setup
    private var operation: ModelOperation { setup.modelOperation }
    @State private var removing: SpeechModel?
    private var busy: Bool { operation.task != nil || setup.dictation.session.phase != .idle }

    var body: some View {
        Section("Speech model") {
            ForEach(setup.models, id: \.rawValue) { model in
                LabeledContent {
                    if operation.pending == model {
                        if let progress = operation.progress {
                            ProgressView(value: progress).frame(width: 72)
                        } else {
                            ProgressView().controlSize(.small)
                        }
                        Button("Cancel") { operation.task?.cancel() }
                    } else if !model.installed || setup.needsRepair.contains(model) {
                        if model.imported {
                            Text("Reimport needed").foregroundStyle(.secondary)
                        } else {
                            Button(model.stored ? "Repair" : "Download") { download(model) }
                                .disabled(operation.task != nil)
                        }
                    } else if setup.status.model == model {
                        Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                            .accessibilityLabel("Selected")
                    } else {
                        Button("Use") { run(model) { try await model.select() } }
                            .disabled(busy)
                    }
                    if model.stored && operation.pending != model {
                        Button("Remove \(model.name)", systemImage: "trash", role: .destructive) {
                            removing = model
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Remove Model…")
                        .disabled(busy)
                    }
                } label: {
                    Text(model.name).lineLimit(1).truncationMode(.middle).help(model.name)
                    Text(model.size)
                }
            }
            HStack(spacing: 12) {
                Button("Import Model…", action: chooseFolder).disabled(busy)
                if operation.task != nil && operation.pending == nil {
                    ProgressView().controlSize(.small)
                    Text("Checking model…").foregroundStyle(.secondary)
                    Button("Cancel") { operation.task?.cancel() }
                } else {
                    Text("Cohere Transcribe or Parakeet TDT in Core ML format, with vocabulary.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let failure = operation.failure { Text(failure).foregroundStyle(.secondary) }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard !busy, urls.count == 1, let folder = urls.first, folder.isFileURL else { return false }
            importFolder(folder)
            return true
        }
        .confirmationDialog("Remove \(removing?.name ?? "model")?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { model in
            Button("Remove", role: .destructive) {
                guard !busy else { return }
                run(model) {
                    try await model.remove()
                    setup.needsRepair.remove(model)
                }
            }
        } message: { model in
            Text(model.imported ? "Only Cue’s copy will be deleted. Your original folder won’t change."
                                : "You can download this model again.")
        }
    }

    private func download(_ model: SpeechModel) {
        run(model) {
            try await model.install { fraction in
                Task { @MainActor in
                    if operation.pending == model { operation.progress = fraction }
                }
            }
            setup.needsRepair.remove(model)
            if model == setup.status.model && setup.status.modelInstalled { setup.warm(model) }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.title = "Import Speech Model"
        panel.message = "Choose a folder containing the compiled Core ML components (.mlmodelc) and vocabulary JSON. Cue checks compatibility and keeps its own copy."
        panel.prompt = "Import"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            importFolder(url)
        }
    }

    private func importFolder(_ url: URL) {
        run(nil) {
            let imported = try await SpeechModel.importModel(from: url)
            setup.needsRepair.remove(imported)
            if imported == setup.status.model && setup.status.modelInstalled { setup.warm(imported) }
        }
    }

    private func run(_ model: SpeechModel?, action: @escaping @MainActor () async throws -> Void) {
        guard operation.task == nil else { return }
        operation.failure = nil
        operation.pending = model
        operation.task = Task {
            do {
                try await action()
            } catch {
                if case CueError.invalidDownload = error, let model { setup.needsRepair.insert(model) }
                if !Task.isCancelled { operation.failure = error.localizedDescription }
            }
            operation.pending = nil
            operation.progress = nil
            operation.task = nil
            setup.refresh()
        }
    }
}
