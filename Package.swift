// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Cue",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "Cue"),
        .testTarget(name: "CueTests", dependencies: ["Cue"]),
    ]
)
