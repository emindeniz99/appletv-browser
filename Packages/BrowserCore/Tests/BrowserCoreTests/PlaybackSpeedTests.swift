import Foundation
import Testing

@testable import BrowserCore

/// The speed a viewer picks should survive the trip between the page and the full-screen player,
/// without the browser changing a page's own speed that nobody touched.
@Suite struct PlaybackSpeedTests {

    @Test("The menu offers half, normal, 1.25, 1.5 and double speed")
    func offeredRates() {
        #expect(PlaybackSpeed.rates == [0.5, 1, 1.25, 1.5, 2])
    }

    @Test("The player starts at the page's speed when the menu has it, else at normal speed")
    func startRate() {
        #expect(PlaybackSpeed.startRate(pageRate: 1.5) == 1.5)
        #expect(PlaybackSpeed.startRate(pageRate: 1) == 1)
        #expect(PlaybackSpeed.startRate(pageRate: 1.75) == 1)
    }

    @Test("A speed changed in the player goes back to the page; an untouched one leaves the page alone")
    func handbackRate() {
        #expect(PlaybackSpeed.handbackRate(selected: 1.5, started: 1) == 1.5)
        #expect(PlaybackSpeed.handbackRate(selected: 1, started: 1.5) == 1)
        #expect(PlaybackSpeed.handbackRate(selected: 1, started: 1) == nil)
        #expect(PlaybackSpeed.handbackRate(selected: nil, started: 1) == nil)
    }

    @Test("Menu names use the viewer's decimal separator")
    func names() {
        #expect(PlaybackSpeed.name(of: 1.25, locale: Locale(identifier: "en_US")) == "1.25×")
        #expect(PlaybackSpeed.name(of: 0.5, locale: Locale(identifier: "tr_TR")) == "0,5×")
        #expect(PlaybackSpeed.name(of: 2, locale: Locale(identifier: "en_US")) == "2×")
    }

    @Test("The page's playbackRate is read with the video, normal speed when missing or nonsense")
    func pageRateDecodes() throws {
        func decode(_ json: String) throws -> PageVideo {
            try JSONDecoder().decode(PageVideo.self, from: Data(json.utf8))
        }
        #expect(try decode(#"{"id":"1","src":"https://e.com/a.mp4","rate":1.5}"#).rate == 1.5)
        #expect(try decode(#"{"id":"1","src":"https://e.com/a.mp4"}"#).rate == 1)
        #expect(try decode(#"{"id":"1","src":"https://e.com/a.mp4","rate":0}"#).rate == 1)
    }
}
