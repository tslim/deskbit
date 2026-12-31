import AppKit
import Testing
@testable import Deskbit

@Test func kinabaluFollowsLocalTwilightThroughTheYear() throws {
    let samples: [(String, Kinabalu)] = [
        ("12-16T05:53", .night), ("12-16T05:57", .sunrise), ("12-16T06:17", .sunrise),
        ("12-16T06:50", .day), ("12-16T17:30", .day), ("12-16T17:40", .sunset),
        ("12-16T18:04", .sunset), ("12-16T18:25", .sunset), ("12-16T18:29", .night),
        ("06-21T05:38", .night), ("06-21T05:42", .sunrise), ("06-21T06:03", .sunrise),
        ("06-21T06:40", .day), ("06-21T17:40", .day), ("06-21T18:31", .sunset),
        ("06-21T18:52", .sunset), ("06-21T18:56", .night)
    ]
    for (sample, expected) in samples {
        let date = try #require(Readings.date("2026-" + sample + ":00+08:00"))
        #expect(Kinabalu.at(date) == expected)
        #expect(Kinabalu.at(date.addingTimeInterval(59)) == expected)
    }
}

@Test @MainActor func changingBackgroundUpdatesBothFramesWithinOneMinute() throws {
    let now = try #require(Readings.date("2026-12-18T12:00:00+08:00"))
    let live = LiveDashboard()
    var board = Dashboard()
    let automatic = try #require(live.frame(board, at: now, animated: true))
    board.background = .day
    #expect(live.frame(board, at: now, animated: true) == nil)
    for scene in [Kinabalu.sunrise, .sunset, .night] {
        board.background = scene
        let frame = try #require(live.frame(board, at: now, animated: true))
        #expect(frame.primary != automatic.primary)
        #expect(frame.alternate != automatic.alternate)
        #expect(live.frame(board, at: now, animated: true) == nil)
    }
    board.background = nil
    #expect(live.frame(board, at: now, animated: true) == automatic)
}

@Test func landscapePreferenceDefaultsToKundasang() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    #expect(Landscape.saved(in: defaults) == .kundasang)
    defaults.set(Kinabalu.sunset.rawValue, forKey: "background")
    Landscape.tanjungAru.save(to: defaults)
    #expect(Landscape.saved(in: defaults) == .tanjungAru)
    #expect(defaults.string(forKey: "background") == Kinabalu.sunset.rawValue)
    Landscape.kundasang.save(to: defaults)
    #expect(Landscape.saved(in: defaults) == .kundasang)
}

@Test @MainActor func changingLandscapeRefreshesBothFramesAndSleep() throws {
    let now = Date()
    for phase in [Kinabalu.sunrise, .day, .sunset, .night] {
        let live = LiveDashboard()
        var board = Dashboard(background: phase)
        let field = try #require(live.frame(board, at: now, animated: true))
        let sleep = try #require(board.scene(at: now).ambient(animated: true))
        board.landscape = .tanjungAru
        let beach = try #require(live.frame(board, at: now, animated: true))
        let beachSleep = try #require(board.scene(at: now).ambient(animated: true))
        #expect(beach.primary != field.primary && beach.alternate != field.alternate)
        #expect(beachSleep.primary != sleep.primary && beachSleep.alternate != sleep.alternate)
        #expect(beachSleep.primary != beachSleep.alternate && beachSleep.primary != beach.primary)
        #expect(live.frame(board, at: now, animated: true) == nil)
    }
}

@Test(arguments: [Landscape.kundasang, .tanjungAru])
@MainActor func rowsCropOnlyTheForeground(landscape: Landscape) throws {
    let now = try #require(Readings.date("2026-12-16T12:11:00+08:00"))
    for phase in [Kinabalu.sunrise, .day, .sunset, .night] {
        for alternate in [false, true] {
            var board = Dashboard(background: phase, landscape: landscape)
            func pixels(_ board: Dashboard) throws -> Data {
                try #require(Lossless.rgb(board.render(previewTime: now, alternate: alternate)))
            }
            let full = try pixels(board)
            for rows in 1...4 {
                switch rows {
                case 1: board.providers = [Provider(id: "codex", percent: 39, reset: nil)]
                case 2: board.providers.append(Provider(id: "claude", percent: 72, reset: nil))
                case 3: board.agents = [Agent(id: "work", phase: .running, timestamp: now)]
                default: board.meeting = MeetingSlot([Meeting(start: now.addingTimeInterval(600), title: "Review")], at: now)
                }
                let dashboard = try pixels(board)
                // Exclude the five-pixel fade just above the data rows.
                let providers = min(rows, 2)
                let band = 20 * providers + (rows >= 3 ? 20 : 0) + (rows == 4 ? 21 : 0)
                let unchanged = (128 - band - 5) * 160 * 3
                #expect(dashboard.starts(with: full.prefix(unchanged)), "\(phase), \(rows) rows, alternate: \(alternate)")
                #expect(dashboard != full, "\(phase), \(rows) rows, alternate: \(alternate)")
            }
        }
    }
}

@Test @MainActor func kundasangDaySkyHasNoBoxAroundTheSun() throws {
    let now = Date()
    for alternate in [false, true] {
        let board = Dashboard(background: .day)
        let image = try #require(board.scene(at: now).ambientImage(alternate: alternate))
        let pixels = try #require(Lossless.rgb(image))
        // The first clear sky band runs above the sun and extends past both edges of its halo.
        let row = pixels.dropFirst(160 * 3)
        let sky = row.prefix(3)
        for x in 70...130 {
            #expect(row.dropFirst(x * 3).prefix(3) == sky)
        }
    }
}

@Test @MainActor func allFourLandscapesAnimateWithoutChangingTheData() throws {
    var skies = Set<Data>()
    var rows = Set<Data>()
    let board = Dashboard(providers: [Provider(id: "codex", percent: 35, reset: nil)])
    for time in ["06:17", "12:11", "18:04", "22:40"] {
        let date = try #require(Readings.date("2026-12-16T" + time + ":00+08:00"))
        for alternate in [false, true] {
            let image = board.render(previewTime: date, alternate: alternate)
            let rgb = try #require(Lossless.rgb(image))
            var landscape = Data()
            for y in 0..<108 {
                let start = (160 * y + (y < 31 ? 84 : 0)) * 3
                landscape.append(rgb[start..<((y + 1) * 160 * 3)])
            }
            skies.insert(landscape)
            rows.insert(rgb.dropFirst(160 * 108 * 3))
            #expect(Lossless.compress(rgb) != nil)
        }
    }
    #expect(skies.count == 8)
    #expect(rows.count == 8)
}
