import AppKit
import Testing
@testable import Deskbit

@Test func animationAnnouncesBothFramesAndHalfSecondTiming() {
    let first = Data(repeating: 0xaa, count: 265)
    let second = Data(repeating: 0xbb, count: 257)
    let packets = Packets.image(first, alternate: second)
    let blob = packets.dropFirst().flatMap { $0.dropFirst(8) }
    #expect(packets.first == [0x8b, 0, 0x1a, 2, 0, 0])
    #expect(Array(blob.prefix(11)) == [0x23, 2, 1, 0xf4, 8, 10, 0, 0, 0, 1, 9])
    #expect(Data(blob[11..<276]) == first)
    #expect(Array(blob[276..<281]) == [0, 0, 0, 1, 1])
    #expect(Data(blob[281...]) == second)
    #expect(packets.count == 4)
    #expect(packets.allSatisfy { $0.count <= 264 })
}

@Test @MainActor func animationKeepsTheClockDigitsAndDataStill() throws {
    let now = try #require(Readings.date("2026-12-16T18:04:00+08:00"))
    let board = Dashboard(providers: [Provider(id: "codex", percent: 42, reset: now.addingTimeInterval(84 * 3600))])
    let first = try #require(board.render(previewTime: now).cgImage)
    let second = try #require(board.render(previewTime: now, alternate: true).cgImage)
    func changed(_ x: Int, _ y: Int, _ w: Int, _ h: Int) throws -> Bool {
        let rect = CGRect(x: x, y: y, width: w, height: h)
        func crop(_ frame: CGImage) throws -> Data {
            let area = try #require(frame.cropping(to: rect))
            return try #require(NSBitmapImageRep(cgImage: area).representation(using: .png, properties: [:]))
        }
        return try crop(first) != crop(second)
    }
    #expect(try changed(42, 6, 5, 23))
    #expect(try changed(85, 6, 30, 14))
    #expect(try changed(36, 82, 92, 17))
    #expect(try !changed(0, 34, 160, 34))
    #expect(try !changed(0, 0, 42, 32))
    #expect(try !changed(48, 0, 36, 32))
    #expect(try !changed(120, 0, 40, 16))
    #expect(try !changed(0, 108, 160, 20))
}

@Test @MainActor func blinkingDoesNotRequireNewBluetoothTransfers() throws {
    let live = LiveDashboard()
    let board = Dashboard()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let frame = try #require(live.frame(board, at: now, animated: true))
    #expect(frame.alternate != nil && frame.alternate != frame.primary)
    #expect(live.frame(board, at: now.addingTimeInterval(0.5), animated: true) == nil)
    #expect(live.frame(board, at: now.addingTimeInterval(59), animated: true) == nil)
    let still = try #require(live.frame(board, at: now.addingTimeInterval(59), animated: false))
    #expect(still.alternate == nil)
    #expect(live.frame(board, at: now.addingTimeInterval(59), animated: true) != nil)
}
