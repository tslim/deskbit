// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Deskbit",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Deskbit", resources: [.copy("Art"), .copy("Pi")]),
        .testTarget(name: "DeskbitTests", dependencies: ["Deskbit"])
    ]
)
