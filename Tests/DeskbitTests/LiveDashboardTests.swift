import AppKit
import Testing
@testable import Deskbit

@Test @MainActor func liveFramesFollowTheMinuteAndSkipMissedMinutes() throws {
    let live = LiveDashboard()
    let dashboard = Dashboard()
    let first = try #require(Readings.date("2026-12-16T15:59:59Z"))
    let next = first.addingTimeInterval(1)
    let frame = try #require(live.frame(dashboard, at: first))
    #expect(frame.primary == Lossless.rgb(dashboard.render(previewTime: first)))
    #expect(live.frame(dashboard, at: first) == nil)
    let midnight = try #require(live.frame(dashboard, at: next))
    #expect(midnight != frame)
    #expect(midnight.primary == Lossless.rgb(dashboard.render(previewTime: next)))
    #expect(live.frame(dashboard, at: next.addingTimeInterval(59)) == nil)

    let wake = next.addingTimeInterval(3600)
    let updated = Dashboard(providers: [Provider(id: "codex", percent: 50, reset: nil)])
    let latest = try #require(live.frame(updated, at: wake))
    #expect(latest.primary == Lossless.rgb(updated.render(previewTime: wake)))
    #expect(latest.primary != Lossless.rgb(dashboard.render(previewTime: wake)))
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

@Test @MainActor func liveAgentBurstUsesTheFirstDeadlineAndLatestCounts() throws {
    let live = LiveDashboard()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let start = ContinuousClock.now
    let deadline = start + .milliseconds(750)
    var dashboard = Dashboard()
    #expect(live.frame(dashboard, at: now, instant: start) != nil)
    for (index, phase) in Phase.allCases.enumerated() {
        dashboard.agents = [Agent(id: "first", phase: phase, timestamp: now)]
        #expect(live.frame(dashboard, at: now, instant: start + .milliseconds(index * 200)) == nil)
        #expect(live.recheckAt == deadline)
    }
    #expect(live.frame(Dashboard(), at: now, instant: start + .milliseconds(650)) == nil)
    #expect(live.recheckAt == nil)
    dashboard.agents.append(Agent(id: "other", phase: .running, timestamp: now))
    #expect(live.frame(dashboard, at: now, instant: deadline - .milliseconds(1)) == nil)
    #expect(live.recheckAt == deadline)
    let frame = try #require(live.frame(dashboard, at: now, instant: deadline))
    #expect(frame.primary == Lossless.rgb(dashboard.render(previewTime: now)))
    #expect(live.recheckAt == nil)

    dashboard.agents[1] = Agent(id: "renamed", phase: .running, timestamp: now.addingTimeInterval(1))
    dashboard.agents.reverse()
    #expect(live.frame(dashboard, at: now, instant: deadline) == nil)
    #expect(live.recheckAt == nil)
}

@Test @MainActor func revertedCountsAndUnchangedTicksNeedNoRecheck() {
    let live = LiveDashboard()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let start = ContinuousClock.now
    let board = Dashboard(agents: [Agent(id: "work", phase: .running, timestamp: now)])
    #expect(live.frame(board, at: now, instant: start) != nil)
    live.acknowledged(at: start)
    #expect(live.frame(board, at: now, instant: start) == nil)
    #expect(live.recheckAt == nil)
    #expect(live.frame(Dashboard(), at: now, instant: start + .milliseconds(500)) == nil)
    #expect(live.recheckAt == start + .milliseconds(1250))
    #expect(live.frame(board, at: now, instant: start + .milliseconds(800)) == nil)
    #expect(live.recheckAt == nil)
    #expect(live.frame(board, at: now, instant: start + .seconds(2)) == nil)
    #expect(live.recheckAt == nil)
    #expect(live.frame(Dashboard(), at: now, instant: start + .seconds(3)) == nil)
    #expect(live.recheckAt == start + .milliseconds(3750))
    #expect(live.frame(Dashboard(), at: now, instant: start + .milliseconds(3750)) != nil)
}

@Test(arguments: [false, true]) @MainActor
func changesDuringUploadWaitOneSecondFromTheFinalAck(animated: Bool) throws {
    let live = LiveDashboard()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let start = ContinuousClock.now
    let ack = start + .milliseconds(2170)
    let ready = ack + .seconds(1)
    let first = try #require(live.frame(Dashboard(), at: now, animated: animated, instant: start))
    #expect(live.beginUpload(first)?.codec == (animated ? .zstd : .lzo))
    live.observeAgents([.running: 1], at: start + .milliseconds(200))
    live.acknowledged(at: ack)
    var board = Dashboard(agents: [Agent(id: "work", phase: .blocked, timestamp: now)])
    #expect(live.frame(board, at: now, animated: animated, instant: ack + .milliseconds(400)) == nil)
    #expect(live.recheckAt == ready)
    board.agents = [Agent(id: "work", phase: .waiting, timestamp: now)]
    #expect(live.frame(board, at: now, animated: animated, instant: ready - .milliseconds(1)) == nil)
    #expect(live.recheckAt == ready)
    let frame = try #require(live.frame(board, at: now, animated: animated, instant: ready))
    #expect(frame.primary == Lossless.rgb(board.render(previewTime: now)))
    #expect(live.recheckAt == nil)
}

@Test @MainActor func liveClockAndManualChangesOnlyWaitForTransferRest() {
    let live = LiveDashboard()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let start = ContinuousClock.now
    let next = now.addingTimeInterval(60)
    let board = Dashboard(agents: [Agent(id: "work", phase: .running, timestamp: now)])
    #expect(live.frame(Dashboard(), at: now, instant: start) != nil)
    #expect(live.frame(board, at: now, instant: start) == nil)
    #expect(live.frame(board, at: next, instant: start) != nil)
    #expect(live.recheckAt == nil)
    #expect(live.frame(Dashboard(), at: next, clockOnly: true, instant: start) != nil)
    #expect(live.frame(board, at: next, instant: start) != nil)
    live.acknowledged(at: start)
    let beach = Dashboard(landscape: .tanjungAru)
    #expect(live.frame(beach, at: next, instant: start + .milliseconds(900)) == nil)
    #expect(live.recheckAt == start + .seconds(1))
    #expect(live.frame(beach, at: next, instant: start + .seconds(1)) != nil)
}

@Test @MainActor func liveReconnectClearsBothPendingDeadlines() throws {
    let live = LiveDashboard()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let start = ContinuousClock.now
    let board = Dashboard(agents: [Agent(id: "work", phase: .running, timestamp: now)])
    let first = try #require(live.frame(board, at: now, instant: start))
    live.acknowledged(at: start)
    #expect(live.frame(Dashboard(), at: now, instant: start) == nil)
    #expect(live.recheckAt == start + .seconds(1))
    live.disconnected(at: now)
    #expect(live.recheckAt == nil)
    #expect(live.frame(board, at: now, instant: start) == first)
    #expect(live.frame(Dashboard(), at: now, instant: start) == nil)
    #expect(live.recheckAt == start + .milliseconds(750))
}

@Test @MainActor func liveHidesExpiredQuotaEvenWithinTheSameMinute() throws {
    let session = LiveDashboard()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let reset = now.addingTimeInterval(30)
    let board = Dashboard(providers: [Provider(id: "codex", percent: 95, reset: reset)])
    let before = try #require(session.frame(board, at: now))
    let after = try #require(session.frame(board, at: reset))
    #expect(before != after)
    #expect(after.primary == Lossless.rgb(Dashboard().render(previewTime: reset)))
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
    #expect(finished.primary == Lossless.rgb(Dashboard().render(previewTime: end)))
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
