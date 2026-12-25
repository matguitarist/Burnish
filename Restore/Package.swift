// swift-tools-version: 6.2
import PackageDescription

// Restore, kept apart from the app until its story (S-020) connects it: MLX needs Apple's Metal Toolchain to build.
let package = Package(
    name: "Restore",
    platforms: [.macOS(.v26)],
    products: [.library(name: "BurnishRestore", targets: ["BurnishRestore"])],
    dependencies: [
        // Apple's array framework: runs the Restore model on the graphics chip. No distributed parts.
        .package(url: "https://github.com/ml-explore/mlx-swift", exact: "0.33.1", traits: []),
    ],
    targets: [
        .target(name: "BurnishRestore", dependencies: [.product(name: "MLX", package: "mlx-swift")]),
        // Restores files from the command line, to compare with the model's reference.
        .executableTarget(name: "restore-files", dependencies: ["BurnishRestore"]),
        .testTarget(name: "BurnishRestoreTests", dependencies: ["BurnishRestore"]),
    ]
)
