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
        // Sparkle 2.11.0. Its manifest verifies the binary artifact checksum.
        .package(url: "https://github.com/sparkle-project/Sparkle.git", revision: "bef2743ccad93e1c04e70c44cd80252d90d2637f"),
    ],
    targets: [
        .target(name: "WhisperCore", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")]),
        .executableTarget(
            name: "OpenWhisper",
            dependencies: ["WhisperCore", .product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .executableTarget(name: "WhisperBenchmark", dependencies: ["WhisperCore"]),
        .testTarget(name: "WhisperCoreTests", dependencies: ["WhisperCore"]),
        .testTarget(name: "OpenWhisperTests", dependencies: ["OpenWhisper"]),
    ]
)
