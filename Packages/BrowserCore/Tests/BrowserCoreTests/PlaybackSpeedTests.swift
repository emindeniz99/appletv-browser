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

/// Hold Select in the full-screen player to watch at double speed, and let go to go back: a quick
/// way past a slow part without opening the speed menu. The rate the viewer chose must come back
/// after the hold, and a hold must not start a paused video or speed up what cannot play fast.
@Suite struct HeldDoubleSpeedTests {
    @Test("A hold plays at 2× and the release goes back to the rate before it, a menu speed included")
    func holdAndRelease() {
        var hold = HeldDoubleSpeed()
        #expect(hold.began(rate: 1, canPlayFast: true) == 2)
        #expect(hold.isHeld)
        #expect(hold.ended() == 1)
        #expect(!hold.isHeld)
        #expect(hold.began(rate: 1.25, canPlayFast: true) == 2)
        #expect(hold.ended() == 1.25)
    }

    @Test(
        "A paused video, or one that cannot play fast (a live stream at its edge), is left to the player's own Select")
    func notWhenPausedOrSlowOnly() {
        var hold = HeldDoubleSpeed()
        #expect(hold.began(rate: 0, canPlayFast: true) == nil)
        #expect(hold.began(rate: 1, canPlayFast: false) == nil)
        #expect(!hold.isHeld)
        // Nothing to give back for a hold that did nothing.
        #expect(hold.ended() == nil)
    }

    @Test("A second start during a hold keeps the rate from before the first")
    func secondStart() {
        var hold = HeldDoubleSpeed()
        _ = hold.began(rate: 1.5, canPlayFast: true)
        #expect(hold.began(rate: 2, canPlayFast: true) == nil)
        #expect(hold.ended() == 1.5)
    }
}
