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
    #expect(rows.count == 1)
}
