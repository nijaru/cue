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
            Usage: cue transcribe <audio-file>
                   cue models install nano (\(Nano.downloadBytes / 1_000_000) MB)
            """
        do {
            if args == ["models", "install", "nano"] {
                diagnostic("Installing Cohere Transcribe 2 Nano…")
                try await Nano.install()
                diagnostic("Nano installed.")
            } else if args.count == 2, args[0] == "transcribe", !args[1].hasPrefix("-") {
                let file = URL(fileURLWithPath: args[1])
                guard FileManager.default.isReadableFile(atPath: file.path) else {
                    diagnostic("cue: cannot read \(args[1])")
                    exit(1)
                }
                print(try await Transcription.transcribe(file: file))
            } else if args == ["--help"] || args == ["-h"] {
                print(usage)
            } else {
                diagnostic(usage)
                exit(2)
            }
        } catch CueError.missingModel {
            diagnostic("cue: \(CueError.missingModel.localizedDescription) Run: cue models install nano")
            exit(1)
        } catch {
            diagnostic("cue: \(error.localizedDescription)")
            exit(1)
        }
    }
}
