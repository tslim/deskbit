import CZstd
import Foundation
import Testing
@testable import Deskbit

@Test func zstdRequiresExactlyTwoRGBFrames() {
    for size in [0, 61440, 122879, 122881, 184320] {
        #expect(Zstd.compress(Data(count: size)) == nil)
    }
}

@Test func zstdPreservesBothFramesInOneBoundedStream() throws {
    var state: UInt32 = 42
    let first = Data((0..<61440).map { _ in
        state = state &* 1664525 &+ 1013904223
        return UInt8(state >> 24)
    })
    var second = first
    for i in stride(from: 0, to: second.count, by: 257) { second[i] ^= 0xff }
    let rgb = first + second
    let encoded = try #require(Zstd.compress(rgb))
    #expect(encoded.count <= ZSTD_compressBound(rgb.count))
    try #require(encoded.starts(with: [0x28, 0xb5, 0x2f, 0xfd]) && encoded.count > 4)
    // Single segment: the window equals the content size (<128 KiB). No checksum or dictionary ID.
    #expect(encoded[4] & 0x27 == 0x20)
    var decoded = Data(count: rgb.count)
    let size = encoded.withUnsafeBytes { input in
        #expect(ZSTD_findFrameCompressedSize(input.baseAddress, input.count) == encoded.count)
        #expect(ZSTD_getFrameContentSize(input.baseAddress, input.count) == UInt64(rgb.count))
        return decoded.withUnsafeMutableBytes { output in
            ZSTD_decompress(output.baseAddress, output.count, input.baseAddress, input.count)
        }
    }
    #expect(size == rgb.count)
    #expect(decoded == rgb)
}
