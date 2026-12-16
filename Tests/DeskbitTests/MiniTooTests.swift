import Foundation
import Testing
@testable import Deskbit

@Test func directDashboardUsesOnlyImagePackets() {
    let jpeg = Data([0xff, 0xd8, 0xff, 0xd9])
    let request = MiniToo.Request.dashboard(jpeg)
    #expect(request.packets == Packets.image(jpeg))
    #expect(request.returnClock == nil)
    #expect(MiniToo.Request.dashboard(jpeg, returnTo: 848).returnClock == 848)
    #expect(MiniToo.Request.clock(848).packets == [Packets.clock(848)])
    #expect(MiniToo.Request.find.packets.isEmpty)
}

@Test func miniTooRecognizesTheDisplayWithoutMatchingAudio() {
    let app = "Divoom MiniToo-App"
    let audio = "Divoom MiniToo-Audio"
    #expect(MiniToo.matchesDisplay(advertised: nil, cached: app))
    #expect(MiniToo.matchesDisplay(advertised: "", cached: app))
    #expect(MiniToo.matchesDisplay(advertised: app, cached: nil))
    #expect(!MiniToo.matchesDisplay(advertised: audio, cached: app))
    #expect(!MiniToo.matchesDisplay(advertised: nil, cached: audio))
    #expect(!MiniToo.matchesDisplay(advertised: "Divoom", cached: nil))
}
