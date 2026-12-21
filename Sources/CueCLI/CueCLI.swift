import CueCore
import Foundation

@main
struct CueCLI {
    static func diagnostic(_ text: String) {
        FileHandle.standardError.write(Data((text + "\n").utf8))
    }

    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        let usage = """
            Usage: cue transcribe [--language <auto|code>] <audio-file>
                   cue models list
                   cue models install <nano|ultra>
                   cue models import <folder>
                   cue models select <id>
                   cue models remove <id>
            """
        let selected = SpeechModel.selected
        do {
            if args == ["models", "list"] {
                for model in SpeechModel.available {
                    let state = model.installed ? "installed" : "not installed"
                    print("\(model == selected ? "*" : " ") \(model.rawValue)\t\(model.name) · \(model.size) · \(state)")
                }
            } else if args.count == 3, args[0] == "models", args[1] == "import" {
                let model = try await SpeechModel.importModel(from: URL(fileURLWithPath: args[2], isDirectory: true))
                diagnostic("Imported \(model.name) (\(model.rawValue)).")
            } else if args.count == 3, args[0] == "models", args[1] == "install",
                      let model = SpeechModel.available.first(where: { !$0.imported && $0.rawValue == args[2] }) {
                diagnostic("Installing \(model.name) (\(model.size))…")
                try await model.install()
                diagnostic("\(model.name) installed.")
            } else if args.count == 3, args[0] == "models", args[1] == "select",
                      let model = SpeechModel.available.first(where: { $0.rawValue == args[2] }) {
                try await model.select()
                diagnostic("Selected \(model.name).")
            } else if args.count == 3, args[0] == "models", args[1] == "remove",
                      let model = SpeechModel.available.first(where: { $0.rawValue == args[2] }) {
                try await model.remove()
                diagnostic("Removed \(model.name).")
            } else if args.first == "transcribe" {
                guard args.count == 2 || (args.count == 4 && args[1] == "--language"),
                      let path = args.last, !path.hasPrefix("-") else {
                    diagnostic(usage)
                    exit(2)
                }
                let code = args.count == 4 ? args[2].lowercased() : "auto"
                let file = URL(fileURLWithPath: path)
                guard FileManager.default.isReadableFile(atPath: file.path) else {
                    diagnostic("cue: cannot read \(path)")
                    exit(1)
                }
                print(try await Transcription.transcribe(file: file, model: selected, language: code == "auto" ? nil : code))
            } else if args == ["--help"] || args == ["-h"] {
                print(usage)
            } else {
                diagnostic(usage)
                exit(2)
            }
        } catch CueError.missingModel {
            let name = args.first == "models" ? args.last! : selected.rawValue
            let hint = name.hasPrefix("local-") ? "Import the model again." : "Run: cue models install \(name)"
            diagnostic("cue: \(CueError.missingModel.localizedDescription) \(hint)")
            exit(1)
        } catch {
            diagnostic("cue: \(error.localizedDescription)")
            exit(1)
        }
    }
}
