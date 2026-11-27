// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SiftBar",
    platforms: [.macOS(.v13)],
    targets: [
        .target(
            name: "SiftBarCore",
            path: "Sources/SiftBarCore"
        ),
        .executableTarget(
            name: "SiftBar",
            dependencies: ["SiftBarCore"],
            path: "Sources/SiftBar"
        ),
        .testTarget(
            name: "SiftBarTests",
            dependencies: ["SiftBarCore"],
            path: "Tests/SiftBarTests"
        )
    ]
)
