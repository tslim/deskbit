import AppKit
import Testing
@testable import Deskbit

private let now = Readings.date("2026-12-16T08:30:00Z")!
private let hour = #"{"windowMinutes":300,"usedPercent":92}"#
private let week = #"{"windowMinutes":10080,"usedPercent":8.2}"#
private let timestamp = "2026-12-16T08:29:00.000Z"
private func row(_ id: String, _ primary: String, _ secondary: String = "null", at: String = timestamp) -> String {
    """
    {"provider":"\(id)","usage":{"updatedAt":"\(at)","primary":\(primary),"secondary":\(secondary)}}
    """
}
private func read(_ rows: [String], costs: String = "[]") -> [Provider] {
    let json = "[" + rows.joined(separator: ",") + "]"
    return Readings.providers(usage: Data(json.utf8), costs: Data(costs.utf8), now: now)
}

@Test func skipsUnavailableOrStaleProviders() {
    let result = read([row("codex", hour, week), #"{"provider":"claude","error":{"message":"unavailable"}}"#])
    #expect(result == [Provider(id: "codex", percent: 8, cost: nil, reset: nil)])
    #expect(read([row("claude", hour), row("codex", week, at: "2026-12-15T00:00:00Z")]).isEmpty)
    #expect(read([row("claude", #"{"windowMinutes":10080,"usedPercent":101}"#)]).isEmpty)
    #expect(read([row("codex", #"{"windowMinutes":10080,"usedPercent":99,"resetsAt":"2026-12-10T12:00:00Z"}"#)]).isEmpty)
}

@Test func matchesCostsByProviderAndLocalDate() {
    let result = read([row("claude", week), row("codex", hour, week)], costs: """
    [{"provider":"claude","daily":[{"date":"\(Readings.day(now))","totalCost":0}]},
     {"provider":"codex","daily":[{"date":"2020-01-01","totalCost":1.2}]}]
    """)
    #expect(result.map(\.id) == ["codex", "claude"])
    #expect(result.map(\.cost) == [nil, 0])
}

@Test func calendarUsesTheSavedAccountAndDefaultsToPrimary() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set("person@example.com", forKey: "calendarID")
    let legacy = CalendarSettings(defaults: defaults)
    #expect(legacy.arguments == nil)
    #expect(legacy.suggestedAccount == "person@example.com")

    CalendarSettings(account: " person@example.com ", id: " ").save(to: defaults)
    let saved = CalendarSettings(defaults: defaults)
    let args = try #require(saved.arguments)
    #expect(args.starts(with: ["calendar", "events", "primary"]))
    #expect(args.contains("--account=person@example.com"))
    #expect(args.contains("--readonly") && args.contains("--no-input"))

    CalendarSettings(account: "other@example.com", id: "shared@example.com").save(to: defaults)
    let changed = try #require(CalendarSettings(defaults: defaults).arguments)
    #expect(changed.contains("--account=other@example.com"))
    #expect(changed.contains("shared@example.com"))
    #expect(!changed.contains("--account=person@example.com"))
    CalendarSettings(account: "", id: "shared@example.com").save(to: defaults)
    #expect(CalendarSettings(defaults: defaults).arguments == nil)
}

@Test func invalidCalendarInputsCannotSelectAnotherAccount() {
    for account in ["auto", "--client=test", "x@y.com,z@y.com", " "] {
        #expect(CalendarSettings(account: account, id: "primary").arguments == nil)
    }
    for id in ["--all", "first,second"] {
        #expect(CalendarSettings(account: "person@example.com", id: id).arguments == nil)
    }
}

@Test func calendarSkipsAllDayCancelledPastAndDeclinedEvents() {
    let input = """
    {"events":[
     {"start":{"date":"2026-12-17"}},
     {"start":{"dateTime":"2026-12-16T08:00:00Z"}},
     {"start":{"dateTime":"2026-12-16T08:40:00Z"},"status":"cancelled"},
     {"start":{"dateTime":"2026-12-16T08:45:00Z"},"attendees":[{"self":true,"responseStatus":"declined"}]},
     {"start":{"dateTime":"2026-12-16T11:00:00Z"},"summary":"Later"},
     {"start":{"dateTime":"2026-12-16T17:00:00+08:00"},"summary":"Next"}]}
    """
    let events = Readings.meetings(Data(input.utf8), now: now)
    #expect(events?.map(\.title) == ["Next", "Later"])
    #expect(Readings.meetings(Data(), now: now) == nil)
}

@Test func agentsHaveOneStateAndCanBeCleared() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let agents = Agents(directory: folder)
    defer { try? FileManager.default.removeItem(at: folder) }
    try agents.update("a", "running")
    try agents.update("b", "waiting")
    let panel = Dashboard(agents: agents.read())
    #expect(panel.agents.count == 2)
    #expect(panel.attention == 1)
    try agents.update("a", "ready")
    #expect(agents.read().map(\.phase) == [.waiting])
    #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("a.json").path))
    try agents.update("a", "failed")
    #expect(Dashboard(agents: agents.read()).attention == 2)
    try agents.update("a", "clear")
    #expect(agents.read().map(\.phase) == [.waiting])
    #expect(throws: Agents.Fault.invalidEvent) { try agents.update("../b", "clear") }
    #expect(throws: Agents.Fault.invalidEvent) { try agents.update("c", "idle") }
}

