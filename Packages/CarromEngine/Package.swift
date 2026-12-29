// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CarromEngine",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "CarromEngine", targets: ["CarromEngine"])
    ],
    targets: [
        .target(
            name: "CarromEngine",
            path: "Sources/CarromEngine"
        ),
        .testTarget(
            name: "CarromEngineTests",
            dependencies: ["CarromEngine"],
            path: "Tests/CarromEngineTests"
        )
    ]
)
