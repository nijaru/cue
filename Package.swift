// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Cue",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "CueApp", targets: ["Cue"]),
        .executable(name: "cue", targets: ["CueCLI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8"),
    ],
    targets: [
        .executableTarget(name: "Cue", dependencies: ["CueCore"]),
        .binaryTarget(
            name: "CTranscribe",
            url: "https://github.com/handy-computer/transcribe.cpp/releases/download/v0.6.0/TranscribeCpp.xcframework.zip",
            checksum: "f28118bb9223a5165319fff039af5ba0c8d645b55840ea9644c7d9ca88363ccd"
        ),
        .target(name: "CueCore", dependencies: ["FluidAudio", "CTranscribe"]),
        .executableTarget(name: "CueCLI", dependencies: ["CueCore"]),
        .testTarget(name: "CueCoreTests", dependencies: ["CueCore"]),
        .testTarget(name: "CueTests", dependencies: ["Cue"]),
    ]
)
