// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Burnish",
    platforms: [.macOS(.v26)],
    dependencies: [
        // Sparkle updates, the language picker and window behavior, shared by my Mac apps. Brings Sparkle.
        .package(url: "https://github.com/matguitarist/AppShellKit", from: "0.5.0"),
        // The Activity page's viewer, shared by my Mac apps.
        .package(url: "https://github.com/matguitarist/LogKit", from: "0.8.0"),
        // Thumbnails decoded off the main thread, shared by my Mac apps.
        .package(url: "https://github.com/matguitarist/PictureKit", from: "0.5.0"),
        // Checked file copies and JSON files, shared by my Mac apps.
        .package(url: "https://github.com/matguitarist/FileKit", from: "0.5.0"),
        // Checked downloads that resume, for the Restore model. Shared by my Mac apps.
        .package(url: "https://github.com/matguitarist/DownloadKit", from: "0.5.0"),
        // Apple's array framework: runs the Restore model on the graphics chip. No distributed parts.
        .package(url: "https://github.com/ml-explore/mlx-swift", exact: "0.33.1", traits: []),
        // The self-test's and snapshots' plumbing, shared by my Mac apps.
        .package(url: "https://github.com/matguitarist/AppTestKit", from: "0.4.0"),
    ],
    targets: [
        // Reading, improving and writing pictures, with no SwiftUI, so tests run without the app.
        .target(name: "BurnishKit", dependencies: [.product(name: "FileKit", package: "FileKit"),
                                                   .product(name: "DownloadKit", package: "DownloadKit")]),
        // The Restore model, the only part that knows MLX.
        .target(name: "BurnishRestore", dependencies: [.product(name: "MLX", package: "mlx-swift")]),
        // Restores files from the command line, to measure the model and compare it with its reference.
        .executableTarget(name: "restore-files", dependencies: ["BurnishRestore"]),
        .executableTarget(
            name: "Burnish",
            dependencies: ["BurnishKit", "BurnishRestore",
                           .product(name: "FileKit", package: "FileKit"),
                           .product(name: "DownloadKit", package: "DownloadKit"),
                           .product(name: "AppShellDesign", package: "AppShellKit"),
                           .product(name: "AppShellUpdates", package: "AppShellKit"),
                           .product(name: "LogKitUI", package: "LogKit"),
                           .product(name: "PictureKitUI", package: "PictureKit"),
                           .product(name: "AppTestKit", package: "AppTestKit")],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)],
            // Sparkle.framework sits in Contents/Frameworks (build.sh copies it).
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "BurnishKitTests", dependencies: ["BurnishKit", .product(name: "DownloadKit", package: "DownloadKit")]),
        .testTarget(name: "BurnishRestoreTests", dependencies: ["BurnishRestore"]),
    ]
)
