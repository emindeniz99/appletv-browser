import BrowserCore
import Foundation
import Testing

/// WebKit's video full screen fails on tvOS, so the browser plays the page's video in AVPlayer. It must pick a
/// source AVPlayer can open, start where the page was, and give the position back when the player closes.
@Suite struct PageVideoTests {
    private func decode(_ json: String) throws -> PageVideo {
        try JSONDecoder().decode(PageVideo.self, from: Data(json.utf8))
    }

    @Test("A Media Source (blob:) video is skipped for a plain file listed in its <source> children")
    func blobFallsBackToSource() throws {
        let video = try decode(
            #"{"id":"1","src":"blob:https://example.com/4f1c","sources":["data:video/mp4;base64,AA","https://cdn.example.com/a.mp4"]}"#
        )
        #expect(video.playableURL?.absoluteString == "https://cdn.example.com/a.mp4")
    }

    @Test(
        "A source that exists only inside the page is never handed to AVPlayer",
        arguments: [
            "blob:https://www.youtube.com/9d2", "data:video/mp4;base64,AA", "mediastream:abc", "", "/relative.mp4",
        ])
    func unplayableSources(src: String) {
        #expect(PageVideo(id: "1", src: src).playableURL == nil)
    }

    @Test("HLS and MP4 sources over http(s) play natively")
    func webSourcesPlay() {
        let hls = "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8"
        #expect(PageVideo(id: "1", src: hls).playableURL?.absoluteString == hls)
        #expect(PageVideo(id: "1", src: "http://192.168.1.5/movie.mp4").playableURL != nil)
    }

