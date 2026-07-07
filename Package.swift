// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "ReadCompatibilityKit",
    platforms: [
        .iOS(.v16),
        .macOS(.v13)
    ],
    products: [
        .library(name: "ReadCompatibility", targets: ["ReadCompatibility"]),
        .library(name: "ReadSourceEngine", targets: ["ReadSourceEngine"]),
        .library(name: "ReadSpeech", targets: ["ReadSpeech"]),
        .library(name: "ReadPurify", targets: ["ReadPurify"]),
        .library(name: "ReadData", targets: ["ReadData"]),
        .library(name: "ReadShareImport", targets: ["ReadShareImport"]),
        .library(name: "ReadUI", targets: ["ReadUI"]),
        .library(name: "ReadAppShell", targets: ["ReadAppShell"]),
        .executable(name: "ReadIOSApp", targets: ["ReadIOSApp"]),
        .executable(name: "ReadCompatibilitySmokeTests", targets: ["ReadCompatibilitySmokeTests"]),
        .executable(name: "ReadWebDAVInteropTests", targets: ["ReadWebDAVInteropTests"])
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", from: "0.9.19")
    ],
    targets: [
        .target(name: "ReadCompatibility"),
        .target(
            name: "ReadSourceEngine",
            dependencies: [
                "ReadCompatibility",
                .product(name: "ZIPFoundation", package: "ZIPFoundation")
            ]
        ),
        .target(
            name: "ReadSpeech",
            dependencies: ["ReadCompatibility"]
        ),
        .target(
            name: "ReadPurify",
            dependencies: ["ReadCompatibility"]
        ),
        .target(
            name: "ReadData",
            dependencies: [
                "ReadCompatibility",
                "ReadSourceEngine",
                "ReadSpeech",
                "ReadPurify",
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "ZIPFoundation", package: "ZIPFoundation")
            ]
        ),
        .target(name: "ReadShareImport"),
        .target(
            name: "ReadUI",
            dependencies: [
                "ReadCompatibility",
                "ReadData",
                "ReadShareImport",
                "ReadSourceEngine",
                "ReadPurify",
                "ReadSpeech"
            ]
        ),
        .target(
            name: "ReadAppShell",
            dependencies: [
                "ReadCompatibility",
                "ReadSourceEngine",
                "ReadSpeech",
                "ReadPurify",
                "ReadData",
                "ReadShareImport",
                "ReadUI"
            ]
        ),
        .executableTarget(
            name: "ReadIOSApp",
            dependencies: [
                "ReadAppShell"
            ]
        ),
        .executableTarget(
            name: "ReadCompatibilitySmokeTests",
            dependencies: [
                "ReadCompatibility",
                "ReadSourceEngine",
                "ReadSpeech",
                "ReadPurify",
                "ReadData",
                "ReadShareImport",
                "ReadUI",
                "ReadAppShell",
                .product(name: "ZIPFoundation", package: "ZIPFoundation")
            ],
            resources: [
                .copy("Fixtures")
            ]
        ),
        .executableTarget(
            name: "ReadWebDAVInteropTests",
            dependencies: [
                "ReadData"
            ]
        )
    ]
)
