import CueCore
import Foundation

struct CleanupModel: Identifiable, Sendable {
    static let emberon = Self(asset: Cleanup.asset)
    static let root = Cleanup.asset.url.deletingLastPathComponent()
    let asset: ModelAsset
    var id: String { asset.sha256 }
    var imported: Bool { id != Self.emberon.id }
    var name: String { imported ? asset.url.deletingPathExtension().lastPathComponent : "Emberon-2" }

    static func imports(in root: URL = root) -> [Self] {
        let fm = FileManager.default
        let folders = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { folder -> Self? in
            let digest = folder.lastPathComponent
            guard digest.wholeMatch(of: /[0-9a-f]{64}/) != nil, digest != emberon.id,
                  (try? folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
                  let file = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                    .first(where: { $0.pathExtension.lowercased() == "gguf" }),
                  let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  info.isRegularFile == true, let bytes = info.fileSize else { return nil }
            return Self(asset: ModelAsset(url: file, bytes: bytes, sha256: digest))
        }.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }
}

extension Cleanup {
    func importModel(from file: URL, into root: URL = CleanupModel.root) throws -> CleanupModel {
        guard !stopping else { throw CancellationError() }
        try Task.checkCancellation()
        let fm = FileManager.default
        let invalid = CueError.engine("Choose a compatible ChatML GGUF cleanup model.")
        guard file.isFileURL, file.pathExtension.lowercased() == "gguf" else { throw invalid }
        let source = file.resolvingSymlinksInPath()
        guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw invalid }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let stage = root.appending(path: UUID().uuidString + ".gguf")
        defer { try? fm.removeItem(at: stage) }
        try fm.copyItem(at: source, to: stage)
        try Task.checkCancellation()
        guard let size = try stage.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0 else { throw invalid }
        let digest = try ModelAsset.digest(stage)
        let target = root.appending(component: digest).appending(component: file.lastPathComponent)
        let model = ([CleanupModel.emberon] + CleanupModel.imports(in: root)).first { $0.id == digest }
            ?? CleanupModel(asset: ModelAsset(url: target, bytes: size, sha256: digest))
        if (try? model.asset.verify(model.asset.url)) != nil { return model }
        try Task.checkCancellation()
        release()
        let sample = "Do not restart the server."
        guard let decoder = CleanupDecoder(file: stage, imported: model.imported),
              let output = decoder.clean(sample, deadline: .now.advanced(by: .seconds(5))),
              Self.accepts(output, for: sample, allowFillers: false) else { throw invalid }
        try model.asset.publish(stage)
        return model
    }
}
