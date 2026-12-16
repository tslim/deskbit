import Foundation

struct PacketWindow {
    private var number = 0
    private var outgoing = [Data]()
    private var pending = [Data]()
    private var reply = Data()
    private(set) var batchSize = 0
    var awaitingReply: Bool { !pending.isEmpty }

    mutating func beginBatch(_ packets: inout ArraySlice<[UInt8]>, limit: Int) {
        precondition(!packets.isEmpty && pending.isEmpty && outgoing.isEmpty)
        // Wait for the announcement before sending any image data.
        let chunks = packets.prefix(limit).prefix { $0.starts(with: [0x8b, 1]) }
        batchSize = max(1, chunks.count)
        for _ in 0..<batchSize {
            number += 1
            outgoing.append(Packets.envelope(packets.removeFirst(), number: number))
            pending.append(Packets.ack(number))
        }
    }

    mutating func take(_ limit: Int) -> Data? {
        guard limit > 0, !outgoing.isEmpty else { return nil }
        let part = outgoing[0].prefix(limit)
        outgoing[0].removeFirst(part.count)
        if outgoing[0].isEmpty { outgoing.removeFirst() }
        return part
    }

    mutating func receive(_ bytes: Data) -> Bool {
        guard !pending.isEmpty else { return false }
        reply.append(bytes)
        let sent = pending.count - outgoing.count
        for index in (0..<sent).reversed() where reply.range(of: pending[index]) != nil {
            pending.remove(at: index)
        }
        if let next = pending.first {
            reply = Data(reply.suffix(next.count - 1))
            return false
        }
        reply.removeAll()
        return true
    }
}