@Test func nativeClockCommandAndEnvelope() {
    let command = Packets.clock(848)
    #expect(command == [1] + Array(#"{"ClockId":848,"Command":"Channel/SetClockSelectId"}"#.utf8))
    let frame = Packets.envelope(command, number: 1)
    #expect(Array(frame.prefix(11)) == [0xfe,0xef,0xaa,0x55,60,0,1,1,0,0,0])
    let sum = frame.dropFirst(4).dropLast(2).reduce(0) { $0 + Int($1) }
    #expect(Array(frame.suffix(2)) == [UInt8(sum & 255), UInt8(sum >> 8)])
}

@Test @MainActor func previewClockAdvancesWithoutChangingDeviceImage() throws {
    let dashboard = Dashboard()
    func pixels(_ date: Date? = nil) throws -> Data {
        let image = dashboard.render(previewTime: date)
        return try #require(image.representation(using: .png, properties: [:]))
    }
    let device = try pixels()
    let current = try pixels(now)
    let sameMinute = try pixels(now.addingTimeInterval(30))
    let nextMinute = try pixels(now.addingTimeInterval(60))
    #expect(device != current)
    #expect(current == sameMinute)
    #expect(current != nextMinute)
    let after = try pixels()
    #expect(after == device)
}

@Test @MainActor func previewDateChangesInTopRight() throws {
    let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: now))
    let todayImage = try #require(Dashboard().render(previewTime: now).cgImage)
    let nextImage = try #require(Dashboard().render(previewTime: tomorrow).cgImage)
    func crop(_ image: CGImage, _ area: CGRect) throws -> Data {
        let part = try #require(image.cropping(to: area))
        return try #require(NSBitmapImageRep(cgImage: part).representation(using: .png, properties: [:]))
    }
    let clock = CGRect(x: 0, y: 0, width: 90, height: 30)
    let month = CGRect(x: 122, y: 6, width: 18, height: 7)
    let day = CGRect(x: 143, y: 6, width: 11, height: 7)
    #expect(try crop(todayImage, clock) == crop(nextImage, clock))
    #expect(try crop(todayImage, month) == crop(nextImage, month))
    #expect(try crop(todayImage, day) != crop(nextImage, day))
}

@Test func meetingTimesUseTheLocal24HourClock() throws {
    let calendar = Calendar(identifier: .gregorian)
    for (hour, minute, expected) in [(0, 0, "00:00"), (9, 5, "09:05"), (12, 0, "12:00"), (18, 30, "18:30")] {
        let parts = DateComponents(year: 2026, month: 12, day: 16, hour: hour, minute: minute)
        let start = try #require(calendar.date(from: parts))
        let slot = try #require(MeetingSlot([Meeting(start: start, title: "Sync")], after: start.addingTimeInterval(-1)))
        #expect(slot.startTime == expected)
    }
}

