// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Journal",
    platforms: [
        .iOS(.v16),
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "JournalKit",
            targets: ["JournalKit"]
        ),
    ],
    targets: [
        .target(
            name: "JournalKit",
            dependencies: [],
            path: "Sources/JournalKit"
        ),
        .testTarget(
            name: "JournalKitTests",
            dependencies: ["JournalKit"],
            path: "Tests/JournalKitTests"
        )
    ]
)
