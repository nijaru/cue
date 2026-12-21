import CueCore
import SwiftUI

// Transfers outlive the Settings window, including progress, cancellation and errors.
@MainActor @Observable
final class ModelOperation {
    var task: Task<Void, Never>?
    var pending: SpeechModel?
    var progress: Double?
    var failure: String?

    func run(_ model: SpeechModel?, setup: Setup, action: @escaping @MainActor () async throws -> Void) {
        guard task == nil else { return }
        failure = nil
        pending = model
        task = Task {
            do {
                try await action()
            } catch {
                if case CueError.invalidDownload = error, let model { setup.needsRepair.insert(model) }
                if !Task.isCancelled { failure = error.localizedDescription }
            }
            pending = nil
            progress = nil
            task = nil
            setup.refresh()
        }
    }
}

struct ModelSettings: View {
    @Bindable var setup: Setup
    private var operation: ModelOperation { setup.modelOperation }
    @State private var removing: SpeechModel?
    @State private var dropTargeted = false
    private var busy: Bool { operation.task != nil || setup.dictation.session.phase != .idle }

    var body: some View {
        Form {
            Section("Speech models") {
                ForEach(setup.models, id: \.rawValue) { model in
                    modelRow(model)
                }
            }

            Section {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Import local model")
                            .font(.body)
                        Text("Cohere Transcribe or Parakeet TDT in Core ML format, with vocabulary.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    if operation.task != nil && operation.pending == nil {
                        ProgressView().controlSize(.small)
                        Button("Cancel") { operation.task?.cancel() }
                            .controlSize(.small)
                    } else {
                        Button("Import Model…", action: chooseFolder)
                            .disabled(busy)
                    }
                }
                .padding(.vertical, 2)
                .listRowBackground(
                    dropTargeted
                        ? RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.accentColor.opacity(0.10))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(Color.accentColor.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                            )
                        : nil
                )
            } footer: {
                if let failure = operation.failure {
                    Label(failure, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.secondary, .orange)
                }
            }
        }
        .formStyle(.grouped)
        .dropDestination(for: URL.self) { urls, _ in
            guard !busy, urls.count == 1, let folder = urls.first, folder.isFileURL else { return false }
            importFolder(folder)
            return true
        } isTargeted: { targeted in
            dropTargeted = targeted && !busy
        }
        .confirmationDialog("Remove \(removing?.name ?? "model")?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { model in
            Button("Remove", role: .destructive) {
                guard !busy else { return }
                operation.run(model, setup: setup) {
                    try await model.remove()
                    setup.needsRepair.remove(model)
                }
            }
        } message: { model in
            Text(model.imported
                 ? "Only Cue’s copy will be deleted. Your original folder won’t change."
                 : "You can download this model again.")
        }
    }

    @ViewBuilder
    private func modelRow(_ model: SpeechModel) -> some View {
        LabeledContent {
            HStack(spacing: 8) {
                if operation.pending == model {
                    if let progress = operation.progress {
                        ProgressView(value: progress)
                            .frame(width: 72)
                        Text(progress.formatted(.percent.precision(.fractionLength(0))))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 34, alignment: .trailing)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    Button("Cancel") { operation.task?.cancel() }
                        .controlSize(.small)
                } else if !model.installed || setup.needsRepair.contains(model) {
                    if model.imported {
                        StatusBadge(title: "Reimport needed", tint: .orange)
                    } else {
                        Button(model.stored ? "Repair" : "Download") { download(model) }
                            .controlSize(.small)
                            .disabled(operation.task != nil)
                    }
                } else if setup.status.model == model {
                    StatusBadge(title: "Active", tint: .accentColor)
                        .accessibilityLabel("Selected")
                } else {
                    Button("Use") {
                        operation.run(model, setup: setup) { try await model.select() }
                    }
                    .controlSize(.small)
                    .disabled(busy)
                }

                if model.stored && operation.pending != model {
                    Button("Remove \(model.name)", systemImage: "trash", role: .destructive) {
                        removing = model
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Remove Model…")
                    .disabled(busy)
                }
            }
        } label: {
            Text(model.name)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(model.name)
            Text(model.imported ? "\(model.size) · Imported" : model.size)
        }
    }

    private func download(_ model: SpeechModel) {
        operation.run(model, setup: setup) {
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
        operation.run(nil, setup: setup) {
            let imported = try await SpeechModel.importModel(from: url)
            setup.needsRepair.remove(imported)
            if imported == setup.status.model && setup.status.modelInstalled { setup.warm(imported) }
        }
    }
}
