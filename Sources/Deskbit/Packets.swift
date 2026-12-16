import Foundation

enum Packets {
    static func little(_ x: Int, bytes: Int) -> [UInt8] {
        (0..<bytes).map { UInt8(truncatingIfNeeded: x >> ($0 * 8)) }
    }

    static func envelope(_ payload: [UInt8], number: Int) -> Data {
        let body = little(payload.count + 7, bytes: 2) + [1] + little(number, bytes: 4) + payload
        let sum = body.reduce(0) { $0 + Int($1) }
        return Data([0xfe, 0xef, 0xaa, 0x55] + body + little(sum, bytes: 2))
    }

    static func clock(_ id: Int) -> [UInt8] {
        [1] + Array("{\"ClockId\":\(id),\"Command\":\"Channel/SetClockSelectId\"}".utf8)
    }

    static func image(_ primary: Data, alternate: Data? = nil, delay frameDelay: UInt16 = 500) -> [[UInt8]] {
        let frames = [primary, alternate].compactMap { $0 }
        let delay: UInt16 = alternate == nil ? 150 : frameDelay
        // MiniToo uses 8 × 10 cells, not pixel dimensions, in the live animation header.
        var blob: [UInt8] = [0x23, UInt8(frames.count), UInt8(delay >> 8), UInt8(truncatingIfNeeded: delay), 8, 10]
        for frame in frames {
            blob.append(0) // LZO1X-compressed RGB888
            blob += little(frame.count, bytes: 4).reversed()
            blob += frame
        }
        let length = little(blob.count, bytes: 4)
        var commands = [[0x8b, 0] + length]
        for i in stride(from: 0, to: blob.count, by: 256) {
            let part = blob[i..<min(i+256, blob.count)]
            commands.append([0x8b, 1] + length + little(i/256, bytes: 2) + Array(part))
        }
        return commands
    }

    static func ack(_ number: Int) -> Data {
        Data([4, 0x33, 0x55] + little(number, bytes: 4))
    }
}
