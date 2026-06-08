// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "MottoPing",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "MottoPing", targets: ["MottoPing"])
    ],
    targets: [
        .executableTarget(
            name: "MottoPing",
            path: "Sources/MottoPing"
        )
    ]
)
