// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "OpenWhisper",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "OpenWhisper", targets: ["OpenWhisper"]),
        .executable(name: "whisper-benchmark", targets: ["WhisperBenchmark"]),
    ],
    dependencies: [
        .package(
            url: "https://github.com/FluidInference/FluidAudio.git",
            revision: "84f3724aa6fd7b53cb90360270acdf0276665fb4",
            traits: []
        ),
    ],
    targets: [
        .target(name: "WhisperCore", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")]),
        .executableTarget(name: "OpenWhisper", dependencies: ["WhisperCore"]),
        .executableTarget(name: "WhisperBenchmark", dependencies: ["WhisperCore"]),
        .testTarget(name: "WhisperCoreTests", dependencies: ["WhisperCore"]),
        .testTarget(name: "OpenWhisperTests", dependencies: ["OpenWhisper"]),
    ]
)