@Test func onlyMeetingsAtTheNextStartTimeAreCounted() throws {
    let first = now.addingTimeInterval(300)
    let events = [
        Meeting(start: now.addingTimeInterval(600), title: "Later"),
        Meeting(start: first, title: "Design"),
        Meeting(start: now, title: "Already started"),
        Meeting(start: first, title: "Team sync")
    ]
    let slot = try #require(MeetingSlot(events, after: now))
    #expect(slot.label == "2 events")
    #expect(slot.titles == ["Design", "Team sync"])
    #expect(MeetingSlot(events, after: first)?.label == "Later")
    #expect(MeetingSlot([], after: now) == nil)
}

@Test @MainActor func meetingTitleTruncatesWithoutCoveringTime() throws {
    func row(_ title: String, _ area: CGRect) throws -> Data {
        let slot = MeetingSlot([Meeting(start: now, title: title)], after: now.addingTimeInterval(-1))
        let dashboard = Dashboard(meeting: slot)
        let crop = try #require(dashboard.render().cgImage?.cropping(to: area))
        return try #require(NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:]))
    }
    let label = CGRect(x: 8, y: 108, width: 80, height: 20)
    let time = CGRect(x: 118, y: 108, width: 35, height: 20)
    let long = "Weekly engineering and operations review"
    #expect(try row("Team sync", label) != row("Design", label))
    #expect(try row(long, label) == row(long + " tomorrow", label))
    #expect(try row(long, time) == row("Sync", time))
}

@Test @MainActor func sparseDashboardFillsFromTheBottom() throws {
    let codex = Provider(id: "codex", percent: 40, cost: 1.2, reset: nil)
    let claude = Provider(id: "claude", percent: 55, cost: nil, reset: nil)
    let event = MeetingSlot([Meeting(start: now, title: "Sync")], after: now.addingTimeInterval(-1))
    let agent = Agent(id: "test", phase: .running, timestamp: now)
    func strip(_ panel: Dashboard, _ center: Int) throws -> Data {
        let area = CGRect(x: 0, y: center - 8, width: 160, height: 17)
        let crop = try #require(panel.render(previewTime: now).cgImage?.cropping(to: area))
        return try #require(NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:]))
    }
    let single = try strip(Dashboard(providers: [codex]), 117)
    #expect(try strip(Dashboard(), 117) != single)
    #expect(try strip(Dashboard(providers: [claude, codex]), 117) == single)
    #expect(try strip(Dashboard(providers: [codex], meeting: event), 96) == single)
    #expect(try strip(Dashboard(agents: [agent]), 117) != strip(Dashboard(), 117))
}

@Test @MainActor func agentIconsStayDistinctAndAlignedInMixedStates() throws {
    func icon(_ phases: [Phase], x: Int) throws -> Data {
        let agents = phases.map { Agent(id: $0.rawValue, phase: $0, timestamp: now) }
        let area = CGRect(x: x, y: 110, width: 15, height: 15)
        let crop = try #require(Dashboard(agents: agents).render().cgImage?.cropping(to: area))
        return try #require(NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:]))
    }
    let blank = try icon([], x: 8)
    let icons = try Phase.allCases.map { try icon([$0], x: 8) }
    #expect(!icons.contains(blank))
    #expect(Set(icons).count == Phase.allCases.count)
    for (i, expected) in icons.enumerated() {
        #expect(try icon(Phase.allCases, x: 8 + (148 / Phase.allCases.count)*i) == expected)
    }
}

@Test @MainActor func dashboardTransfer() throws {
    let panel = Dashboard(providers: read([row("codex",week), row("claude",week)]))
    let bitmap = panel.render()
    #expect(bitmap.pixelsWide == 160 && bitmap.pixelsHigh == 128)
    let image = try #require(panel.lossless())
    let packets = Packets.image(image)
    let content = packets.dropFirst().flatMap { $0.dropFirst(8) }
    #expect(Array(content.prefix(7)) == [0x23,1,0,150,8,10,0])
    #expect(Data(content.dropFirst(11)) == image)
    #expect(packets.allSatisfy { $0.count <= 264 })
}
