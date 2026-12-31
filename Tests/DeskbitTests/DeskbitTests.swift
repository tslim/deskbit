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
private func read(_ rows: [String]) -> [Provider] {
    let json = "[" + rows.joined(separator: ",") + "]"
    return Readings.providers(usage: Data(json.utf8), now: now)
}

@Test func skipsUnavailableOrStaleProviders() {
    let result = read([row("codex", hour, week), #"{"provider":"claude","error":{"message":"unavailable"}}"#])
    #expect(result == [Provider(id: "codex", percent: 8, reset: nil)])
    #expect(read([row("claude", hour), row("codex", week, at: "2026-12-15T00:00:00Z")]).isEmpty)
    #expect(read([row("claude", #"{"windowMinutes":10080,"usedPercent":101}"#)]).isEmpty)
    #expect(read([row("codex", #"{"windowMinutes":10080,"usedPercent":99,"resetsAt":"2026-12-10T12:00:00Z"}"#)]).isEmpty)
}

@Test func failedRefreshKeepsRecentProviderReadings() {
    let cursor = Provider(id: "cursor", percent: 7, reset: now.addingTimeInterval(86400))
    let codex = Provider(id: "codex", percent: 99, reset: now.addingTimeInterval(86400))
    let seen = ["codex": now, "cursor": now]
    let kept = Readings.merging(previous: [codex, cursor], next: [codex], seen: seen, now: now.addingTimeInterval(60))
    #expect(kept.providers == [codex, cursor])
    let expired = Readings.merging(previous: [codex, cursor], next: [codex], seen: seen, now: now.addingTimeInterval(900))
    #expect(expired.providers == [codex])
    let reset = Readings.merging(previous: [cursor], next: [], seen: ["cursor": now],
                                 now: now.addingTimeInterval(86400))
    #expect(reset.providers.isEmpty)
}

@Test @MainActor func usageBarsShareWidthAndExpandWithShorterLabels() throws {
    func widths(_ providers: [Provider]) throws -> [Int] {
        let bitmap = Dashboard(providers: providers).render(previewTime: now)
        let rgb = try #require(Lossless.rgb(bitmap))
        return providers.indices.map { row in
            let y = 117 - 20 * (providers.count - 1 - row)
            func pixel(_ x: Int) -> Data {
                let start = (y * 160 + x) * 3
                return rgb[start..<(start + 3)]
            }
            // Segment dividers are one pixel wide. The unused track is a solid slate.
            let track = Data([0x44, 0x3e, 0x5d])
            let tick = Data([0x18, 0x19, 0x34])
            let fill = pixel(29)
            var end = 29
            while end < 154 {
                let sample = pixel(end)
                if sample != fill && sample != track && sample != tick { break }
                end += 1
            }
            #expect(end > 29)
            return end - 29
        }
    }
    let short = Provider(id: "codex", percent: 8, reset: now.addingTimeInterval(45 * 60))
    let widePercent = Provider(id: "claude", percent: 100, reset: nil)
    let long = Provider(id: "codex", percent: 8, reset: now.addingTimeInterval(86340))
    let both = try widths([long, widePercent])
    #expect(both[0] == both[1])
    #expect(try widths([widePercent, long]) == both)
    let single = try widths([long])[0]
    #expect(single > both[0])
    #expect(try widths([short])[0] > single)
    #expect(try widths([widePercent])[0] > both[1])
}

@Test @MainActor func weeklyResetChangesTheRowWithoutChangingThePercentage() throws {
    func rowPixels(_ seconds: TimeInterval) throws -> Data {
        let provider = Provider(id: "codex", percent: 100, reset: now.addingTimeInterval(seconds))
        // Keep the column width fixed while the shorter countdown changes.
        let widest = Provider(id: "claude", percent: 50, reset: now.addingTimeInterval(86340))
        let bitmap = Dashboard(providers: [widest, provider]).render(previewTime: now)
        return try #require(Lossless.rgb(bitmap)).suffix(160 * 20 * 3)
    }
    let first = try rowPixels(84 * 3600)
    let next = try rowPixels(83 * 3600)
    #expect(first != next)
    for y in 0..<20 {
        let offset = y * 160 * 3
        #expect(first.dropFirst(offset).prefix(104 * 3) == next.dropFirst(offset).prefix(104 * 3))
    }
}

@Test func weekAndResetComeFromTheSameProviderWindow() {
    let short = #"{"windowMinutes":300,"usedPercent":92,"resetsAt":"2026-12-16T09:00:00Z"}"#
    let codex = #"{"windowMinutes":10080,"usedPercent":18,"resetsAt":"2026-12-19T20:30:00Z"}"#
    let claude = #"{"windowMinutes":10080,"usedPercent":71,"resetsAt":"2026-12-16T09:15:00Z"}"#
    let result = read([row("claude", claude, short), row("codex", short, codex)])
    #expect(result.map(\.id) == ["codex", "claude"])
    #expect(result.map(\.percent) == [18, 71])
    #expect(result.map { $0.resetCountdown(at: now) } == ["3d 12h", "45m"])
    #expect(read([row("codex", short, week)]).first?.resetCountdown(at: now) == nil)
}

@Test func cursorUsageUsesMonthlyBillingWindow() {
    let monthly = #"{"windowMinutes":43200,"usedPercent":42.5,"resetsAt":"2027-01-15T00:00:00Z"}"#
    let reset = Readings.date("2027-01-15T00:00:00Z")
    #expect(read([row("cursor", monthly, week)])
        == [Provider(id: "cursor", percent: 43, reset: reset)])
    #expect(read([row("cursor", "null", monthly)]).first?.percent == 43)
    let weekly = #"{"windowMinutes":10080,"usedPercent":55,"resetsAt":"2026-12-23T00:00:00Z"}"#
    #expect(read([row("cursor", weekly)]).first?.percent == 55)
    #expect(read([row("cursor", #"{"usedPercent":0}"#)]).isEmpty)
    let all = read([row("cursor", monthly), row("claude", week), row("codex", week)])
    #expect(all.map(\.id) == ["codex", "claude", "cursor"])
}

@Test @MainActor func cursorUsageRowRendersWithItsOwnTint() throws {
    let providers = ["codex", "claude", "cursor"].map { Provider(id: $0, percent: 50, reset: nil) }
    let rgb = try #require(Lossless.rgb(Dashboard(providers: providers).render(previewTime: now)))
    func barPixel(_ row: Int) -> Data {
        let y = 117 - 20 * (providers.count - 1 - row)
        let start = (y * 160 + 29) * 3
        return rgb[start..<(start + 3)]
    }
    #expect(barPixel(0) == Data([0x7f, 0xca, 0xff]))
    #expect(barPixel(2) == Data([0xe8, 0xe8, 0xe8]))
}

@Test func resetCountdownChangesUnitsAtDayAndHourBoundaries() {
    func remaining(_ seconds: TimeInterval) -> String? {
        Provider(id: "codex", percent: 42, reset: now.addingTimeInterval(seconds)).resetCountdown(at: now)
    }
    #expect(remaining(86400) == "1d 0h")
    #expect(remaining(86399) == "23h 59m")
    #expect(remaining(3600) == "1h 0m")
    #expect(remaining(3599) == "59m")
    #expect(remaining(60) == "1m")
    #expect(remaining(1) == "<1m")
    #expect(remaining(0) == nil)
    #expect(remaining(-1) == nil)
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
    let endIndex = try #require(args.firstIndex(of: "--to"))
    let end = try #require(Readings.date(args[endIndex + 1]))
    #expect(end == Calendar.current.dateInterval(of: .day, for: Date())?.end)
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

@Test func calendarRefreshKeepsOnlyUnfinishedTimedMeetings() throws {
    let input = """
    {"events":[
      {"start":{"dateTime":"2026-12-16T08:00:00Z"},"end":{"dateTime":"2026-12-16T08:30:00Z"}},
      {"start":{"dateTime":"2026-12-16T08:00:00Z"},"end":{"dateTime":"2026-12-16T08:45:00Z"},"summary":"Review"},
      {"start":{"dateTime":"2026-12-16T08:00:00Z"},"end":{"dateTime":"2026-12-16T09:00:00Z"},"endTimeUnspecified":true},
      {"start":{"dateTime":"2026-12-16T08:20:00Z"},"end":{"dateTime":"2026-12-16T08:50:00Z"},"status":"cancelled"},
      {"start":{"dateTime":"2026-12-16T08:20:00Z"},"end":{"dateTime":"2026-12-16T08:50:00Z"},"attendees":[{"self":true,"responseStatus":"declined"}]},
      {"start":{"date":"2026-12-16"},"end":{"date":"2026-12-17"}}]}
    """
    let events = try #require(Readings.meetings(Data(input.utf8), now: now))
    #expect(events.map(\.title) == ["Review"])
    #expect(MeetingSlot(events, at: now)?.timeLabel(at: now) == "15m left")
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

@Test func blockedAgentsNeedAttentionAndFailuresTakeMenuPriority() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Agents(directory: folder)
    func panel() -> Dashboard { Dashboard(agents: store.read()) }
    #expect(panel().menuIcon == .idle)
    try store.update("a", "running")
    #expect(panel().menuIcon == .working)
    try store.update("b", "waiting")
    #expect(panel().menuIcon == .attention)
    try store.update("c", "blocked")
    #expect(panel().agentCounts == [.running: 1, .waiting: 1, .blocked: 1])
    #expect(panel().attention == 2)
    #expect(panel().menuIcon == .blocked)
    try store.update("a", "failed")
    #expect(panel().attention == 3)
    #expect(panel().menuIcon == .attention)
    try store.update("a", "clear")
    try store.update("c", "running")
    #expect(panel().attention == 1)
    #expect(panel().menuIcon == .attention)
}

@Test func imageAnnouncementEnvelope() {
    let command = Packets.lzo(Data([0x11, 0, 0])).commands[0]
    #expect(command == [0x8b, 0, 14, 0, 0, 0])
    let frame = Packets.envelope(command, number: 1)
    #expect(Array(frame.prefix(11)) == [0xfe,0xef,0xaa,0x55,13,0,1,1,0,0,0])
    let sum = frame.dropFirst(4).dropLast(2).reduce(0) { $0 + Int($1) }
    #expect(Array(frame.suffix(2)) == [UInt8(sum & 255), UInt8(sum >> 8)])
}

@Test @MainActor func previewClockAdvancesEveryMinute() throws {
    let dashboard = Dashboard()
    func pixels(_ date: Date) throws -> Data {
        let image = dashboard.render(previewTime: date)
        return try #require(image.representation(using: .png, properties: [:]))
    }
    let current = try pixels(now)
    let sameMinute = try pixels(now.addingTimeInterval(30))
    let nextMinute = try pixels(now.addingTimeInterval(60))
    #expect(current == sameMinute)
    #expect(current != nextMinute)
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
        let parts = DateComponents(year: 2026, month: 12, day: 16, hour: hour, minute: minute, second: 1)
        let start = try #require(calendar.date(from: parts))
        let slot = try #require(MeetingSlot([Meeting(start: start, title: "Sync")], at: start.addingTimeInterval(-1)))
        #expect(slot.startTime == expected)
    }
}

@Test func calendarRowCountsDownAndShowsTimeLeft() throws {
    let start = try #require(Calendar.current.date(bySettingHour: 14, minute: 0, second: 0, of: now))
    let slot = MeetingSlot(title: "Review", start: start, end: start.addingTimeInterval(3900))
    for (seconds, expected) in [(-901, "14:00"), (-900, "in 15m"), (-60, "in 1m"), (-1, "in 1m"),
                                (0, "1h 5m left"), (300, "1h left"), (2100, "30m left"), (3899, "1m left")] {
        #expect(slot.timeLabel(at: start.addingTimeInterval(Double(seconds))) == expected)
    }
    #expect(slot.timeLabel(at: start.addingTimeInterval(3900)) == nil)
}

@Test func activeMeetingsTakePriorityAndHandOffAtTheirEnd() throws {
    let start = Calendar.current.startOfDay(for: now).addingTimeInterval(36000)
    func event(_ name: String, _ offset: Int, _ length: Int) -> Meeting {
        Meeting(start: start.addingTimeInterval(Double(offset * 60)), title: name,
                end: start.addingTimeInterval(Double((offset + length) * 60)))
    }
    let events = [event("Next", 30, 10), event("Overlap", 10, 5), event("Review", 0, 30)]
    func slot(_ minute: Int) -> MeetingSlot? {
        MeetingSlot(events, at: start.addingTimeInterval(Double(minute * 60)))
    }
    #expect(slot(0)?.title == "Review")
    #expect(slot(10)?.title == "2 events")
    #expect(slot(10)?.timeLabel(at: start.addingTimeInterval(600)) == "5m left")
    #expect(slot(15)?.title == "Review")
    #expect(slot(30)?.title == "Next")
    #expect(slot(40) == nil)
}

@Test func meetingRowStopsAtLocalMidnight() throws {
    let midnight = try #require(Calendar.current.dateInterval(of: .day, for: now)?.end)
    let last = midnight.addingTimeInterval(-60)
    let events = [
        Meeting(start: midnight.addingTimeInterval(3 * 86400), title: "Next week"),
        Meeting(start: midnight.addingTimeInterval(60), title: "Next day"),
        Meeting(start: midnight, title: "Midnight"),
        Meeting(start: last, title: "Last today")
    ]
    #expect(MeetingSlot(events, at: last.addingTimeInterval(-1))?.title == "Last today")
    #expect(MeetingSlot(events, at: last) == nil)
    #expect(MeetingSlot(events, at: midnight)?.title == "Next day")
}

@Test func onlyMeetingsAtTheNextStartTimeAreCounted() throws {
    let first = now.addingTimeInterval(300)
    let events = [
        Meeting(start: now.addingTimeInterval(600), title: "Later"),
        Meeting(start: first, title: "Design"),
        Meeting(start: now, title: "Already started"),
        Meeting(start: first, title: "Team sync")
    ]
    let slot = try #require(MeetingSlot(events, at: now))
    #expect(slot.title == "2 events")
    #expect(slot.start == first)
    #expect(MeetingSlot(events, at: first)?.title == "Later")
    #expect(MeetingSlot([], at: now) == nil)
}

@Test @MainActor func meetingTitleTruncatesWithoutCoveringTime() throws {
    func row(_ title: String, _ area: CGRect) throws -> Data {
        let slot = MeetingSlot([Meeting(start: now.addingTimeInterval(3600), title: title)], at: now)
        let dashboard = Dashboard(meeting: slot)
        let crop = try #require(dashboard.render(previewTime: now).cgImage?.cropping(to: area))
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
    let codex = Provider(id: "codex", percent: 40, reset: nil)
    let claude = Provider(id: "claude", percent: 55, reset: nil)
    let event = MeetingSlot([Meeting(start: now.addingTimeInterval(60), title: "Sync")], at: now)
    let agent = Agent(id: "test", phase: .running, timestamp: now)
    func strip(_ panel: Dashboard, _ center: Int) throws -> Data {
        let area = CGRect(x: 0, y: center - 8, width: 160, height: 17)
        let crop = try #require(panel.render(previewTime: now).cgImage?.cropping(to: area))
        return try #require(NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:]))
    }
    let single = try strip(Dashboard(providers: [codex]), 117)
    #expect(try strip(Dashboard(), 117) != single)
    #expect(try strip(Dashboard(providers: [claude, codex]), 117) == single)
    #expect(try strip(Dashboard(providers: [codex], meeting: event), 117) != single)
    #expect(try strip(Dashboard(providers: [codex], meeting: event), 96) != strip(Dashboard(), 96))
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
    for (i, _) in Phase.allCases.enumerated() {
        let x = 8 + (148 / Phase.allCases.count) * i
        #expect(try icon(Phase.allCases, x: x) != icon([], x: x))
    }
}

@Test @MainActor func fourAgentCountsStayInsideTheirColumns() throws {
    let agents = Phase.allCases.flatMap { phase in
        (0..<888).map { Agent(id: "\(phase)-\($0)", phase: phase, timestamp: now) }
    }
    let rgb = try #require(Lossless.rgb(Dashboard(agents: agents).render(previewTime: now)))
    func column(_ x: Int) -> [UInt8] {
        (110..<125).flatMap { y in
            let start = (y * 160 + x) * 3
            return rgb[start..<(start + 3)]
        }
    }
    // Same cream digits in every column, with a clear pixel before the next icon.
    let cream = Data([0xff, 0xf2, 0xd1])
    func creamMask(_ xs: Range<Int>) -> [Bool] {
        xs.flatMap { x in
            (110..<125).map { y in
                let start = (y * 160 + x) * 3
                return Data(rgb[start..<(start + 3)]) == cream
            }
        }
    }
    let first = creamMask(23..<45)
    #expect(first.contains(true))
    for index in 0..<4 {
        let x = 8 + 37 * index
        #expect(creamMask((x + 15)..<(x + 37)) == first)
        #expect(!creamMask((x + 36)..<(x + 37)).contains(true))
    }
}

@Test @MainActor func dashboardTransfer() throws {
    let panel = Dashboard(providers: read([row("codex",week), row("claude",week)]))
    let bitmap = panel.render(previewTime: now)
    #expect(bitmap.pixelsWide == 160 && bitmap.pixelsHigh == 128)
    let image = try #require(Lossless.rgb(bitmap).flatMap(Lossless.compress))
    let live = LiveDashboard()
    let frame = try #require(live.frame(panel, at: now))
    let packets = try #require(live.beginUpload(frame)).commands
    let content = packets.dropFirst().flatMap { $0.dropFirst(8) }
    #expect(Array(content.prefix(7)) == [0x23,1,0,150,8,10,0])
    #expect(Data(content.dropFirst(11)) == image)
    #expect(packets.allSatisfy { $0.count <= 264 })
}
