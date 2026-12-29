// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "MottoPing",
    platforms: [
        .macOS(.v13),
        .iOS(.v17)
    ],
    products: [
        .executable(name: "MottoPing", targets: ["MottoPing"]),
        .library(name: "MottoPingCore", targets: ["MottoPingCore"])
    ],
    targets: [
        .target(
            name: "MottoPingCore",
            path: "Sources/MottoPingCore"
        ),
        .executableTarget(
            name: "MottoPing",
            path: "Sources/MottoPing"
        ),
        .testTarget(
            name: "MottoPingCoreTests",
            dependencies: ["MottoPingCore"],
            path: "Tests/MottoPingCoreTests"
        )
    ]
)
