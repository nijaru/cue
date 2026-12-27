import Foundation
import Testing
@testable import CueCore

struct ModelLibraryTests {
    private func inLibrary(_ body: (URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await SpeechModel.$root.withValue(folder.appending(path: "library")) {
            do {
                try await body(folder)
            } catch {
                await Transcription.releaseModels()
                throw error
            }
            await Transcription.releaseModels()
        }
    }

    @Test func verificationTracksInstalledFileAcrossLoads() async throws {
        try await inLibrary { folder in
            let file = folder.appending(path: "model.gguf")
            let cache = folder.appending(path: "cache")
            let fm = FileManager.default
            let date = Date(timeIntervalSince1970: 1_700_000_000)
            try Data("good".utf8).write(to: file)
            try fm.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
            let asset = ModelAsset(url: file, bytes: 4, sha256: try ModelAsset.digest(file))
            try asset.verifyForLoad(cache: cache)
            let record = cache.appending(component: asset.sha256)
            try fm.setAttributes([.modificationDate: date], ofItemAtPath: record.path)
            try asset.verifyForLoad(cache: cache)
            #expect(try record.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == date)

            let stamp = try Data(contentsOf: record)
            try Data("broken".utf8).write(to: record)
            try asset.verifyForLoad(cache: cache)
            #expect(try Data(contentsOf: record) == stamp)
            let repinned = ModelAsset(url: file, bytes: 4, sha256: String(repeating: "0", count: 64))
            #expect(throws: CueError.invalidDownload("model.gguf")) { try repinned.verifyForLoad(cache: cache) }

            // A same-size edit with restored mtime must invalidate the cached check.
            let handle = try FileHandle(forWritingTo: file)
            try handle.write(contentsOf: Data("oops".utf8))
            try handle.close()
            try fm.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
            #expect(throws: CueError.invalidDownload("model.gguf")) { try asset.verifyForLoad(cache: cache) }

            try Data("good".utf8).write(to: file, options: .atomic)
            try asset.verifyForLoad(cache: cache)
            try Data("oops".utf8).write(to: file, options: .atomic)
            #expect(throws: CueError.invalidDownload("model.gguf")) { try asset.verifyForLoad(cache: cache) }
        }
    }

    @Test func pinnedCatalog() {
        #expect(SpeechModel.catalog.map(\.role) == ["Balanced", "Fast", "Quality"])
        #expect(SpeechModel.catalog.map(\.size) == ["335 MB", "486 MB", "1.4 GB"])
        #expect(SpeechModel.full.languageCodes == SpeechModel.nano.languageCodes)
        for model in SpeechModel.catalog {
            #expect(model.download?.lastPathComponent == model.filename)
            #expect(model.filename.hasSuffix(".gguf"))
            #expect(model.sha256.wholeMatch(of: /[a-f0-9]{64}/) != nil)
            #expect(model.download?.deletingLastPathComponent().lastPathComponent.wholeMatch(of: /[a-f0-9]{40}/) != nil)
        }
    }

    @Test func discoveryIgnoresTruncatedHeadersAndNonModels() async throws {
        try await inLibrary { _ in
            let folder = SpeechModel.root.appending(path: "local-" + String(repeating: "0", count: 64))
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appending(path: "broken.gguf")
            for data in [Data("GGUF".utf8), Data(repeating: 0, count: 128)] {
                try data.write(to: file)
                #expect(SpeechModel.available == SpeechModel.catalog)
            }
        }
    }

    @Test func invalidModelNeverPublishes() async throws {
        try await inLibrary { folder in
            let file = folder.appending(path: "bad.gguf")
            try Data("not a model".utf8).write(to: file)
            await #expect(throws: (any Error).self) { try await SpeechModel.importModel(from: file) }
            #expect(try FileManager.default.contentsOfDirectory(atPath: SpeechModel.root.path).isEmpty)
            #expect(SpeechModel.available == SpeechModel.catalog)
            #expect(SpeechModel.selected == .nano)
        }
    }

    @Test(.timeLimit(.minutes(4)), .enabled(if: ProcessInfo.processInfo.environment["CUE_TEST_ULTRA"] == "1"))
    func failedUltraSwitchPreservesNanoAndAllowsRetry() async throws {
        let nano = SpeechModel.nano.url
        let ultra = SpeechModel.ultra.url
        try await inLibrary { _ in
            _ = try await SpeechModel.importModel(from: nano)
            _ = try await SpeechModel.importModel(from: ultra)
            try await SpeechModel.nano.select()
            // Damage only the isolated copy, without changing its size.
            let handle = try FileHandle(forWritingTo: SpeechModel.ultra.url)
            try handle.write(contentsOf: Data("FAIL".utf8))
            try handle.close()
            await #expect(throws: CueError.invalidDownload(SpeechModel.ultra.filename)) {
                try await SpeechModel.ultra.select()
            }
            #expect(SpeechModel.selected == .nano)
            try await Transcription.prewarm()
            _ = try await SpeechModel.importModel(from: ultra)
            try await SpeechModel.ultra.select()
            #expect(SpeechModel.selected == .ultra)
            try await SpeechModel.nano.select()
            #expect(SpeechModel.selected == .nano)
        }
    }

    @Test(.timeLimit(.minutes(4)), .enabled(if: ProcessInfo.processInfo.environment["CUE_TEST_NANO"] == "1"))
    func compatibleNonCatalogImportSelectionAndRemoval() async throws {
        let nano = SpeechModel.nano.url
        try await inLibrary { folder in
            let source = folder.appending(path: "My local recognizer.gguf")
            try FileManager.default.copyItem(at: nano, to: source)
            let builtin = try await SpeechModel.importModel(from: source)
            #expect(builtin == .nano)
            // Extra trailing padding changes the digest without changing the tensors.
            let handle = try FileHandle(forWritingTo: source)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(count: 32))
            try handle.close()
            let local = try await SpeechModel.importModel(from: source)
            try #require(local.imported && local.installed)
            #expect(local.name == "My local recognizer")
            #expect(try await SpeechModel.importModel(from: source) == local)
            #expect(SpeechModel.imports == [local])
            try await local.select()
            #expect(SpeechModel.selected == local)
            try await local.remove()
            #expect(SpeechModel.selected == .nano)
            #expect(SpeechModel.imports.isEmpty)
            try await builtin.remove()
            #expect(!SpeechModel.nano.stored)
            #expect(FileManager.default.fileExists(atPath: source.path))
        }
    }
}
