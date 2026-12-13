// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DriveSync",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "DriveSync", path: "Sources/DriveSync")
    ]
)
