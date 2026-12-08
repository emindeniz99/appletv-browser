import Foundation
import Testing

@testable import BrowserCore

/// Closing the player halfway through a video and opening it again should pick up where it
/// stopped, the way the TV app does; a video watched to the end, a live stream or a video the
/// page itself is already playing into must not jump.
@Suite struct PlaybackResumeTests {
    let page = URL(string: "https://www.example.com/watch/42/")!
    let video = URL(string: "https://cdn.example.com/v/42.mp4?token=a")!

    @Test("One key per video on a page, the same however the page address is written")
    func keyIgnoresPageSpellingAndFragments() {
        let key = PlaybackResume.key(pageURL: page, videoURL: video)
        #expect(key != nil)
        let samePage = URL(string: "http://example.com/watch/42#comments")!
        #expect(PlaybackResume.key(pageURL: samePage, videoURL: video) == key)
        #expect(PlaybackResume.key(pageURL: page, videoURL: URL(string: video.absoluteString + "#t=30")!) == key)
        // Another video on the same page, or the same file on another page, is another entry.
        #expect(PlaybackResume.key(pageURL: page, videoURL: URL(string: "https://cdn.example.com/v/43.mp4")!) != key)
        #expect(PlaybackResume.key(pageURL: URL(string: "https://example.com/watch/43")!, videoURL: video) != key)
        #expect(PlaybackResume.key(pageURL: nil, videoURL: video) == nil)
        // A page whose path differs only in case is another page (docs/bugs/2026-12-07-address-case-merges-pages.md).
        #expect(PlaybackResume.key(pageURL: URL(string: "https://www.example.com/Watch/42/")!, videoURL: video) != key)
        #expect(PlaybackResume.key(pageURL: URL(string: "HTTPS://WWW.EXAMPLE.COM/watch/42")!, videoURL: video) == key)
    }

    @Test("A source signed afresh on every visit, or served from another host of its CDN, is the same video")
    func keySurvivesSignedAndRotatingSources() {
        let watch = URL(string: "https://m.youtube.com/watch?v=aqz-KE-bpKQ")!
        let first = URL(
            string: "https://rr3---sn-4g5e6nzz.googlevideo.com/videoplayback?expire=1762500000&id=o-AB&itag=18&sig=AAA")!
        let later = URL(
            string: "https://rr5---sn-hgn7yn7l.googlevideo.com/videoplayback?expire=1762590000&id=o-CD&itag=18&sig=BBB")!
        #expect(
            PlaybackResume.key(pageURL: watch, videoURL: first) == PlaybackResume.key(pageURL: watch, videoURL: later))
        let signed = URL(string: "https://cdn.example.com/v/42/master.m3u8?token=abc&expires=1")!
        let resigned = URL(string: "https://cdn.example.com/v/42/master.m3u8?token=xyz&expires=2")!
        #expect(
            PlaybackResume.key(pageURL: page, videoURL: signed) == PlaybackResume.key(pageURL: page, videoURL: resigned)
        )
    }

    @Test("Every YouTube video plays /videoplayback, but each watch page keeps its own position")
    func keyKeepsYouTubeVideosApart() {
        let file = URL(string: "https://rr3---sn-4g5e6nzz.googlevideo.com/videoplayback?itag=18")!
        let one = PlaybackResume.key(pageURL: URL(string: "https://m.youtube.com/watch?v=aqz-KE-bpKQ")!, videoURL: file)
        let other = PlaybackResume.key(
            pageURL: URL(string: "https://m.youtube.com/watch?v=dQw4w9WgXcQ")!, videoURL: file)
        #expect(one != other)
    }

    @Test("The same path on another site, or another path on the same CDN, is another video")
    func keyKeepsSitesAndPathsApart() {
        let here = URL(string: "https://cdn.example.com/v/42.mp4")!
        #expect(
            PlaybackResume.key(pageURL: page, videoURL: here)
                != PlaybackResume.key(pageURL: page, videoURL: URL(string: "https://cdn.other.net/v/42.mp4")!))
        #expect(
            PlaybackResume.key(pageURL: page, videoURL: here)
                != PlaybackResume.key(pageURL: page, videoURL: URL(string: "https://cdn2.example.com/v/43.mp4")!))
    }

    @Test("Closing midway saves the position; near the end, at the start or on a live stream it forgets it")
    func closingDecides() {
        #expect(PlaybackResume.closing(time: 600, duration: 1_200) == .save(600))
        #expect(PlaybackResume.closing(time: 1_150, duration: 1_200) == .remove)
        #expect(PlaybackResume.closing(time: 1_140, duration: 1_200) == .remove)
        #expect(PlaybackResume.closing(time: 1_139, duration: 1_200) == .save(1_139))
        #expect(PlaybackResume.closing(time: 3, duration: 1_200) == .remove)
        #expect(PlaybackResume.closing(time: 600, duration: nil) == .remove)
        #expect(PlaybackResume.closing(time: nil, duration: 1_200) == .keep)
        #expect(PlaybackResume.closing(time: .nan, duration: 1_200) == .keep)
    }

    @Test("A video that opens from its start resumes at the saved time")
    func resumesFromStart() {
        #expect(PlaybackResume.resumeTime(saved: 600, pageStart: 0, duration: 1_200) == 600)
        #expect(PlaybackResume.resumeTime(saved: 600, pageStart: 2, duration: nil) == 600)
    }

    @Test("Nothing saved, a page already playing into the video, or a finished position: no resume")
    func doesNotResume() {
        #expect(PlaybackResume.resumeTime(saved: nil, pageStart: 0, duration: 1_200) == nil)
        #expect(PlaybackResume.resumeTime(saved: 600, pageStart: 300, duration: 1_200) == nil)
        #expect(PlaybackResume.resumeTime(saved: 1_190, pageStart: 0, duration: 1_200) == nil)
        #expect(PlaybackResume.resumeTime(saved: 2, pageStart: 0, duration: 1_200) == nil)
    }

    @Test("Minutes left never trap, whatever length a stored entry claims")
    func minutesLeftNeverTraps() throws {
        // The start page reads this for every Continue Watching card on every launch, so a
        // trap here would crash the app at each start until the store is cleared.
        let page = try #require(URL(string: "https://video.example/watch"))
        func entry(_ position: Double, _ duration: Double) -> WatchEntry {
            WatchEntry(key: "k", page: page, title: "T", position: position, duration: duration, updated: Date())
        }
        #expect(entry(30, 3_630).minutesLeft == 60)
        #expect(entry(0, 1e300).minutesLeft == Int.max)
        #expect(entry(0, .infinity).minutesLeft == Int.max)
        #expect(entry(.nan, 600).minutesLeft == 1)
    }
}

