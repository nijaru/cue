import CueCore
import SwiftUI

struct ModelSettings: View {
    @ObservedObject var setup: Setup
    @State private var operation: Task<Void, Never>?
    @State private var pending: SpeechModel?
    @State private var progress: Double?
    @State private var failure: String?

    var body: some View {
        Section("Speech model") {
            ForEach(SpeechModel.allCases, id: \.self) { model in
                LabeledContent {
                    if pending == model {
                        if let progress {
                            ProgressView(value: progress).frame(width: 72)
                        } else {
                            ProgressView().controlSize(.small)
                        }
                        Button("Cancel") { operation?.cancel() }
                    } else if !model.installed || setup.needsRepair.contains(model) {
                        Button(model.installed ? "Repair" : "Download") { download(model) }
                            .disabled(operation != nil)
                    } else if setup.status.model == model {
                        Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                            .accessibilityLabel("Selected")
                    } else {
                        Button("Use") { run(model) { try await model.select() } }
                            .disabled(operation != nil || setup.dictation.session.phase != .idle)
                    }
                } label: {
                    Text(model.name)
                    Text(model == .nano ? "\(model.size) · Core ML · q8" : "\(model.size) · Core ML")
                }
            }
            HStack {
                Button("Import Model…", action: chooseFolder).disabled(operation != nil)
                    .help("Import a Cohere Transcribe 2 Nano q8 or Parakeet Ultra Core ML folder.")
                if operation != nil && pending == nil {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { operation?.cancel() }
                }
            }
            if let failure { Text(failure).foregroundStyle(.secondary) }
        }
    }

    private func download(_ model: SpeechModel) {
        run(model) {
            try await model.install { fraction in
                Task { @MainActor in
                    if pending == model { progress = fraction }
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
        guard operation == nil else { return }
        failure = nil
        pending = model
        operation = Task {
            do {
                try await action()
            } catch {
                if case CueError.invalidDownload = error, let model { setup.needsRepair.insert(model) }
                if !Task.isCancelled { failure = error.localizedDescription }
            }
            pending = nil
            progress = nil
            operation = nil
            setup.refresh()
        }
    }
}
