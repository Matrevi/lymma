// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LiveLinkIntegration",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: "../../../apps/watchos/Packages/MotionKit"),
        .package(path: "../../../packages/training-core")
    ],
    targets: [
        .testTarget(name: "LiveLinkIntegrationTests", dependencies: [
            .product(name: "MotionKit", package: "MotionKit"),
            .product(name: "TrainingCore", package: "training-core")
        ])
    ]
)
