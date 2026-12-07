// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "KeyVoxGigaAM",
    platforms: [
        // Matches KeyVoxParakeet so every client of KeyVoxCore still resolves. The Core ML export
        // itself needs iOS 18 or macOS 15 at runtime; loading it earlier fails cleanly.
        .macOS(.v13),
        .iOS("18.0"),
    ],
    products: [
        .library(
            name: "KeyVoxGigaAM",
            targets: ["KeyVoxGigaAM"]
        ),
    ],
    dependencies: [
        .package(path: "../KeyVoxParakeet"),
    ],
    targets: [
        .target(
            name: "KeyVoxGigaAM",
            dependencies: [
                .product(name: "KeyVoxParakeet", package: "KeyVoxParakeet"),
            ],
            path: "Sources/KeyVoxGigaAM"
        ),
        .testTarget(
            name: "KeyVoxGigaAMTests",
            dependencies: [
                "KeyVoxGigaAM",
                .product(name: "KeyVoxParakeet", package: "KeyVoxParakeet"),
            ],
            path: "Tests/KeyVoxGigaAMTests",
            resources: [
                .copy("Fixtures"),
            ]
        ),
    ]
)
