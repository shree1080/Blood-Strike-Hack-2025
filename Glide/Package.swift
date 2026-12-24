// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Glide",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Glide", targets: ["Glide"]),
        .library(name: "GlideCore", targets: ["GlideCore"]),
    ],
    targets: [
        .target(
            name: "GlideCore",
            path: "Sources/GlideCore"
        ),
        .executableTarget(
            name: "Glide",
            dependencies: ["GlideCore"],
            path: "Sources/Glide"
        ),
        .testTarget(
            name: "GlideCoreTests",
            dependencies: ["GlideCore"],
            path: "Tests/GlideCoreTests"
        ),
    ]
)
