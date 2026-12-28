import AppKit
import CZstd
import Testing
@testable import Deskbit

@Test func animationAnnouncesBothFramesAndHalfSecondTiming() {
    let first = Data(repeating: 0xaa, count: 265)
    let second = Data(repeating: 0xbb, count: 257)
    let packets = Packets.lzo(first, alternate: second).commands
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

@Test(arguments: [false, true]) @MainActor
func zstdUploadContainsOneStreamOfFullFrames(sleeping: Bool) throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let board = Dashboard(agents: [Agent(id: "work", phase: .running, timestamp: now)])
    let live = LiveDashboard()
    let scene = board.scene(at: now)
    let frame = try #require(sleeping ? scene.ambient(animated: true) : live.frame(board, at: now, animated: true))
    let image = try #require(live.beginUpload(frame, sleeping: sleeping))
    #expect(image.codec == .zstd)
    let commands = image.commands
    let blob = commands.dropFirst().flatMap { $0.dropFirst(8) }
    let length = Packets.little(blob.count, bytes: 4)
    #expect(commands.first == [0x8b, 0] + length)
    #expect(commands.count == 1 + (blob.count + 255) / 256)
    for (i, packet) in commands.dropFirst().enumerated() {
        #expect(Array(packet.prefix(8)) == [0x8b, 1] + length + Packets.little(i, bytes: 2))
        #expect(packet.count == 8 + min(256, blob.count - i * 256))
    }
    let header: [UInt8] = sleeping ? [0x25, 2, 3, 0xe8, 8, 10] : [0x25, 2, 1, 0xf4, 8, 10]
    #expect(blob.starts(with: header))
    let stream = Data(blob.dropFirst(10))
    #expect(blob[6..<10].reduce(0) { $0 * 256 + Int($1) } == stream.count)
    var rgb = Data(count: 122880)
    let size = stream.withUnsafeBytes { input in
        #expect(ZSTD_findFrameCompressedSize(input.baseAddress, input.count) == stream.count)
        return rgb.withUnsafeMutableBytes { output in
            ZSTD_decompress(output.baseAddress, output.count, input.baseAddress, input.count)
        }
    }
    #expect(size == rgb.count)
    for alternate in [false, true] {
        let bitmap = sleeping ? try #require(scene.ambientImage(alternate: alternate))
                              : board.render(previewTime: now, alternate: alternate)
        let pixels = try #require(Lossless.rgb(bitmap))
        #expect((alternate ? rgb.suffix(61440) : rgb.prefix(61440)) == pixels)
    }
}

@Test @MainActor func interruptedZstdUploadUsesLZOThroughReconnectAndSleep() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let live = LiveDashboard()
    let board = Dashboard()
    let frame = try #require(live.frame(board, at: now, animated: true, clockOnly: true))
    let image = try #require(live.beginUpload(frame))
    #expect(image.codec == .zstd)
    var transfer = PacketWindow()
    var queue = image.commands[...]
    transfer.beginBatch(&queue, limit: 4)
    #expect(transfer.take(500) != nil)
    #expect(true == transfer.receive(Packets.ack(1)))
    transfer.beginBatch(&queue, limit: 4)
    for _ in 0..<4 { #expect(transfer.take(500) != nil) }
    #expect(false == transfer.receive(Packets.ack(2) + Packets.ack(4) + Packets.ack(5)))
    #expect(transfer.awaitingReply)
    live.disconnected(at: now, transportFailure: true)
    #expect(!live.canRetry(at: now.addingTimeInterval(14.99)))
    let retry = now.addingTimeInterval(15)
    #expect(live.canRetry(at: retry))
    let latest = Dashboard(landscape: .tanjungAru)
    let replacement = try #require(live.frame(latest, at: retry, animated: true, clockOnly: true))
    #expect(frame != replacement)
    let fallback = try #require(live.beginUpload(replacement, zstd: { _ in
        Issue.record("Retried Zstd after a transport failure")
        return nil
    }))
    #expect(fallback.codec == .lzo)
    #expect(fallback.blob.starts(with: [0x23, 2, 1, 0xf4, 8, 10]))
    live.acknowledged()
    #expect(live.frame(latest, at: retry, animated: true, clockOnly: true) == nil)
    let scene = try #require(latest.scene(at: retry).ambient(animated: true))
    #expect(live.beginUpload(scene, sleeping: true)?.blob.starts(with: [0x23, 2, 3, 0xe8, 8, 10]) == true)
    live.disconnected(at: retry)
    #expect(live.beginUpload(replacement)?.codec == .lzo)
    #expect(LiveDashboard().beginUpload(replacement)?.codec == .zstd)
}

@Test @MainActor func onlyTransportFailureDuringZstdUploadDisablesIt() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let live = LiveDashboard()
    let frame = try #require(live.frame(Dashboard(), at: now, animated: true))
    // A local encoding failure uses LZO for this upload only.
    #expect(live.beginUpload(frame, zstd: { _ in nil })?.codec == .lzo)
    live.disconnected(at: now, transportFailure: true)
    #expect(live.beginUpload(frame)?.codec == .zstd)
    live.acknowledged()
    live.disconnected(at: now, transportFailure: true)
    let scene = try #require(Dashboard().scene(at: now).ambient(animated: true))
    #expect(live.beginUpload(scene, sleeping: true)?.codec == .zstd)
    live.disconnected(at: now) // Sleep deadline or cancellation, not a transport failure.
    #expect(live.beginUpload(scene, sleeping: true)?.codec == .zstd)
    live.disconnected(at: now, transportFailure: true)
    #expect(live.beginUpload(frame)?.codec == .lzo)
}
