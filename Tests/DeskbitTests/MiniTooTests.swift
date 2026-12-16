import Foundation
import Testing
@testable import Deskbit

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
