import Foundation
import Testing
@testable import Deskbit

@Test func piInstallCreatesMissingDirectoriesAndCanRunTwice() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let installer = PiExtension(directory: root.appendingPathComponent("extensions"))
    #expect(installer.status == .missing)
    try installer.install()
    #expect(installer.status == .installed)
    let source = try String(contentsOf: installer.destination, encoding: .utf8)
    #expect(source.contains("agent_settled"))
    try installer.install()
    #expect(try FileManager.default.contentsOfDirectory(atPath: installer.directory.path) == ["deskbit.ts"])
    try FileManager.default.removeItem(at: installer.destination)
    #expect(installer.status == .missing)
}

@Test func piInstallPreservesExistingExtensions() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let installer = PiExtension(directory: directory)
    let files = FileManager.default
    try files.createDirectory(at: directory, withIntermediateDirectories: true)
    for name in ["deskbit.ts", "deskbit.js", "deskbit"] {
        let path = directory.appendingPathComponent(name)
        try Data("custom".utf8).write(to: path)
        #expect(installer.status == .conflict)
        #expect(throws: CocoaError.self) { try installer.install() }
        #expect(try Data(contentsOf: path) == Data("custom".utf8))
        try files.removeItem(at: path)
    }
    try files.createSymbolicLink(atPath: installer.destination.path, withDestinationPath: "missing.ts")
    #expect(installer.status == .conflict)
    #expect(throws: CocoaError.self) { try installer.install() }
    #expect(try files.destinationOfSymbolicLink(atPath: installer.destination.path) == "missing.ts")
}
