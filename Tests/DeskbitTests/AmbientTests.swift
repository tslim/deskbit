import AppKit
import Testing
@testable import Deskbit

@Test @MainActor func ambientFramesFollowLocalSunAndRespectAnimation() throws {
    let samples = [("06:17", "sunrise"), ("12:11", "day"), ("18:04", "sunset"), ("21:45", "night")]
    var distinct = Set<Data>()
    for (time, name) in samples {
        let now = try #require(Readings.date("2026-12-16T" + time + ":00+08:00"))
        let scene = Dashboard().scene(at: now)
        let frame = try #require(scene.ambient(animated: true))
        let second = try #require(frame.alternate)
        #expect(frame.primary != second)
        distinct.insert(frame.primary)
        let still = try #require(scene.ambient(animated: false))
        #expect(still.primary == frame.primary && still.alternate == nil)
        var raw = [Data]()
        #expect(String(describing: scene.phase) == name)
        for (alternate, data) in [(false, frame.primary), (true, second)] {
            let expected = try #require(scene.ambientImage(alternate: alternate))
            #expect(expected.pixelsWide == 160 && expected.pixelsHigh == 128)
            let pixels = try #require(Lossless.rgb(expected))
            #expect(pixels == data)
            raw.append(pixels)
        }
        let sky = 0..<(160 * 33 * 3)
        let village = (160 * 74 * 3)..<(160 * 101 * 3)
        #expect(raw[0][sky] != raw[1][sky])
        #expect(raw[0][village] != raw[1][village])
        let image = try #require(LiveDashboard().beginUpload(frame, sleeping: true, zstd: { _ in nil }))
        let streams = try raw.map { try #require(Lossless.compress($0)) }
        #expect(image.commands == Packets.lzo(streams[0], alternate: streams[1], delay: 1000).commands)
        #expect(image.blob.starts(with: [0x23, 2, 3, 0xe8]))
        let single = try #require(LiveDashboard().beginUpload(still, sleeping: true))
        #expect(single.commands == Packets.lzo(streams[0]).commands)
        #expect(single.blob.starts(with: [0x23, 1, 0, 150, 8, 10, 0]))
    }
    #expect(distinct.count == 4)
}

@Test @MainActor func liveViewChangesAndWakeRestoreWithinOneMinute() throws {
    let now = try #require(Readings.date("2026-12-16T06:17:00+08:00"))
    let session = LiveDashboard()
    let board = Dashboard(
        providers: [Provider(id: "codex", percent: 33, reset: now.addingTimeInterval(84 * 3600)),
                    Provider(id: "claude", percent: 20, reset: now.addingTimeInterval(45 * 60))],
        agents: [Agent(id: "work", phase: .running, timestamp: now)],
        meeting: MeetingSlot([Meeting(start: now.addingTimeInterval(120), title: "Review")], at: now))
    let dashboard = try #require(session.frame(board, at: now, animated: true))
    let clock = try #require(session.frame(Dashboard(), at: now, animated: true))
    let landscape = try #require(Dashboard().scene(at: now).ambient(animated: true))
    #expect(clock != dashboard && clock != landscape && dashboard != landscape)
    #expect(session.frame(Dashboard(), at: now, animated: true) == nil)
    session.disconnected(at: now)
    #expect(session.frame(Dashboard(), at: now, animated: true) == clock)
    #expect(session.frame(board, at: now, animated: true) == dashboard)
    let pixels = try #require(Lossless.rgb(board.render(previewTime: now)))
    let alternate = try #require(Lossless.rgb(board.render(previewTime: now, alternate: true)))
    #expect(pixels.dropFirst(48 * 160 * 3) == alternate.dropFirst(48 * 160 * 3))
    let clockPixels = try #require(Lossless.rgb(Dashboard().render(previewTime: now)))
    #expect(pixels.prefix(33 * 160 * 3) == clockPixels.prefix(33 * 160 * 3))
}

@Test @MainActor func sleepWithoutLiveDoesNotStartBluetooth() {
    let link = MiniToo()
    var acknowledgements = 0
    link.prepareForSleep(background: Scenery(landscape: .kundasang, phase: .sunset), animated: true) { acknowledgements += 1 }
    #expect(acknowledgements == 1)
    link.start(.live)
    #expect(!link.isLive && !link.busy)
    link.wake()
    #expect(!link.isLive && !link.busy)
    #expect(acknowledgements == 1)
}
