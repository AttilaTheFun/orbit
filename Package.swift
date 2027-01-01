// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Orbit",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .executable(name: "Orbit", targets: ["Orbit"]),
        .executable(name: "OrbitCLI", targets: ["OrbitCLI"]),
        .library(name: "OrbitLibrary", targets: ["OrbitLibrary"]),
    ],
    dependencies: [
        .package(url: "https://github.com/AttilaTheFun/shaker.git", exact: "0.74.1"),
    ],
    targets: [
        .target(name: "OrbitLibrary", dependencies: [
            .product(name: "ShakerWorld", package: "shaker"),
            .product(name: "ShakerGeometry", package: "shaker"),
            .product(name: "ShakerScene", package: "shaker"),
        ]),
        .executableTarget(name: "Orbit", dependencies: ["OrbitLibrary"]),
        .executableTarget(name: "OrbitCLI", dependencies: ["OrbitLibrary"]),
        .testTarget(name: "OrbitLibraryTests", dependencies: [
            "OrbitLibrary",
            .product(name: "ShakerWorld", package: "shaker"),
            .product(name: "ShakerGeometry", package: "shaker"),
            .product(name: "ShakerScene", package: "shaker"),
        ]),
    ]
)
