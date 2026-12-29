// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Imageline",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "ImagelineCore", targets: ["ImagelineCore"]),
        .executable(name: "Imageline", targets: ["ImagelineApp"]),
        .executable(name: "ImagelineChecks", targets: ["ImagelineChecks"])
    ],
    targets: [
        .target(
            name: "ImagelineCore",
            path: "Sources/ImagelineCore"
        ),
        .executableTarget(
            name: "ImagelineApp",
            dependencies: ["ImagelineCore"],
            path: "Sources/ImagelineApp"
        ),
        .executableTarget(
            name: "ImagelineChecks",
            dependencies: ["ImagelineCore"],
            path: "Tests/ImagelineChecks"
        )
    ]
)
