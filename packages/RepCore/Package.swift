// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RepCore",
    platforms: [.iOS(.v17), .watchOS(.v10), .macOS(.v14)],
    products: [.library(name: "RepCore", targets: ["RepCore"])],
    targets: [
        .target(name: "RepCore"),
        .testTarget(name: "RepCoreTests", dependencies: ["RepCore"])
    ]
)
