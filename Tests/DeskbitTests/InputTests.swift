import Darwin
import Foundation
import Testing
@testable import Deskbit

@Test func agentInboxRejectsInvalidFilesAndTimestamps() throws {
    let files = FileManager.default
    let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: folder) }
    let store = Agents(directory: folder)
    let now = Date()
    try store.update("actual", "running", now: now)
    try store.update("future", "running", now: now.addingTimeInterval(3600))
    try store.update("expired", "waiting", now: now.addingTimeInterval(-86400))
    try store.update("large", "running", now: now)
    let large = folder.appendingPathComponent("large.json")
    var padded = try Data(contentsOf: large)
    padded.append(Data(repeating: 32, count: 65536))
    try padded.write(to: large)

    let completed = #"{"id":"older","phase":"ready","timestamp":\#(now.timeIntervalSinceReferenceDate)}"#
    try Data(completed.utf8).write(to: folder.appendingPathComponent("older.json"))
    let pipe = folder.appendingPathComponent("waiting.json")
    try #require(mkfifo(pipe.path, 0o600) == 0)
    let link = folder.appendingPathComponent("link.json")
    try store.update("link", "waiting", now: now)
    let target = folder.appendingPathComponent("other")
    try files.moveItem(at: link, to: target)
    try files.createSymbolicLink(at: link, withDestinationURL: target)
    #expect(store.read(now: now).map(\.id) == ["actual"])
}

@Test func dismissalSkipsAReplacedLinkButExplicitClearStillUnlinksIt() throws {
    let files = FileManager.default
    let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: folder) }
    let store = Agents(directory: folder)
    try store.update("a", "failed")
    let failure = try #require(store.read().first)
    let report = folder.appendingPathComponent("a.json")
    let target = folder.appendingPathComponent("other")
    try files.moveItem(at: report, to: target)
    try files.createSymbolicLink(at: report, withDestinationURL: target)
    try store.dismiss(failure)
    #expect(files.fileExists(atPath: report.path))
    try store.update("a", "clear")
    #expect(!files.fileExists(atPath: report.path))
    #expect(files.fileExists(atPath: target.path))
}

@Test func clearingAnAgentNeverDeletesADirectory() throws {
    let files = FileManager.default
    let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: folder) }
    let store = Agents(directory: folder)
    let directory = folder.appendingPathComponent("a.json")
    try files.createDirectory(at: directory, withIntermediateDirectories: true)
    let marker = directory.appendingPathComponent("keep")
    try Data([1]).write(to: marker)
    #expect(throws: POSIXError.self) { try store.update("a", "clear") }
    #expect(files.fileExists(atPath: marker.path))
    try store.update("missing", "clear")
}

private func command(_ script: String) -> Process {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", script]
    return p
}

@Test func onlyCodexBarCanReturnPartialResults() {
    let script = #"printf '{"events":[]}'; exit 1"#
    #expect(CommandOutput.read(command(script)).isEmpty)
    #expect(CommandOutput.read(command(script), allowPartial: true) == Data(#"{"events":[]}"#.utf8))
    #expect(CommandOutput.read(command("printf ok")) == Data("ok".utf8))
}

@Test func deadlineCoversAnInheritedOutputPipe() {
    let start = ContinuousClock.now
    let data = CommandOutput.read(command("sleep 3 & printf incomplete; exit 0"), timeout: 0.25)
    #expect(data.isEmpty)
    #expect(start.duration(to: .now) < .seconds(2))
}

@Test func commandReadsMoreThanOnePipeBuffer() {
    let data = CommandOutput.read(command("/bin/dd if=/dev/zero bs=65536 count=4"))
    #expect(data == Data(repeating: 0, count: 262144))
}
