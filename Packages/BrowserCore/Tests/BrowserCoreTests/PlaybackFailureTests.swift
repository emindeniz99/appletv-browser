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

    @Test("After Play Without Checking, a failure of the second try gets its own alert, once")
    func retried() {
        var pending = PlaybackFailure.Pending()
        #expect(pending.playerAppeared() == nil)
        #expect(pending.failed(failure) == failure)
        pending.retried()
        let again = PlaybackFailure(reason: "Again", url: nil)
        #expect(pending.failed(again) == again)
        #expect(pending.failed(again) == nil)
    }

    /// AVFoundation hides a segment server's answer behind a generic error (`NSURLErrorDomain
    /// -1008 resource unavailable` for a 429), with the status only in the text of the error it
    /// wraps or of the item's error log. The alert and the log say what the server answered.
    @Test("The HTTP status is read from AVFoundation's texts; none when no text names one")
    func httpStatus() {
        #expect(PlaybackFailure.httpStatus(in: ["HTTP 429: (unhandled)"]) == 429)
        #expect(
            PlaybackFailure.httpStatus(in: [
                "resource unavailable",
                "The operation couldn’t be completed. (CoreMediaErrorDomain error -16845 - HTTP 404: File Not Found)",
            ]) == 404)
        #expect(PlaybackFailure.httpStatus(in: ["Segment exceeds specified bandwidth for variant"]) == nil)
        #expect(PlaybackFailure.httpStatus(in: ["HTTP 99: x", "HTTP 1000: y"]) == nil)
        #expect(PlaybackFailure.httpStatus(in: []) == nil)
    }

    /// "Not found" with the video's host read as if the player's own address were gone, while the
    /// server that failed was a segment host the viewer never sees: the alert names that host and
    /// the status it answered.
    @Test("With a server's answer, the message names its status and the host that answered")
    func statusAndFailingHost() {
        var failed = failure
        failed.failingHost = "mirror.example"
        #expect(
            failed.message(statusLine: "The server answered 429.")
                == "Cannot Open\nThe server answered 429.\nmirror.example")
        failed.failingHost = nil
        #expect(
            failed.message(statusLine: "The server answered 429.")
                == "Cannot Open\nThe server answered 429.\ncdn.example.com")
        #expect(failure.message(statusLine: nil) == failure.message)
    }

    /// Play Without Checking hands the stream to AVFoundation unchecked. After the loader refused
    /// what a playlist named (a `file:` key, a redirect to `file:`), that is exactly what a hostile
    /// page wants the viewer to press, so the alert does not offer it; with the setting off there
    /// was no check to skip.
    @Test(
        "Play Without Checking only when the loader was used and refused nothing",
        arguments: [(true, false, true), (true, true, false), (false, false, false), (false, true, false)])
    func offersPlayWithoutChecking(used: Bool, refused: Bool, offers: Bool) {
        #expect(PlaybackFailure.offersPlayWithoutChecking(loaderUsed: used, loaderRefused: refused) == offers)
    }
}

/// The loader's own failures keep what the server answered apart: a 404 is temporary to HLS and a
/// 410 permanent.
@Suite struct LoaderErrorTests {
    @Test("404 and 410 give different errors; 401 and 403 say no permission")
    func codes() {
        #expect(PlaybackFailure.loaderError(status: 404).code == .fileDoesNotExist)
        #expect(PlaybackFailure.loaderError(status: 410).code == .resourceUnavailable)
        #expect(PlaybackFailure.loaderError(status: 403).code == .noPermissionsToReadFile)
        #expect(PlaybackFailure.loaderError(status: 401).code == .noPermissionsToReadFile)
        #expect(PlaybackFailure.loaderError(status: 500).code == .badServerResponse)
        #expect(PlaybackFailure.loaderError(status: nil).code == .badServerResponse)
    }
}
