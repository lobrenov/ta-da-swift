// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TaDaCLI",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "tada", targets: ["tada"]),
        .library(name: "TaDaCLI", targets: ["TaDaCLI"]),
    ],
    dependencies: [
        .package(path: "../TaDaCore"),
        // Pinned exactly, as every dependency is.
        .package(url: "https://github.com/apple/swift-argument-parser.git", exact: "1.8.2"),
    ],
    targets: [
        .target(
            name: "TaDaCLI",
            dependencies: [
                .product(name: "TaDaCore", package: "TaDaCore"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]
        ),
        .executableTarget(name: "tada", dependencies: ["TaDaCLI"]),
        .testTarget(
            name: "TaDaCLITests",
            dependencies: ["TaDaCLI", .product(name: "TaDaCore", package: "TaDaCore")],
            exclude: ["Golden"]
        ),
    ]
)
