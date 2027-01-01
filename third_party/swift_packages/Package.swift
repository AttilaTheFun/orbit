// swift-tools-version: 6.2
import PackageDescription

// Isomer supplies the portable system frameworks in Bazel builds.
let package = Package(
    name: "OrbitDependencies",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/AttilaTheFun/isomer.git", exact: "0.88.1"),
        .package(url: "https://github.com/AttilaTheFun/shaker.git", exact: "0.74.1"),
    ]
)
