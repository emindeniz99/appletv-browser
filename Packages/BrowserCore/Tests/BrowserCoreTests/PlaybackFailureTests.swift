import BrowserCore
import Foundation
import Testing

/// When AVPlayer cannot play a video the user must see why and from where, once, and never lose
/// the alert because the player was still animating in when the failure came.
@Suite struct PlaybackFailureTests {
    private let failure = PlaybackFailure(
        reason: "Cannot Open", url: URL(string: "https://cdn.example.com/v/a.mp4?token=secret"))

    @Test("The message is the reason, then the host alone: no path, no query")
    func message() {
        #expect(failure.message == "Cannot Open\ncdn.example.com")
        #expect(PlaybackFailure(reason: "Cannot Open", url: nil).message == "Cannot Open")
    }

    @Test("A failure before the player is on screen waits for it")
    func waitsForPlayer() {
        var pending = PlaybackFailure.Pending()
        #expect(pending.failed(failure) == nil)
        #expect(pending.playerAppeared() == failure)
    }

    @Test("A failure while the player shows comes at once")
    func showsAtOnce() {
        var pending = PlaybackFailure.Pending()
        #expect(pending.playerAppeared() == nil)
        #expect(pending.failed(failure) == failure)
    }

    @Test("Only one alert per session, however often AVPlayer reports the failure")
    func once() {
        var pending = PlaybackFailure.Pending()
        _ = pending.failed(failure)
        _ = pending.failed(PlaybackFailure(reason: "Again", url: nil))
        #expect(pending.playerAppeared() == failure)
        #expect(pending.failed(failure) == nil)
    }
}
