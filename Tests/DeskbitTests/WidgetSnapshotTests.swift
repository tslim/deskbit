import Foundation
import Testing
@testable import Deskbit

@Test func widgetSnapshotContainsOnlyDisplayData() throws {
    let now = Date(timeIntervalSinceReferenceDate: 800000000)
    let start = now.addingTimeInterval(60)
    let agents = [Phase.running, .running, .waiting, .blocked, .failed].map {
        Agent(id: "private-id", phase: $0, timestamp: now, pid: 12345)
    }
    let meeting = MeetingSlot([Meeting(start: start, title: "private-meeting"),
                               Meeting(start: start, title: "other-meeting")], at: now)
    let dashboard = Dashboard(agents: agents, meeting: meeting)
    let snapshot = WidgetSnapshot(date: now, content: .init(dashboard: dashboard, at: now))
    #expect(snapshot.content.working == 2)
    #expect(snapshot.content.waiting == 1)
    #expect(snapshot.content.blocked == 1)
    #expect(snapshot.content.failed == 1)
    #expect(snapshot.content.meeting?.title == "2 events")
    let encoded = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self)
    #expect(!encoded.contains("private-"))
    #expect(!encoded.contains("pid"))
    #expect(WidgetSnapshot.Content(dashboard: Dashboard(), at: now).isEmpty)
}

@Test func widgetKeepsBlockedSessionsSeparateAndDefaultsLegacyCountsToZero() throws {
    let legacy = Data(#"{"date":0,"content":{"working":2,"waiting":1,"failed":3,"providers":[]}}"#.utf8)
    let previous = try JSONDecoder().decode(WidgetSnapshot.self, from: legacy)
    #expect(previous.content == .init(working: 2, waiting: 1, blocked: 0, failed: 3))

    let now = Date()
    let snapshot = WidgetSnapshot(date: now, content: .init(blocked: 2))
    let saved = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(snapshot))
    #expect(!saved.visible(at: now).isEmpty)
    #expect(saved.visible(at: now).blocked == 2)
    #expect(saved.visible(at: now, clockOnly: true).isEmpty)
    #expect(saved.visible(at: now.addingTimeInterval(WidgetSnapshot.lifetime)).isEmpty)
    #expect(saved.needsUpdate(.init(waiting: 2), at: now))
}

@Test func widgetHidesTomorrowFromAnOlderSnapshot() {
    let midnight = Calendar.current.startOfDay(for: Date())
    let now = midnight.addingTimeInterval(-60)
    let meeting = MeetingSlot(title: "Tomorrow", start: midnight.addingTimeInterval(60))
    let snapshot = WidgetSnapshot(date: now, content: .init(working: 1, meeting: meeting))
    #expect(snapshot.visible(at: now).meeting == nil)
    #expect(snapshot.visible(at: now).working == 1)
    #expect(snapshot.visible(at: midnight).meeting == meeting)
}

@Test func widgetDropsStartedMeetingsResetQuotasAndStaleSessions() {
    let now = Calendar.current.startOfDay(for: Date())
    let expired = Provider(id: "codex", percent: 50, reset: now)
    let live = Provider(id: "claude", percent: 20, reset: now.addingTimeInterval(65))
    let meeting = MeetingSlot([Meeting(start: now.addingTimeInterval(30), title: "Team sync")], at: now)
    let dashboard = Dashboard(providers: [expired, live], agents: [Agent(id: "a", phase: .waiting, timestamp: now)],
                              meeting: meeting)
    let snapshot = WidgetSnapshot(date: now, content: .init(dashboard: dashboard, at: now))
    #expect(snapshot.content.providers == [live])
    #expect(snapshot.visible(at: now).meeting?.title == "Team sync")
    #expect(snapshot.visible(at: now.addingTimeInterval(30)).meeting == nil)
    #expect(snapshot.visible(at: now.addingTimeInterval(65)).providers.isEmpty)
    #expect(snapshot.visible(at: now.addingTimeInterval(899)).waiting == 1)
    #expect(snapshot.visible(at: now.addingTimeInterval(900)).isEmpty)
    #expect(snapshot.visible(at: now.addingTimeInterval(-120)).isEmpty)
}

