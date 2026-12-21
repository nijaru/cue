import ArgumentParser
import CueCore
import Foundation

@main
struct CueCLI: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "cue", abstract: "Transcribe audio locally on your Mac.",
        subcommands: [Transcribe.self, Models.self])

    static func main() async {
        // Drain Metal work before ArgumentParser exits, including on errors.
        do {
            var command = try await asyncParseAsRoot()
            if var asyncCommand = command as? AsyncParsableCommand {
                try await asyncCommand.run()
            } else {
                try command.run()
            }
            await Transcription.shutdown()
        } catch {
            await Transcription.shutdown()
            exit(withError: error)
        }
    }
}

private func diagnostic(_ text: String) {
    FileHandle.standardError.write(Data((text + "\n").utf8))
}

private func lookup(_ id: String) throws -> SpeechModel {
    guard let model = SpeechModel.available.first(where: { $0.rawValue == id }) else {
        throw ValidationError("Unknown model '\(id)'. Run: cue models list")
    }
    return model
}

private func missing(_ model: SpeechModel) -> ExitCode {
    let hint = model.imported ? "Import the model again." : "Run: cue models install \(model.rawValue)"
    diagnostic("cue: \(CueError.missingModel.localizedDescription) \(hint)")
    return .failure
}

private struct Transcribe: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Write an audio file’s transcript to standard output.",
        usage: "cue transcribe [--model <id>] [--language <code>] <audio-file>")

    @Option(help: "Speech model ID. Defaults to the app’s selected model.") var model: [String] = []
    @Option(help: "Language code or auto (default).") var language: [String] = []
    @Argument(help: "Audio file to transcribe.", completion: .file()) var audioFile: String

    func validate() throws {
        guard model.count <= 1, language.count <= 1 else {
            throw ValidationError("Specify --model and --language at most once each.")
        }
    }

    func run() async throws {
        let selected = try model.first.map(lookup) ?? .selected
        let code = language.first?.lowercased() ?? "auto"
        guard code == "auto" || selected.languageCodes.contains(code) else {
            let choices = (["auto"] + selected.languageCodes).joined(separator: ", ")
            throw ValidationError("Supported languages for \(selected.name): \(choices)")
        }
        guard FileManager.default.isReadableFile(atPath: audioFile) else {
            diagnostic("cue: cannot read \(audioFile)")
            throw ExitCode.failure
        }
        do {
            let file = URL(fileURLWithPath: audioFile)
            print(try await Transcription.transcribe(file: file, model: selected, language: code == "auto" ? nil : code))
        } catch CueError.missingModel {
            throw missing(selected)
        }
    }
}

private struct Models: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Manage speech models shared with the app.",
        subcommands: [List.self, Install.self, Import.self, Select.self, Remove.self])

    struct List: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "List models and mark the selected model with *.")

        func run() {
            let selected = SpeechModel.selected
            for model in SpeechModel.available {
                let state = model.installed ? "installed" : "not installed"
                print("\(model == selected ? "*" : " ") \(model.rawValue)\t\(model.name) · \(model.role) · \(model.size) · \(state)")
            }
        }
    }

    struct Install: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Download a catalog model.")
        @Argument(help: "Catalog model ID.") var id: String

        func run() async throws {
            let model = try lookup(id)
            guard !model.imported else { throw ValidationError("Use 'cue models import' for local models.") }
            diagnostic("Installing \(model.name) (\(model.size))…")
            try await model.install()
            diagnostic("Installed \(model.name).")
        }
    }

    struct Import: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Import a local GGUF speech model.")
        @Argument(completion: .file(extensions: ["gguf"])) var file: String

        func run() async throws {
            let model = try await SpeechModel.importModel(from: URL(fileURLWithPath: file))
            diagnostic("Imported \(model.name) (\(model.rawValue)).")
        }
    }

    struct Select: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Select an installed model for Cue and the CLI.")
        @Argument var id: String

        func run() async throws {
            let model = try lookup(id)
            do { try await model.select() } catch CueError.missingModel { throw missing(model) }
            diagnostic("Selected \(model.name).")
        }
    }

    struct Remove: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Remove an installed model from Cue.")
        @Argument var id: String

        func run() async throws {
            let model = try lookup(id)
            do { try await model.remove() } catch CueError.missingModel { throw missing(model) }
            diagnostic("Removed \(model.name).")
        }
    }
}
