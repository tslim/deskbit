import Darwin
import Foundation
import Testing
@testable import Deskbit

private func writePi(_ directory: URL, id: String, pid: pid_t, date: Date = Date()) throws {
    let text = #"{"id":"\#(id)","phase":"waiting","timestamp":\#(date.timeIntervalSinceReferenceDate),"pid":\#(pid)}"#
    try Data(text.utf8).write(to: directory.appendingPathComponent(id + ".json"), options: .atomic)
}

@Test func livePiOutlastsLegacyRecordsAndReusedPIDsAreRemoved() throws {
    let files = FileManager.default
    let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let store = Agents(directory: folder)
    defer { try? files.removeItem(at: folder) }
    try store.update("legacy", "waiting")
    let now = Date()
    try writePi(folder, id: "pi-current", pid: getpid(), date: now)
    try writePi(folder, id: "pi-reused", pid: getpid(), date: Date(timeIntervalSince1970: 1))
    try writePi(folder, id: "pi-invalid", pid: 0)
    #expect(Set(store.read(now: now).map(\.id)) == ["legacy", "pi-current"])
    #expect(!files.fileExists(atPath: folder.appendingPathComponent("pi-reused.json").path))
    #expect(store.read(now: now.addingTimeInterval(90000)).map(\.id) == ["pi-current"])
    try writePi(folder, id: "pi-future", pid: getpid(), date: now.addingTimeInterval(3600))
    #expect(Set(store.read(now: now).map(\.id)) == ["legacy", "pi-current"])
}

@Test @MainActor func processExitClearsOnlyItsOwnSessions() async throws {
    let files = FileManager.default
    let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: folder) }
    let store = Agents(directory: folder)
    let child = Process()
    child.executableURL = URL(fileURLWithPath: "/bin/sleep")
    child.arguments = ["30"]
    try child.run()
    defer { if child.isRunning { child.terminate() } }
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    try writePi(folder, id: "pi-active", pid: getpid())
    for id in ["pi-a", "pi-b"] { try writePi(folder, id: id, pid: child.processIdentifier) }
    let initial = store.read()
    try #require(initial.count == 3)
    var remaining: [String] = []
    let watcher = try #require(AgentWatcher(agents: store) {
        remaining = store.read().map(\.id)
    })
    defer { withExtendedLifetime(watcher) {} }
    watcher.track(initial)
    try #require(kill(child.processIdentifier, SIGKILL) == 0)
    child.waitUntilExit()
    let deadline = ContinuousClock.now + .seconds(3)
    while remaining != ["pi-active"] && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(remaining == ["pi-active"])
    #expect(try files.contentsOfDirectory(atPath: folder.path) == ["pi-active.json"])

    try writePi(folder, id: "pi-orphan", pid: child.processIdentifier)
    #expect(Agents(directory: folder).read().map(\.id) == ["pi-active"])
    #expect(!files.fileExists(atPath: folder.appendingPathComponent("pi-orphan.json").path))
}
