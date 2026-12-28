import Foundation
import Testing
@testable import Deskbit

@Test func superegoInstallPublishesOnlyTheBundledDaemonAndCanRunTwice() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: root) }
    let home = root.appendingPathComponent(".superego")
    let installer = SuperegoExtension(home: home)
    #expect(installer.status == .missing)
    try installer.install()
    #expect(installer.status == .installed)
    let destination = home.appendingPathComponent("user-extensions/deskbit/daemon.ts")
    let source = try #require(Bundle.module.url(forResource: "daemon", withExtension: "ts", subdirectory: "Superego"))
    #expect(try Data(contentsOf: destination) == Data(contentsOf: source))
    let inode = try files.attributesOfItem(atPath: destination.path)[.systemFileNumber] as? NSNumber
    try installer.install()
    #expect(try files.attributesOfItem(atPath: destination.path)[.systemFileNumber] as? NSNumber == inode)
    #expect(try files.contentsOfDirectory(atPath: home.path) == ["user-extensions"])
    #expect(try files.contentsOfDirectory(atPath: home.appendingPathComponent("user-extensions").path) == ["deskbit"])
    #expect(try files.contentsOfDirectory(atPath: destination.deletingLastPathComponent().path) == ["daemon.ts"])
}

@Test func superegoInstallPreservesExistingExtensions() throws {
    let files = FileManager.default
    let home = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: home) }
    let installer = SuperegoExtension(home: home)
    let folder = installer.destination.deletingLastPathComponent()
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    #expect(installer.status == .conflict)
    #expect(throws: CocoaError.self) { try installer.install() }
    #expect(try files.contentsOfDirectory(atPath: folder.path).isEmpty)
    let custom = Data("custom".utf8)
    for name in ["ui.tsx", "daemon.ts"] {
        let file = folder.appendingPathComponent(name)
        try custom.write(to: file)
        #expect(installer.status == .conflict)
        #expect(throws: CocoaError.self) { try installer.install() }
        #expect(try Data(contentsOf: file) == custom)
        #expect(try files.contentsOfDirectory(atPath: folder.path) == [name])
        try files.removeItem(at: file)
    }
}

@Test func superegoInstallLeavesNeighboringExtensionsAlone() throws {
    let files = FileManager.default
    let home = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: home) }
    let installer = SuperegoExtension(home: home)
    let peer = home.appendingPathComponent("user-extensions/other/daemon.ts")
    try files.createDirectory(at: peer.deletingLastPathComponent(), withIntermediateDirectories: true)
    let custom = Data("custom".utf8)
    try custom.write(to: peer)
    let occupied = home.appendingPathComponent("user-extensions/deskbit")
    try custom.write(to: occupied)
    #expect(installer.status == .conflict)
    #expect(throws: CocoaError.self) { try installer.install() }
    #expect(try Data(contentsOf: occupied) == custom)
    try files.removeItem(at: occupied)
    try installer.install()
    #expect(installer.status == .installed)
    #expect(try Data(contentsOf: peer) == custom)
}

@Test(arguments: [".superego", ".superego/user-extensions", ".superego/user-extensions/deskbit",
                  ".superego/user-extensions/deskbit/daemon.ts"])
func superegoInstallRejectsSymlinks(_ path: String) throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: root) }
    let installer = SuperegoExtension(home: root.appendingPathComponent(".superego"))
    let link = root.appendingPathComponent(path)
    let target = root.appendingPathComponent("elsewhere")
    try files.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
    try files.createSymbolicLink(at: link, withDestinationURL: target)
    #expect(installer.status == .conflict)
    #expect(throws: CocoaError.self) { try installer.install() }
    #expect(!files.fileExists(atPath: target.path))
    if path.hasSuffix("daemon.ts") {
        let source = try #require(Bundle.module.url(forResource: "daemon", withExtension: "ts", subdirectory: "Superego"))
        try files.copyItem(at: source, to: target)
    } else {
        try files.createDirectory(at: target, withIntermediateDirectories: false)
    }
    #expect(installer.status == .conflict)
    #expect(throws: CocoaError.self) { try installer.install() }
    #expect(try files.destinationOfSymbolicLink(atPath: link.path) == target.path)
    if !path.hasSuffix("daemon.ts") {
        #expect(try files.contentsOfDirectory(atPath: target.path).isEmpty)
    }
}
