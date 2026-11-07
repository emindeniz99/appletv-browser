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
}
