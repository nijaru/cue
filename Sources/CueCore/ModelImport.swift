import CryptoKit
import Foundation

extension SpeechModel {
    private struct Manifest: Codable {
        let name: String
        let files: [ModelFile]

        var id: String {
            var hash = SHA256()
            for file in files {
                hash.update(data: Data(file.path.utf8))
                hash.update(data: Data(file.sha256.utf8))
            }
            return "local-" + hash.finalize().prefix(10).map { String(format: "%02x", $0) }.joined()
        }
    }

    static var imports: [Self] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { folder -> Self? in
            guard folder.lastPathComponent.hasPrefix("local-"),
                  let data = try? Data(contentsOf: folder.appending(path: "cue.json")),
                  let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
                  !manifest.files.isEmpty, manifest.id == folder.lastPathComponent,
                  manifest.files.allSatisfy({ $0.bytes >= 0 && !$0.path.hasPrefix("/") && !$0.path.split(separator: "/").contains("..") })
            else { return nil }
            return Self(rawValue: manifest.id, name: manifest.name, files: manifest.files)
        }.sorted { ($0.name, $0.rawValue) < ($1.name, $1.rawValue) }
    }

    /// Copy only engine inputs, then validate the private copy before publishing it.
    public static func importModel(from folder: URL) async throws -> Self {
        guard folder.isFileURL else { throw CueError.unsupportedModel }
        let layout = try LocalModel.layout(in: folder)
        let fm = FileManager.default
        let stage = root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }
        var files: [ModelFile] = []
        try copyInputs(layout, from: folder, to: stage, files: &files)
        files.sort { $0.path < $1.path }
        let manifest = Manifest(name: folder.lastPathComponent, files: files)
        let catalogMatch = catalog.first { Set($0.files) == Set(files) }
        let model = catalogMatch ?? Self(rawValue: manifest.id, name: manifest.name, files: files)
        return try await RecognizerPool.shared.modifyLibrary {
            let fm = FileManager.default
            let existing = model.imported ? imports.first { $0.rawValue == model.rawValue } : model
            if let existing, existing.installed,
               existing.files.allSatisfy({ (try? $0.verify(existing.directory.appending(path: $0.path))) != nil }) {
                return existing
            }
            try Task.checkCancellation()
            try fm.createDirectory(at: model.directory.deletingLastPathComponent(), withIntermediateDirectories: true)
            if model.stored {
                // Never replace a damaged copy until the replacement passes.
                if model.imported { try await validate(stage, manifest: manifest) }
                _ = try fm.replaceItemAt(model.directory, withItemAt: stage)
            } else {
                // Core ML caches preparations by path. Use the final location
                // but keep it invisible to discovery until cue.json is committed.
                try fm.moveItem(at: stage, to: model.directory)
                if model.imported {
                    do { try await validate(model.directory, manifest: manifest) }
                    catch {
                        try? fm.removeItem(at: model.directory)
                        throw error
                    }
                }
            }
            return model
        }
    }

    private static func validate(_ folder: URL, manifest: Manifest) async throws {
        let recognize = try await LocalModel.load(from: folder)
        try Task.checkCancellation()
        // Exercise the complete graph, including the decoder, without a microphone.
        _ = try await recognize((0..<16000).map { sin(Float($0) * 0.1) * 0.02 }, nil)
        try Task.checkCancellation()
        try JSONEncoder().encode(manifest).write(to: folder.appending(path: "cue.json"), options: .atomic)
    }

    private static func copyInputs(_ paths: [String], from source: URL, to stage: URL,
                                   files: inout [ModelFile]) throws {
        let fm = FileManager.default
        for path in paths {
            try Task.checkCancellation()
            let item = source.appending(path: path)
            let destination = stage.appending(path: path)
            let type = try item.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if type.isDirectory == true && type.isSymbolicLink != true {
                try fm.createDirectory(at: destination, withIntermediateDirectories: true)
                let children = try fm.contentsOfDirectory(atPath: item.path).filter { !$0.hasPrefix(".") }
                try copyInputs(children.map { path + "/" + $0 }, from: source, to: stage, files: &files)
            } else {
                // Hugging Face snapshots use file links into their blob store.
                let file = item.resolvingSymlinksInPath()
                guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                    throw CueError.unsupportedModel
                }
                try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: file, to: destination)
                let info = try destination.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                guard info.isRegularFile == true, let size = info.fileSize else { throw CueError.unsupportedModel }
                files.append(ModelFile(path, size, try ModelFile.digest(destination)))
            }
        }
    }
}
