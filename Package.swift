// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Deskbit",
    platforms: [.macOS(.v14)],
    targets: [
        .systemLibrary(name: "CLZO", pkgConfig: "lzo2", providers: [.brew(["lzo"])]),
        .executableTarget(name: "Deskbit", dependencies: ["CLZO"], resources: [.copy("Art"), .copy("Pi"), .copy("Superego")]),
        .testTarget(name: "DeskbitTests", dependencies: ["Deskbit"])
    ]
)
