// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TaDaCLI",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "tada", targets: ["tada"]),
    ],
    dependencies: [
        .package(path: "../TaDaCore"),
        // Pinned exactly, as every dependency is.
        .package(url: "https://github.com/apple/swift-argument-parser.git", exact: "1.8.2"),
    ],
    targets: [
        .executableTarget(
            name: "tada",
            dependencies: [
                .product(name: "TaDaCore", package: "TaDaCore"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]
        ),
        .testTarget(
            name: "TaDaCLITests",
            dependencies: ["tada", .product(name: "TaDaCore", package: "TaDaCore")],
            exclude: ["Golden"]
        ),
    ]
)
