import Foundation
import Testing
@testable import Deskbit

@Test func cursorInstallCreatesHookAndConfigAndCanRunTwice() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: root) }
    let home = root.appendingPathComponent(".cursor")
    let installer = CursorExtension(home: home)

    #expect(installer.status == .missing)
    try installer.install()
    #expect(installer.status == .installed)
    #expect(files.isExecutableFile(atPath: installer.destination.path))

    let configData = try Data(contentsOf: installer.hooksConfig)
    let config = try #require(try JSONSerialization.jsonObject(with: configData) as? [String: Any])
    #expect(config["version"] as? Int == 1)
    let hooks = try #require(config["hooks"] as? [String: [[String: Any]]])
    for event in CursorExtension.hookEvents {
        let entries = try #require(hooks[event])
        #expect(entries.count == 1)
        #expect(entries[0]["command"] as? String == CursorExtension.hookCommand)
    }

    // Running install() a second time is a no-op and does not duplicate hook entries.
    try installer.install()
    #expect(installer.status == .installed)
    let secondData = try Data(contentsOf: installer.hooksConfig)
    let secondConfig = try #require(try JSONSerialization.jsonObject(with: secondData) as? [String: Any])
    let secondHooks = try #require(secondConfig["hooks"] as? [String: [[String: Any]]])
    for event in CursorExtension.hookEvents {
        #expect(secondHooks[event]?.count == 1)
    }
}

@Test func cursorInstallPreservesUnrelatedHooks() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: root) }
    let home = root.appendingPathComponent(".cursor")
    try files.createDirectory(at: home, withIntermediateDirectories: true)

    let existing: [String: Any] = [
        "version": 1,
        "hooks": [
            "stop": [["command": "./hooks/other.sh"]],
            "afterFileEdit": [["command": "./hooks/format.sh"]],
        ],
    ]
    let existingData = try JSONSerialization.data(withJSONObject: existing)
    try existingData.write(to: home.appendingPathComponent("hooks.json"))

    let installer = CursorExtension(home: home)
    #expect(installer.status == .missing)
    try installer.install()
    #expect(installer.status == .installed)

    let mergedData = try Data(contentsOf: installer.hooksConfig)
    let merged = try #require(try JSONSerialization.jsonObject(with: mergedData) as? [String: Any])
    let hooks = try #require(merged["hooks"] as? [String: [[String: Any]]])
    #expect(hooks["afterFileEdit"]?.first?["command"] as? String == "./hooks/format.sh")
    let stopCommands = (hooks["stop"] ?? []).compactMap { $0["command"] as? String }
    #expect(stopCommands == ["./hooks/other.sh", CursorExtension.hookCommand])
}

@Test func cursorInstallDetectsConflicts() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: root) }
    let home = root.appendingPathComponent(".cursor")
    let installer = CursorExtension(home: home)
    try files.createDirectory(at: installer.hooksDirectory, withIntermediateDirectories: true)

    // Custom hook script conflict
    try Data("custom".utf8).write(to: installer.destination)
    #expect(installer.status == .conflict)
    #expect(throws: CocoaError.self) { try installer.install() }
    #expect(try Data(contentsOf: installer.destination) == Data("custom".utf8))
    try files.removeItem(at: installer.destination)

    // Invalid hooks.json conflict
    try Data("{ not json".utf8).write(to: installer.hooksConfig)
    #expect(installer.status == .conflict)
    #expect(throws: CocoaError.self) { try installer.install() }
    #expect(try Data(contentsOf: installer.hooksConfig) == Data("{ not json".utf8))
}

