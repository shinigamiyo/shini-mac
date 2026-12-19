// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Shini",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "Shini", targets: ["Shini"])],
    dependencies: [
        .package(url: "https://github.com/argmaxinc/argmax-oss-swift.git", exact: "1.1.1"),
        .package(url: "https://github.com/ml-explore/mlx-swift-lm.git", exact: "3.33.0"),
        .package(url: "https://github.com/huggingface/swift-transformers.git", from: "1.3.0")
    ],
    targets: [
        .target(name: "ShiniCore", dependencies: [
            .product(name: "WhisperKit", package: "argmax-oss-swift"),
            .product(name: "SpeakerKit", package: "argmax-oss-swift"),
            .product(name: "MLXLLM", package: "mlx-swift-lm"),
            .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
            .product(name: "MLXHuggingFace", package: "mlx-swift-lm"),
            .product(name: "Tokenizers", package: "swift-transformers")
        ]),
        .executableTarget(name: "Shini", dependencies: ["ShiniCore"], resources: [.copy("Web"), .copy("Lucide")]),
        .testTarget(name: "ShiniCoreTests", dependencies: ["ShiniCore"])
    ],
    swiftLanguageModes: [.v5]
)
