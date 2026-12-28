import AppKit
import Testing
@testable import Deskbit

@Test @MainActor func losslessFramesPreserveRGBAndAnimation() throws {
    let time = Date(timeIntervalSince1970: 1800000000)
    let board = Dashboard(providers: [Provider(id: "codex", percent: 47, reset: time.addingTimeInterval(84 * 3600))],
                          agents: [Agent(id: "test", phase: .running, timestamp: Date())])
    let frames = try [false, true].map { alternate in
        let bitmap = board.render(previewTime: time, alternate: alternate)
        let rgb = try #require(Lossless.rgb(bitmap))
        #expect(rgb.count == 61440)
        var expected = Data()
        var sample = [Int](repeating: 0, count: 4)
        for y in 0..<128 {
            for x in 0..<160 {
                bitmap.getPixel(&sample, atX: x, y: y)
                expected.append(contentsOf: sample.prefix(3).map(UInt8.init))
            }
        }
        #expect(rgb == expected)
        return try #require(Lossless.compress(rgb))
    }
    #expect(frames[0] != frames[1])
    let packets = Packets.lzo(frames[0], alternate: frames[1]).commands
    let bytes = packets.dropFirst().flatMap { $0.dropFirst(8) }
    #expect(Array(bytes.prefix(6)) == [35, 2, 1, 244, 8, 10])
    var i = 6
    for frame in frames {
        #expect(bytes[i] == 0)
        let size = bytes[(i+1)...(i+4)].reduce(0) { $0 * 256 + Int($1) }
        #expect(size == frame.count)
        #expect(Data(bytes[(i+5)..<(i+5+size)]) == frame)
        #expect(Array(frame.suffix(3)) == [17,0,0])
        i += 5 + size
    }
    #expect(i == bytes.count)
    #expect(Lossless.compress(Data(count: 61439)) == nil)
    let live = LiveDashboard()
    let frame = try #require(live.frame(board, at: time, animated: true))
    let fallback = try #require(live.beginUpload(frame, zstd: { _ in nil }))
    #expect(fallback.commands == packets)
    #expect(live.frame(board, at: time, animated: true) == nil)
}