/// A crash or a kill of the app while the native player plays must not lose the position, so it is
/// saved every 10 s of playback, not only when the player closes.
@Suite struct PlaybackCheckpointTests {
    @Test("While playing, the position is saved every 10 s, counted from the start of playback")
    func savesEveryTenSeconds() {
        var checkpoints = PlaybackResume.Checkpoints()
        #expect(checkpoints.position(at: 100, time: 30, duration: 600, isPlaying: true) == nil)
        #expect(checkpoints.position(at: 109.9, time: 39.9, duration: 600, isPlaying: true) == nil)
        #expect(checkpoints.position(at: 110, time: 40, duration: 600, isPlaying: true) == 40)
        #expect(checkpoints.position(at: 115, time: 45, duration: 600, isPlaying: true) == nil)
        #expect(checkpoints.position(at: 120, time: 50, duration: 600, isPlaying: true) == 50)
    }

    @Test("A paused player saves nothing; once it plays again a save that is due comes at once")
    func pausedDoesNotSave() {
        var checkpoints = PlaybackResume.Checkpoints()
        #expect(checkpoints.position(at: 0, time: 30, duration: 600, isPlaying: true) == nil)
        #expect(checkpoints.position(at: 60, time: 35, duration: 600, isPlaying: false) == nil)
        #expect(checkpoints.position(at: 61, time: 35, duration: 600, isPlaying: true) == 35)
    }

    @Test("The first seconds, the last 5 % and a live stream are not saved, as on closing")
    func sameLimitsAsClosing() {
        var start = PlaybackResume.Checkpoints()
        _ = start.position(at: 0, time: 0, duration: 600, isPlaying: true)
        #expect(start.position(at: 10, time: 4, duration: 600, isPlaying: true) == nil)
        var end = PlaybackResume.Checkpoints()
        _ = end.position(at: 0, time: 560, duration: 600, isPlaying: true)
        #expect(end.position(at: 10, time: 571, duration: 600, isPlaying: true) == nil)
        var live = PlaybackResume.Checkpoints()
        _ = live.position(at: 0, time: 3_600, duration: nil, isPlaying: true)
        #expect(live.position(at: 10, time: 3_610, duration: nil, isPlaying: true) == nil)
    }
}