@Test func widgetMeetingAdvancesWithoutAnotherCalendarFetch() throws {
    let now = Calendar.current.startOfDay(for: Date())
    let start = now.addingTimeInterval(180)
    let end = start.addingTimeInterval(300)
    let event = Meeting(start: start, title: "Review", end: end)
    let board = Dashboard(meeting: MeetingSlot([event], at: now))
    let snapshot = WidgetSnapshot(date: now, content: .init(dashboard: board, at: now))
    let saved = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(snapshot))
    #expect(saved.visible(at: now).meeting?.timeLabel(at: now) == "in 3m")
    #expect(saved.visible(at: start).meeting?.timeLabel(at: start) == "5m left")
    #expect(saved.visible(at: end).isEmpty)
    #expect(WidgetSnapshot.Content(dashboard: board, at: start).meeting?.end == end)
    #expect(WidgetSnapshot.Content(dashboard: board, at: end).isEmpty)
}

@Test func widgetKeepsFixedBackgroundWithoutKeepingStaleData() throws {
    let now = Date()
    let board = Dashboard(agents: [Agent(id: "a", phase: .waiting, timestamp: now)], background: .sunset, landscape: .tanjungAru)
    let snapshot = WidgetSnapshot(date: now, content: .init(dashboard: board, at: now))
    let saved = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(snapshot))
    #expect(saved.visible(at: now).background == .sunset)
    let clock = WidgetSnapshot.Content(background: .sunset, landscape: .tanjungAru)
    #expect(saved.visible(at: now, clockOnly: true) == clock)
    #expect(saved.visible(at: now.addingTimeInterval(900)) == clock)
    #expect(clock.isEmpty)
    let pinned = WidgetSnapshot(date: now, content: clock)
    #expect(pinned.needsUpdate(.init(background: .sunset, landscape: .kundasang), at: now))
    #expect(pinned.needsUpdate(.init(), at: now))
    #expect(!pinned.needsUpdate(clock, at: now.addingTimeInterval(3600)))
    let legacy = Data(#"{"date":0,"content":{"working":0,"waiting":0,"failed":0,"providers":[]}}"#.utf8)
    #expect(try JSONDecoder().decode(WidgetSnapshot.self, from: legacy).content.background == nil)
}

@Test func widgetRefreshesOnlyOnChangeOrBeforeExpiry() {
    let now = Date()
    let snapshot = WidgetSnapshot(date: now, content: .init(working: 1))
    #expect(!snapshot.needsUpdate(snapshot.content, at: now.addingTimeInterval(599)))
    #expect(snapshot.needsUpdate(snapshot.content, at: now.addingTimeInterval(600)))
    #expect(snapshot.needsUpdate(.init(waiting: 1), at: now))
    #expect(snapshot.needsUpdate(.init(), at: now))
    #expect(snapshot.needsUpdate(snapshot.content, at: now.addingTimeInterval(-1)))
    #expect(!WidgetSnapshot(date: now, content: .init()).needsUpdate(.init(), at: now.addingTimeInterval(3600)))
}

@Test func widgetReadsAtomicReplacementsAndFallsBackOnBadData() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let file = folder.appendingPathComponent("snapshot.json")
    defer { try? FileManager.default.removeItem(at: folder) }
    #expect(WidgetSnapshot.read(from: file) == nil)
    let now = Date(timeIntervalSinceReferenceDate: 800000000)
    for content in [WidgetSnapshot.Content(working: 2), .init()] {
        let snapshot = WidgetSnapshot(date: now, content: content)
        try snapshot.write(to: file)
        #expect(WidgetSnapshot.read(from: file) == snapshot)
    }
    let attributes = try FileManager.default.attributesOfItem(atPath: folder.path)
    #expect(attributes[.posixPermissions] as? Int == 0o700)
    try Data("{".utf8).write(to: file)
    #expect(WidgetSnapshot.read(from: file) == nil)
}
