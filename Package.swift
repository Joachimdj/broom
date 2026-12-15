// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Broom",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CDirScan"),
        .target(name: "BroomCore", dependencies: ["CDirScan"]),
        .executableTarget(name: "Broom", dependencies: ["BroomCore"]),
        .testTarget(name: "BroomCoreTests", dependencies: ["BroomCore"]),
        .testTarget(name: "BroomTests", dependencies: ["Broom", "BroomCore"]),
    ]
)
