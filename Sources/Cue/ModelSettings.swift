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

    var body: some View {
        Section("Speech model") {
            ForEach(SpeechModel.allCases, id: \.self) { model in
                LabeledContent {
                    if operation.pending == model {
                        if let progress = operation.progress {
                            ProgressView(value: progress).frame(width: 72)
                        } else {
                            ProgressView().controlSize(.small)
                        }
                        Button("Cancel") { operation.task?.cancel() }
                    } else if !model.installed || setup.needsRepair.contains(model) {
                        Button(model.installed ? "Repair" : "Download") { download(model) }
                            .disabled(operation.task != nil)
                    } else if setup.status.model == model {
                        Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                            .accessibilityLabel("Selected")
                    } else {
                        Button("Use") { run(model) { try await model.select() } }
                            .disabled(operation.task != nil || setup.dictation.session.phase != .idle)
                    }
                } label: {
                    Text(model.name)
                    Text(model.size)
                }
            }
            HStack(spacing: 12) {
                Button("Import Model…", action: chooseFolder).disabled(operation.task != nil)
                if operation.task != nil && operation.pending == nil {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { operation.task?.cancel() }
                } else {
                    Text("Core ML folders only: Cohere Transcribe 2 Nano q8 or Parakeet Ultra.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let failure = operation.failure { Text(failure).foregroundStyle(.secondary) }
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
        panel.message = "Choose the Core ML folder for Cohere Transcribe 2 Nano q8 (with vocab.json) or Parakeet Ultra (with parakeet_vocab.json)."
        panel.prompt = "Import"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            run(nil) {
                let imported = try await SpeechModel.importModel(from: url)
                setup.needsRepair.remove(imported)
                if imported == setup.status.model && setup.status.modelInstalled { setup.warm(imported) }
            }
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
