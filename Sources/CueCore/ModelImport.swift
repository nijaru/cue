import Foundation

extension SpeechModel {
    static var imports: [Self] {
        let fm = FileManager.default
        let folders = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { folder -> Self? in
            let id = folder.lastPathComponent
            guard id.wholeMatch(of: /local-[0-9a-f]{64}/) != nil,
                  (try? folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
                  let file = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                    .first(where: { $0.pathExtension.lowercased() == "gguf" }),
                  let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  info.isRegularFile == true, let size = info.fileSize, size > 24,
                  let handle = try? FileHandle(forReadingFrom: file) else { return nil }
            defer { try? handle.close() }
            // Discovery runs on the UI path. Check the GGUF magic without
            // hashing or loading a multi-gigabyte model on every refresh.
            guard (try? handle.read(upToCount: 4)) == Data("GGUF".utf8) else { return nil }
            return local(file, bytes: size, digest: String(id.dropFirst(6)))
        }.sorted { ($0.name, $0.rawValue) < ($1.name, $1.rawValue) }
    }

    private static func local(_ file: URL, bytes: Int, digest: String) -> Self {
        Self(rawValue: "local-" + digest, name: file.deletingPathExtension().lastPathComponent,
             role: "Imported", filename: file.lastPathComponent, downloadBytes: bytes, sha256: digest, download: nil)
    }

    public static func importModel(from file: URL) async throws -> Self {
        let fm = FileManager.default
        guard file.isFileURL, file.pathExtension.lowercased() == "gguf" else { throw CueError.unsupportedModel }
        let source = file.resolvingSymlinksInPath()
        guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw CueError.unsupportedModel
        }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let stage = root.appending(path: UUID().uuidString + ".gguf")
        defer { try? fm.removeItem(at: stage) }
        try fm.copyItem(at: source, to: stage)
        guard let bytes = try stage.resourceValues(forKeys: [.fileSizeKey]).fileSize, bytes > 0 else {
            throw CueError.unsupportedModel
        }
        let digest = try ModelAsset.digest(stage)
        return try await RecognizerPool.shared.modifyLibrary {
            let model = available.first { $0.sha256 == digest } ?? local(file, bytes: bytes, digest: digest)
            if (try? model.asset.verify(model.url)) != nil { return model }
            // A GGUF can contain a non-speech model. Exercise the actual decoder
            // on the staged copy before exposing anything in the library.
            let recognize = try GGUFRecognizer.load(file: stage, model: model)
            _ = try await recognize((0..<16_000).map { sin(Float($0) * 0.1) * 0.02 }[...], nil)
            try model.asset.publish(stage)
            return model
        }
    }
}