    @Test("The native player starts where the page video is")
    func startsAtPagePosition() throws {
        let video = try decode(#"{"id":"1","src":"https://e.com/a.mp4","time":42.5,"duration":180,"paused":false}"#)
        #expect(video.startTime == 42.5)
    }

    @Test("A video that played to its end starts over, like pressing play on an ended video")
    func endedVideoStartsOver() {
        #expect(PageVideo(id: "1", src: "https://e.com/a.mp4", time: 179.6, duration: 180).startTime == 0)
    }

    @Test("A live stream or unknown duration (sent as -1, since JSON has no NaN) keeps the page's position")
    func unknownDuration() throws {
        let video = try decode(#"{"id":"1","src":"https://e.com/live.m3u8","time":3600,"duration":-1}"#)
        #expect(video.duration == nil)
        #expect(video.startTime == 3600)
    }
}

@Suite struct NativePlaybackTests {
    private let click = Date(timeIntervalSinceReferenceDate: 1000)

    @Test("A page can open the native player right after the user clicks into it")
    func requestAfterClick() {
        #expect(NativePlayback.acceptsPageRequest(at: click.addingTimeInterval(0.3), lastClick: click))
    }

    @Test("A page cannot take over the screen on its own: no click, or a click long ago, is refused")
    func requestWithoutClick() {
        #expect(!NativePlayback.acceptsPageRequest(at: click, lastClick: nil))
        #expect(!NativePlayback.acceptsPageRequest(at: click.addingTimeInterval(60), lastClick: click))
        #expect(!NativePlayback.acceptsPageRequest(at: click.addingTimeInterval(-1), lastClick: click))
    }

    @Test("Play Video and holding Play/Pause always play; the page's full-screen button keeps paused videos paused")
    func autoplay() {
        #expect(NativePlayback.autoplays(trigger: .userRequest, pageWasPaused: true))
        #expect(NativePlayback.autoplays(trigger: .pageFullScreen, pageWasPaused: false))
        #expect(!NativePlayback.autoplays(trigger: .pageFullScreen, pageWasPaused: true))
    }

    @Test("The page gets the native position back, never past its end, and nothing when the time is unusable")
    func handback() {
        #expect(NativePlayback.handbackTime(nativeTime: 97.25, duration: 180) == 97.25)
        #expect(NativePlayback.handbackTime(nativeTime: 181, duration: 180) == 180)
        #expect(NativePlayback.handbackTime(nativeTime: 5000, duration: nil) == 5000)
        #expect(NativePlayback.handbackTime(nativeTime: .nan, duration: 180) == nil)
        #expect(NativePlayback.handbackTime(nativeTime: -1, duration: 180) == nil)
    }
}

/// A page's `<track>` elements become the native player's subtitle menu. Only tracks meant to be read on
/// screen belong there, and captions the viewer turned on in the page should stay on.
@Suite struct PageTextTrackTests {
    private let json = #"""
        {"id":"1","src":"https://e.com/a.mp4","tracks":[
          {"kind":"chapters","label":"Chapters","language":"en","src":"https://e.com/ch.vtt","showing":false},
          {"kind":"subtitles","label":"English","language":"en","src":"https://e.com/en.vtt","showing":false},
          {"kind":"captions","label":"","language":"tr","src":"https://e.com/tr.vtt","showing":true},
          {"kind":"metadata","label":"","language":"","src":"https://e.com/ads.vtt","showing":false},
          {"kind":"subtitles","label":"Empty","language":"","src":null,"showing":false},
          {"kind":"subtitles","label":"Script","language":"","src":null,"showing":false,
           "cues":[{"start":1,"end":2,"text":"<i>Built</i> in script"},{"start":3,"end":3,"text":"zero length"}]}
        ]}
        """#

    private func video() throws -> PageVideo {
        try JSONDecoder().decode(PageVideo.self, from: Data(json.utf8))
    }

    @Test("Subtitles and captions with a file or loaded cues are offered; chapters, metadata and empty tracks are not")
    func menuTracks() throws {
        #expect(try video().subtitleTracks.map(\.label) == ["English", "", "Script"])
    }

    @Test("The track the page is showing starts on in the native player")
    func initialTrack() throws {
        #expect(try video().initialSubtitleIndex == 1)
        #expect(PageVideo(id: "1", src: "https://e.com/a.mp4").initialSubtitleIndex == nil)
    }

    @Test("A track without a label is named after its language, then its kind")
    func names() {
        #expect(PageTextTrack(kind: "subtitles", label: "Deutsch", language: "fr").displayName == "Deutsch")
        #expect(!PageTextTrack(kind: "captions", language: "tr").displayName.isEmpty)
        #expect(PageTextTrack(kind: "captions", language: "tr").displayName != "Captions")
        #expect(PageTextTrack(kind: "captions").displayName == "Captions")
    }

    @Test("Cues a page built in script show as plain text, and empty or zero-length ones are dropped")
    func inlineCues() throws {
        let track = try #require(try video().subtitleTracks.last)
        let timeline = try #require(track.inlineTimeline)
        #expect(timeline.cues == [SubtitleCue(start: 1, end: 2, text: "Built in script")])
    }
}

/// A video AVPlayer cannot open must still be watchable full screen when the page itself can play it.
@Suite struct PageVideoPlaybackTests {
    @Test("An http(s) source plays natively, even when a blob: source is listed too")
    func native() {
        let video = PageVideo(id: "1", src: "blob:https://e.com/x", sources: ["https://e.com/a.mp4"])
        #expect(video.playback == .native(URL(string: "https://e.com/a.mp4")!))
    }

    @Test("A blob: source plays in the page, enlarged, since only the page can read it")
    func blob() {
        #expect(PageVideo(id: "1", src: "blob:https://e.com/1234").playback == .inPage)
        #expect(PageVideo(id: "1", src: "BLOB:https://e.com/1234").playback == .inPage)
    }

    @Test("A video with no source, or a data: one, has nowhere to play")
    func unavailable() {
        #expect(PageVideo(id: "1", src: "").playback == .unavailable)
        #expect(PageVideo(id: "1", src: "data:video/mp4;base64,AAAA").playback == .unavailable)
    }
}
