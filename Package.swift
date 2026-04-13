// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GMenu",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "GMenu",
            path: "Sources/GMenu"
        ),
        .testTarget(
            name: "GMenuTests",
            dependencies: ["GMenu"],
            path: "Tests/GMenuTests"
        )
    ]
)
