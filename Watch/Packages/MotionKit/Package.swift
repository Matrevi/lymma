// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MotionKit",
    platforms: [.iOS(.v17), .watchOS(.v10), .macOS(.v14)],
    products: [
        .library(name: "MotionKit", targets: ["MotionKit"]),
        .executable(name: "lscli", targets: ["lscli"]),
    ],
    targets: [
        .target(name: "MotionKit"),
        // Mac 端分析工具：真机数据 → 报告 / CSV / HTML 波形
        .executableTarget(name: "lscli", dependencies: ["MotionKit"]),
        .testTarget(name: "MotionKitTests", dependencies: ["MotionKit"]),
    ]
)