@Test func cursorHookScriptPublishesAndClearsAgentStatus() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: root) }
    let home = root.appendingPathComponent(".cursor")
    let agentsDir = root.appendingPathComponent("Agents")
    let installer = CursorExtension(home: home)
    try installer.install()

    let agents = Agents(directory: agentsDir)

    func runHook(_ payload: [String: Any]) throws {
        let process = Process()
        process.executableURL = installer.destination
        var env = ProcessInfo.processInfo.environment
        env["DESKBIT_AGENTS_DIR"] = agentsDir.path
        process.environment = env

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        try process.run()
        let input = try JSONSerialization.data(withJSONObject: payload)
        stdinPipe.fileHandleForWriting.write(input)
        stdinPipe.fileHandleForWriting.closeFile()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        let out = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        #expect(String(data: out, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) == "{}")
    }

    try runHook(["hook_event_name": "beforeSubmitPrompt", "conversation_id": "chat-123"])
    var reported = agents.read()
    #expect(reported.count == 1)
    #expect(reported[0].id.hasPrefix("cursor-"))
    #expect(reported[0].phase == .running)

    try runHook(["hook_event_name": "stop", "conversation_id": "chat-123", "status": "completed"])
    #expect(agents.read().isEmpty)

    try runHook(["hook_event_name": "stop", "conversation_id": "chat-123", "status": "error"])
    reported = agents.read()
    #expect(reported.count == 1)
    #expect(reported[0].phase == .failed)

    try runHook(["hook_event_name": "stop", "conversation_id": "chat-123", "status": "aborted"])
    #expect(agents.read().isEmpty)

    try runHook(["hook_event_name": "preToolUse", "conversation_id": "chat-123"])
    #expect(agents.read().first?.phase == .running)

    // Subagents are tracked individually alongside the parent conversation.
    try runHook(["hook_event_name": "subagentStart", "conversation_id": "chat-123", "subagent_id": "sub-1"])
    try runHook(["hook_event_name": "subagentStart", "conversation_id": "chat-123", "subagent_id": "sub-2"])
    reported = agents.read()
    #expect(reported.count == 3)
    #expect(reported.allSatisfy { $0.phase == .running })

    try runHook(["hook_event_name": "subagentStop", "conversation_id": "chat-123", "subagent_id": "sub-1"])
    reported = agents.read()
    #expect(reported.count == 2)
    #expect(reported.allSatisfy { $0.phase == .running })

    // Stopping the parent conversation clears both the parent and any lingering subagents.
    try runHook(["hook_event_name": "stop", "conversation_id": "chat-123", "status": "completed"])
    #expect(agents.read().isEmpty)

    try runHook(["hook_event_name": "sessionEnd", "conversation_id": "chat-123"])
    #expect(agents.read().isEmpty)

    // A subagent's own preToolUse conversation must not leak as a top-level
    // record when the subagent finishes; the parent keeps running.
    try runHook(["hook_event_name": "beforeSubmitPrompt", "conversation_id": "chat-456"])
    try runHook(["hook_event_name": "subagentStart", "conversation_id": "chat-456", "subagent_id": "sub-9"])
    try runHook(["hook_event_name": "preToolUse", "conversation_id": "sub-chat-9"])
    #expect(agents.read().count == 3)
    try runHook(["hook_event_name": "subagentStop", "conversation_id": "sub-chat-9",
                 "parent_conversation_id": "chat-456", "subagent_id": "sub-9",
                 "agent_transcript_path": "/transcripts/123e4567-e89b-12d3-a456-426614174000.txt"])
    #expect(agents.read().count == 2)
    try runHook(["hook_event_name": "stop", "conversation_id": "chat-456", "status": "completed"])
    #expect(agents.read().isEmpty)
}

@Test func cursorRunningRecordsExpireQuicklyButFailuresPersist() throws {
    let files = FileManager.default
    let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: folder) }
    let agents = Agents(directory: folder)
    let now = Date()
    try agents.update("cursor-stale", "running", now: now.addingTimeInterval(-600))
    try agents.update("cursor-failed", "failed", now: now.addingTimeInterval(-700))
    try agents.update("pi-stale", "running", now: now.addingTimeInterval(-600))
    try agents.update("cursor-recent", "running", now: now.addingTimeInterval(-240))
    try agents.update("cursor-fresh", "running", now: now)
    #expect(agents.read(now: now).map(\.id) == ["cursor-fresh", "cursor-recent", "pi-stale", "cursor-failed"])
}
