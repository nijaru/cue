// swift-tools-version: 6.3
import PackageDescription

let package = Package(
    name: "Cue",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "CueApp", targets: ["Cue"]),
        .executable(name: "cue", targets: ["CueCLI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/flewgg/FloatingPermissions.git", exact: "0.2.1"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", exact: "1.8.2"),
    ],
    targets: [
        .executableTarget(name: "Cue", dependencies: ["CueCore", "llama", "Sparkle", "FloatingPermissions"]),
        .binaryTarget(
            name: "Sparkle",
            url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-for-Swift-Package-Manager.zip",
            checksum: "f5328479d1cc4474e22ee872b4bba05f1db736490aedf9edfa50cf07f98a6c15"
        ),
        .binaryTarget(
            name: "llama",
            url: "https://github.com/ggml-org/llama.cpp/releases/download/b13563/llama-b13563-xcframework.zip",
            checksum: "7ce8f1ce131f6972d1e79c7b7f7e216d812b895f47476762eacbdabc19ac4eaf"
        ),
        .binaryTarget(
            name: "CTranscribe",
            url: "https://github.com/handy-computer/transcribe.cpp/releases/download/v0.6.0/TranscribeCpp.xcframework.zip",
            checksum: "f28118bb9223a5165319fff039af5ba0c8d645b55840ea9644c7d9ca88363ccd"
        ),
        .target(name: "CueCore", dependencies: ["CTranscribe"]),
        .executableTarget(name: "CueCLI", dependencies: [
            "CueCore", .product(name: "ArgumentParser", package: "swift-argument-parser"),
        ]),
        .testTarget(name: "CueCoreTests", dependencies: ["CueCore"]),
        .testTarget(name: "CueTests", dependencies: ["Cue"]),
    ]
)
