// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SieveBar",
    platforms: [.macOS(.v13)],
    targets: [
        .target(
            name: "SieveBarCore",
            path: "Sources/SieveBarCore"
        ),
        .executableTarget(
            name: "SieveBar",
            dependencies: ["SieveBarCore"],
            path: "Sources/SieveBar"
        ),
        .testTarget(
            name: "SieveBarTests",
            dependencies: ["SieveBarCore"],
            path: "Tests/SieveBarTests"
        )
    ]
)
