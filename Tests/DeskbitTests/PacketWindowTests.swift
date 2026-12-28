import Foundation
import Testing
@testable import Deskbit

@Test func announcementAndCommandsTravelAlone() {
    var transfer = PacketWindow()
    var queue = Packets.lzo(Data(repeating: 1, count: 600)).commands[...]
    let first = queue.first!
    transfer.beginBatch(&queue, limit: 2)
    #expect(transfer.take(500) == Packets.envelope(first, number: 1))
    #expect(transfer.take(500) == nil)
    #expect(queue.count == 3)
    #expect(false == transfer.receive(Packets.ack(2)))
    #expect(true == transfer.receive(Packets.ack(1)))

    let chunks = Array(queue)
    transfer.beginBatch(&queue, limit: 2)
    #expect(queue.count == 1)
    for i in 0...1 {
        let packet = Packets.envelope(chunks[i], number: i + 2)
        #expect(transfer.take(180) == packet.prefix(180))
        #expect(transfer.take(180) == packet.dropFirst(180))
    }
    #expect(false == transfer.receive(Packets.ack(3)))
    #expect(false == transfer.receive(Packets.ack(3)))
    #expect(false == transfer.receive(Packets.ack(2).prefix(3)))
    #expect(true == transfer.receive(Packets.ack(2).dropFirst(3)))
    transfer.beginBatch(&queue, limit: 2)
    #expect(transfer.take(500) == Packets.envelope(chunks.last!, number: 4))
    #expect(true == transfer.receive(Packets.ack(4)))
    #expect(queue.isEmpty)
}

@Test func packetWindowRequiresBothRepliesAndSupportsSerialFallback() {
    var transfer = PacketWindow()
    var queue = Packets.lzo(Data(repeating: 2, count: 1200)).commands.dropFirst()
    transfer.beginBatch(&queue, limit: 2)
    #expect(transfer.take(500) != nil)
    #expect(false == transfer.receive(Packets.ack(1)))
    #expect(transfer.take(500) != nil)
    #expect(true == transfer.receive(Packets.ack(2)))
    transfer.beginBatch(&queue, limit: 2)
    #expect(transfer.take(500) != nil)
    #expect(transfer.take(500) != nil)
    #expect(true == transfer.receive(Packets.ack(3) + Packets.ack(4)))
    queue = Packets.lzo(Data(repeating: 2, count: 1200)).commands.dropFirst()
    transfer.beginBatch(&queue, limit: 1)
    #expect(transfer.take(500) != nil)
    #expect(transfer.take(500) == nil)
    #expect(true == transfer.receive(Packets.ack(5)))
    #expect(queue.count == 4)
}

@Test func fourChunksWaitForAllReplies() {
    var transfer = PacketWindow()
    var queue = Packets.lzo(Data(repeating: 2, count: 1200)).commands.dropFirst()
    transfer.beginBatch(&queue, limit: 4)
    #expect(queue.count == 1)
    for _ in 0..<4 { #expect(transfer.take(500) != nil) }
    #expect(transfer.take(500) == nil)
    let partial = Packets.ack(3) + Packets.ack(4) + Packets.ack(1)
    #expect(false == transfer.receive(partial))
    #expect(transfer.awaitingReply)
    #expect(false == transfer.receive(partial))
    #expect(true == transfer.receive(Packets.ack(2)))
    #expect(!transfer.awaitingReply)
    transfer.beginBatch(&queue, limit: 4)
    #expect(transfer.batchSize == 1)
    #expect(transfer.take(500) != nil)
    #expect(true == transfer.receive(Packets.ack(5)))
}
