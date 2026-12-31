// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Deskbit",
    platforms: [.macOS(.v14)],
    targets: [
        .systemLibrary(name: "CLZO", pkgConfig: "lzo2", providers: [.brew(["lzo"])]),
        .systemLibrary(name: "CZstd", pkgConfig: "libzstd", providers: [.brew(["zstd"])]),
        .executableTarget(name: "Deskbit", dependencies: ["CLZO", "CZstd"], resources: [.copy("Art"), .copy("Cursor"), .copy("Pi"), .copy("Superego")]),
        .testTarget(name: "DeskbitTests", dependencies: ["Deskbit", "CZstd"])
    ]
)
