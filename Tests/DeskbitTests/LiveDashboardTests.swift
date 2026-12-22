import AppKit
import Testing
@testable import Deskbit

@Test @MainActor func liveFramesFollowTheMinuteAndSkipMissedMinutes() throws {
    let live = LiveDashboard()
    let dashboard = Dashboard()
    let first = try #require(Readings.date("2026-12-16T15:59:59Z"))
    let next = first.addingTimeInterval(1)
    let frame = try #require(live.frame(dashboard, at: first))
    #expect(frame.primary == dashboard.lossless(clock: first))
    #expect(live.frame(dashboard, at: first) == nil)
    let midnight = try #require(live.frame(dashboard, at: next))
    #expect(midnight != frame)
    #expect(midnight.primary == dashboard.lossless(clock: next))
    #expect(live.frame(dashboard, at: next.addingTimeInterval(59)) == nil)

    let wake = next.addingTimeInterval(3600)
    let updated = Dashboard(providers: [Provider(id: "codex", percent: 50, reset: nil)])
    let latest = try #require(live.frame(updated, at: wake))
    #expect(latest.primary == updated.lossless(clock: wake))
    #expect(latest.primary != dashboard.lossless(clock: wake))
    #expect(live.frame(updated, at: wake) == nil)
    #expect(live.frame(updated, at: next) != nil)
}

@Test @MainActor func liveReconnectKeepsTheSameDisplayAndRefreshesImmediately() throws {
    let live = LiveDashboard()
    let display = UUID()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    #expect(live.accepts(display))
    let defaults = try #require(UserDefaults(suiteName: display.uuidString))
    defer { defaults.removePersistentDomain(forName: display.uuidString) }
    #expect(live.remember(display, in: defaults))
    #expect(live.frame(Dashboard(), at: now) != nil)
    live.disconnected(at: now)
    #expect(!live.canRetry(at: now))
    #expect(live.canRetry(at: now.addingTimeInterval(15)))
    #expect(live.accepts(display))
    #expect(!live.accepts(UUID()))
    #expect(live.frame(Dashboard(), at: now.addingTimeInterval(15)) != nil)
}

@Test @MainActor func agentChangesPushWithinTheSameMinuteButMetadataDoesNot() throws {
    let live = LiveDashboard()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var dashboard = Dashboard()
    #expect(live.frame(dashboard, at: now) != nil)
    for phase in Phase.allCases {
        dashboard.agents = [Agent(id: "first", phase: phase, timestamp: now)]
        let frame = try #require(live.frame(dashboard, at: now))
        #expect(frame.primary == dashboard.lossless(clock: now))
        dashboard.agents = [Agent(id: "renamed", phase: phase, timestamp: now.addingTimeInterval(1))]
        #expect(live.frame(dashboard, at: now) == nil)
    }
    dashboard.agents.append(Agent(id: "other", phase: .failed, timestamp: now))
    #expect(live.frame(dashboard, at: now) != nil)
    dashboard.agents.reverse()
    #expect(live.frame(dashboard, at: now) == nil)
    dashboard.agents = []
    #expect(live.frame(dashboard, at: now) != nil)
}

@Test @MainActor func liveHidesExpiredQuotaEvenWithinTheSameMinute() throws {
    let session = LiveDashboard()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let reset = now.addingTimeInterval(30)
    let board = Dashboard(providers: [Provider(id: "codex", percent: 95, reset: reset)])
    let before = try #require(session.frame(board, at: now))
    let after = try #require(session.frame(board, at: reset))
    #expect(before != after)
    #expect(after.primary == Dashboard().lossless(clock: reset))
}

@Test @MainActor func liveUpdatesOnlyVisibleProviderAndMeetingChanges() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let live = LiveDashboard()
    var dashboard = Dashboard()
    #expect(live.frame(dashboard, at: now) != nil)
    dashboard.providers = [Provider(id: "codex", percent: 5, reset: now.addingTimeInterval(7200))]
    #expect(live.frame(dashboard, at: now) != nil)
    dashboard.providers = [Provider(id: "codex", percent: 5, reset: now.addingTimeInterval(7210))]
    #expect(live.frame(dashboard, at: now) == nil)
    dashboard.providers = [Provider(id: "codex", percent: 6, reset: now.addingTimeInterval(7210))]
    #expect(live.frame(dashboard, at: now) != nil)
    let start = now.addingTimeInterval(3600)
    for title in ["Design", "Review"] {
        dashboard.meeting = MeetingSlot([Meeting(start: start, title: title)], at: now)
        #expect(live.frame(dashboard, at: now) != nil)
    }
    dashboard.meeting = nil
    #expect(live.frame(dashboard, at: now) != nil)
}

@Test @MainActor func meetingTransitionsWithinOneClockMinute() throws {
    let now = Calendar.current.startOfDay(for: Date()).addingTimeInterval(36000)
    let start = now.addingTimeInterval(20)
    let end = now.addingTimeInterval(50)
    let live = LiveDashboard()
    let board = Dashboard(meeting: MeetingSlot(title: "Review", start: start, end: end))
    let soon = try #require(live.frame(board, at: now))
    #expect(live.frame(board, at: start.addingTimeInterval(-1)) == nil)
    let active = try #require(live.frame(board, at: start))
    #expect(active != soon)
    #expect(live.frame(board, at: end.addingTimeInterval(-1)) == nil)
    let finished = try #require(live.frame(board, at: end))
    #expect(finished.primary == Dashboard().lossless(clock: end))
}

@Test @MainActor func agentWatcherSeesAtomicUpdatesAndDismissal() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let agents = Agents(directory: folder)
    var readings: [[Phase]] = []
    let watcher = try #require(AgentWatcher(agents: agents) {
        readings.append(agents.read().map(\.phase))
    })
    defer { withExtendedLifetime(watcher) {} }

    for (state, expected) in [("running", [Phase.running]), ("waiting", [.waiting]), ("clear", [])] {
        readings.removeAll()
        try agents.update("test", state)
        let deadline = ContinuousClock.now + .seconds(3)
        while readings.last != expected && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(readings.last == expected)
    }
}

@Test func liveStartupRemembersOnlyTheSelectedMiniToo() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    #expect(LiveDashboard.resume(from: defaults) == nil)
    let display = UUID()
    #expect(LiveDashboard().remember(display, in: defaults))
    let resumed = try #require(LiveDashboard.resume(from: defaults))
    #expect(resumed.target == display)
    #expect(!resumed.remember(UUID(), in: defaults))
    let now = Date()
    resumed.disconnected(at: now)
    #expect(resumed.canRetry(at: now.addingTimeInterval(15)))
    #expect(LiveDashboard.resume(from: defaults)?.target == display)
    LiveDashboard.forget(in: defaults)
    #expect(LiveDashboard.resume(from: defaults) == nil)
}

@Test @MainActor func noBluetoothWithoutSavedDisplay() {
    let link = MiniToo()
    #expect(!link.isLive)
    link.updateLive(Dashboard(), at: Date())
    #expect(!link.busy)
    #expect(!link.isLive)
}
