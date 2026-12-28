import Darwin
import Foundation
import Testing
@testable import Deskbit

private func writeRecord(_ directory: URL, id: String, pid: pid_t, phase: Phase = .waiting, date: Date = Date()) throws {
    let text = #"{"id":"\#(id)","phase":"\#(phase.rawValue)","timestamp":\#(date.timeIntervalSinceReferenceDate),"pid":\#(pid)}"#
    try Data(text.utf8).write(to: directory.appendingPathComponent(id + ".json"), options: .atomic)
}

@Test func livePiOutlastsLegacyRecordsAndReusedPIDsAreRemoved() throws {
    let files = FileManager.default
    let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let store = Agents(directory: folder)
    defer { try? files.removeItem(at: folder) }
    try store.update("legacy", "waiting")
    let now = Date()
    try writeRecord(folder, id: "pi-current", pid: getpid(), date: now)
    try writeRecord(folder, id: "pi-reused", pid: getpid(), date: Date(timeIntervalSince1970: 1))
    try writeRecord(folder, id: "pi-invalid", pid: 0)
    #expect(Set(store.read(now: now).map(\.id)) == ["legacy", "pi-current"])
    #expect(!files.fileExists(atPath: folder.appendingPathComponent("pi-reused.json").path))
    #expect(store.read(now: now.addingTimeInterval(90000)).map(\.id) == ["pi-current"])
    try writeRecord(folder, id: "pi-future", pid: getpid(), date: now.addingTimeInterval(3600))
    #expect(Set(store.read(now: now).map(\.id)) == ["legacy", "pi-current"])
}

@Test func verifiedSuperegoSessionsOutlastLegacyRecordsButOtherPrefixesCannotClaimAPID() throws {
    let files = FileManager.default
    let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let store = Agents(directory: folder)
    defer { try? files.removeItem(at: folder) }
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    let now = Date()
    let live = Agent(id: "superego-active", phase: .blocked, timestamp: now, pid: getpid())
    try writeRecord(folder, id: live.id, pid: getpid(), phase: .blocked, date: now)
    try writeRecord(folder, id: "superego-reused", pid: getpid(), date: Date(timeIntervalSince1970: 1))
    try writeRecord(folder, id: "superego-invalid", pid: 1)
    for id in ["unrelated", "superegoX", "not-superego-a"] {
        try writeRecord(folder, id: id, pid: getpid())
    }
    #expect(store.read(now: now) == [live])
    #expect(!files.fileExists(atPath: folder.appendingPathComponent("superego-reused.json").path))
    #expect(store.read(now: now.addingTimeInterval(90000)) == [live])
}

@Test func dismissOnlyClearsTheDisplayedFailure() throws {
    let files = FileManager.default
    let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: folder) }
    let store = Agents(directory: folder)
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    let id = "superego-retry"
    let now = Date()
    try writeRecord(folder, id: id, pid: getpid(), phase: .failed, date: now)
    let displayed = try #require(store.read().first)

    for phase in [Phase.running, .blocked, .waiting] {
        try writeRecord(folder, id: id, pid: getpid(), phase: phase, date: now)
        let retry = try #require(store.read().first)
        try store.dismiss(displayed)
        try store.dismiss(retry)
        #expect(store.read() == [retry])
    }
    // Same ID, phase and timestamp, but a different owner.
    try store.update(id, "failed", now: now)
    try store.dismiss(displayed)
    #expect(store.read() == [Agent(id: id, phase: .failed, timestamp: now)])

    try writeRecord(folder, id: id, pid: getpid(), phase: .failed, date: now.addingTimeInterval(0.001))
    let latest = try #require(store.read().first)
    try store.dismiss(displayed)
    #expect(store.read() == [latest])
    try store.dismiss(latest)
    #expect(store.read().isEmpty)
    try store.dismiss(latest)
}

@Test(arguments: ["pi", "superego"])
@MainActor func processExitClearsOnlyItsOwnSessions(prefix: String) async throws {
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
    try writeRecord(folder, id: "pi-active", pid: getpid())
    for id in ["\(prefix)-a", "\(prefix)-b"] {
        try writeRecord(folder, id: id, pid: child.processIdentifier)
    }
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

    try writeRecord(folder, id: "\(prefix)-orphan", pid: child.processIdentifier)
    #expect(Agents(directory: folder).read().map(\.id) == ["pi-active"])
    #expect(!files.fileExists(atPath: folder.appendingPathComponent("\(prefix)-orphan.json").path))
}
