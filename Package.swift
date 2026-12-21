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
        .target(name: "CueCore", dependencies: ["FluidAudio"]),
        .executableTarget(name: "CueCLI", dependencies: ["CueCore"]),
        .testTarget(name: "CueCoreTests", dependencies: ["CueCore"]),
        .testTarget(name: "CueTests", dependencies: ["Cue"]),
    ]
)
