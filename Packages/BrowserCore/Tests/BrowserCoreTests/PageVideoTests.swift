import BrowserCore
import Foundation
import JavaScriptCore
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

    @Test("A protected video (EME) plays in the page even with an http(s) source: only WebKit has its keys")
    func protectedPlaysInPage() throws {
        let video = try decode(#"{"id":"1","src":"https://cdn.example.com/master.m3u8","encrypted":true}"#)
        #expect(video.isEncrypted)
        #expect(video.playback == .inPage)
        #expect(try decode(#"{"id":"1","src":"https://cdn.example.com/a.mp4"}"#).isEncrypted == false)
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

    // A page cannot open a DASH manifest, so its video has no length and an ended film did not read as
    // ended: Play Video opened the player at the last second, where it closed at once
    // (docs/bugs/2026-12-23-dash-film-ends-at-once-when-played-again.md).
    @Test("A video the page cannot open takes its length from the player, for the source it was told for")
    func lengthFromThePlayer() throws {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            var lengths = (\(PageVideo.lengths))();
            function video(duration, src, sources) {
              return {duration: duration, src: src, querySelectorAll: function() {
                return (sources || []).map(function(s) { return {src: s}; }); }};
            }
            var film = video(NaN, 'https://a.example/film.mpd'), before = lengths.of(film);
            lengths.tell(film, 30);
            var after = lengths.of(film);
            film.src = 'https://a.example/next.mpd';
            var next = lengths.of(film);
            var listed = video(NaN, '', ['https://a.example/film.mpd']);
            lengths.tell(listed, 95);
            var opened = video(180, 'https://a.example/a.mp4');
            lengths.tell(opened, 30);
            var live = video(Infinity, 'https://a.example/live.m3u8');
            lengths.tell(live, 30);
            var untold = video(NaN, 'https://a.example/b.mpd');
            lengths.tell(untold, -1);
            var answers = [before, after, next, lengths.of(listed), lengths.of(opened), lengths.of(live), lengths.of(untold)];
            """)
        #expect(context.exception == nil, "\(String(describing: context.exception))")
        let answers = context.objectForKeyedSubscript("answers").toArray().compactMap { ($0 as? NSNumber)?.doubleValue }
        // The element's own length always wins, and a live stream has none.
        #expect(answers == [-1, 30, -1, 95, 180, -1, -1])
        // With it the film starts over.
        #expect(PageVideo(id: "1", src: "https://a.example/film.mpd", time: 30, duration: answers[1]).startTime == 0)
    }

    @Test("A live stream or unknown duration (sent as -1, since JSON has no NaN) keeps the page's position")
    func unknownDuration() throws {
        let video = try decode(#"{"id":"1","src":"https://e.com/live.m3u8","time":3600,"duration":-1}"#)
        #expect(video.duration == nil)
        #expect(video.startTime == 3600)
    }

    // A script can set an empty video's currentTime to any number and WebKit gives it back: the
    // native player's log lines stopped the app on it until 2026-12-22
    // (docs/bugs/2026-12-22-numbers-from-outside-stop-native-player.md).
    @Test("A position no video has is no position", arguments: [1e300, 1e15, 700_000, .infinity, .nan, -1])
    func impossiblePosition(time: Double) {
        #expect(PageVideo(id: "1", src: "https://e.com/a.mp4", time: time, duration: nil).startTime == 0)
        #expect(PageVideo(id: "1", src: "https://e.com/a.mp4", time: time, duration: 1e301).startTime == 0)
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

/// With "Closed Captions and SDH" on, the user asked for captions everywhere, so a page video
/// with subtitle tracks must start with one on: the user's language first, then the page's own
/// default. A track the page already shows must never be swapped. Without the setting, the
/// page's `<track default>` starts, as HTML says a default track shows; WebKit on a fresh tvOS
/// left it disabled and the player started with Off (first-time walkthrough, 2026-12-16). Only a
/// remembered Off (`startingSubtitles`) keeps it off.
@Suite struct StartingSubtitleTests {
    private func video(_ tracks: [PageTextTrack]) -> PageVideo {
        PageVideo(id: "1", src: "https://e.com/v.mp4", tracks: tracks)
    }

    private let english = PageTextTrack(
        kind: "subtitles", label: "English", language: "en", src: "https://e.com/en.vtt")
    private let turkish = PageTextTrack(kind: "captions", label: "Türkçe", language: "tr", src: "https://e.com/tr.vtt")
    private let german = PageTextTrack(
        kind: "subtitles", label: "Deutsch", language: "de", src: "https://e.com/de.vtt", isDefault: true)

    @Test("Without the system setting and without a default track, subtitles start off")
    func offByDefault() {
        #expect(
            video([english, turkish]).startingSubtitleIndex(captionsAlwaysOn: false, preferredLanguages: ["tr"]) == nil)
    }

    @Test("Without the system setting, the page's default track starts")
    func pageDefaultStarts() {
        #expect(video([english, german]).startingSubtitleIndex(captionsAlwaysOn: false, preferredLanguages: []) == 1)
        #expect(
            video([english, german]).startingSubtitleIndex(captionsAlwaysOn: false, preferredLanguages: ["en"]) == 1,
            "the caption languages count only with the setting on")
    }

    @Test("A remembered Off keeps the page's default track off; a remembered language picks its track")
    func rememberedChoiceBeatsDefault() {
        let v = video([english, german])
        #expect(
            v.startingSubtitles(captionsAlwaysOn: false, preferredLanguages: [], remembered: .off, shownOnBegin: nil)
                == nil)
        #expect(
            v.startingSubtitles(
                captionsAlwaysOn: false, preferredLanguages: [], remembered: .track(0), shownOnBegin: nil) == 0)
        #expect(
            v.startingSubtitles(captionsAlwaysOn: false, preferredLanguages: [], remembered: nil, shownOnBegin: nil)
                == 1)
    }

    @Test("A track the page shows wins, setting or not")
    func pageChoiceWins() {
        var shown = english
        shown.showing = true
        let v = video([turkish, shown])
        #expect(v.startingSubtitleIndex(captionsAlwaysOn: true, preferredLanguages: ["tr"]) == 1)
        #expect(v.startingSubtitleIndex(captionsAlwaysOn: false, preferredLanguages: []) == 1)
    }

    @Test("With the setting on, the user's caption language comes first, matched on the language")
    func preferredLanguage() {
        let v = video([english, german, turkish])
        #expect(v.startingSubtitleIndex(captionsAlwaysOn: true, preferredLanguages: ["tr-TR", "en"]) == 2)
    }

    @Test("Then the page's default track, then the first")
    func defaultThenFirst() {
        #expect(
            video([english, german]).startingSubtitleIndex(captionsAlwaysOn: true, preferredLanguages: ["fr"]) == 1)
        #expect(video([english, turkish]).startingSubtitleIndex(captionsAlwaysOn: true, preferredLanguages: []) == 0)
    }

    @Test("A video without subtitle tracks stays without")
    func noTracks() {
        #expect(video([]).startingSubtitleIndex(captionsAlwaysOn: true, preferredLanguages: ["en"]) == nil)
    }

    @Test("The default flag is read from the page's JSON, and missing means false")
    func decodesDefault() throws {
        let json = #"[{"kind":"subtitles","isDefault":true},{"kind":"captions"}]"#
        let tracks = try JSONDecoder().decode([PageTextTrack].self, from: Data(json.utf8))
        #expect(tracks.map(\.isDefault) == [true, false])
    }
}

/// Many players give their video a source only when their own play button is pressed or the
/// video starts, so Play Video tries what a person would before it says there is nothing to play.
@Suite struct VideoActivationTests {
    @Test("A video with a source, or a blob: one, plays at once")
    func playsAtOnce() {
        #expect(
            VideoActivation.next(for: PageVideo(id: "1", src: "https://e.com/a.mp4"), primed: false, activated: false)
                == .play)
        #expect(
            VideoActivation.next(for: PageVideo(id: "1", src: "blob:https://e.com/1"), primed: false, activated: false)
                == .play)
    }

    @Test("A preload=none video without a source is primed first, then its play control is clicked, then it gives up")
    func primeThenActivate() {
        let lazy = PageVideo(id: "1", src: "", preload: "none")
        #expect(VideoActivation.next(for: lazy, primed: false, activated: false) == .prime)
        #expect(VideoActivation.next(for: lazy, primed: true, activated: false) == .activate)
        #expect(VideoActivation.next(for: lazy, primed: true, activated: true) == .giveUp)
    }

    @Test("Any other video without a source skips the priming and is clicked once")
    func activateOnce() {
        let empty = PageVideo(id: "1", src: "", preload: "metadata")
        #expect(VideoActivation.next(for: empty, primed: false, activated: false) == .activate)
        #expect(VideoActivation.next(for: empty, primed: false, activated: true) == .giveUp)
    }

    @Test("The preload attribute is read from the page's JSON, and missing means empty")
    func decodesPreload() throws {
        let video = try JSONDecoder().decode(PageVideo.self, from: Data(#"{"id":"1","src":"","preload":"none"}"#.utf8))
        #expect(video.preload == "none")
        #expect(try JSONDecoder().decode(PageVideo.self, from: Data(#"{"id":"1"}"#.utf8)).preload == "")
    }
}

/// Players that draw captions themselves hide the video's text tracks, so no track shows; their
/// captions button is the only sign the user turned captions on, and the native player should
/// keep them on.
@Suite struct PageCaptionsTests {
    private let tracks = [
        PageTextTrack(kind: "subtitles", label: "English", language: "en", src: "https://e.com/en.vtt"),
        PageTextTrack(kind: "subtitles", label: "Türkçe", language: "tr", src: "https://e.com/tr.vtt"),
    ]

    @Test("Captions on in the page's own button start the first track, with the system setting off")
    func pageButtonOn() {
        let video = PageVideo(id: "1", src: "https://e.com/a.mp4", tracks: tracks, pageCaptionsOn: true)
        #expect(video.startingSubtitleIndex(captionsAlwaysOn: false, preferredLanguages: []) == 0)
    }

    @Test("A track the page shows still wins over the button")
    func showingWins() {
        var shown = tracks
        shown[1].showing = true
        let video = PageVideo(id: "1", src: "https://e.com/a.mp4", tracks: shown, pageCaptionsOn: true)
        #expect(video.startingSubtitleIndex(captionsAlwaysOn: false, preferredLanguages: []) == 1)
    }

    @Test("Button off, or no tracks to show: subtitles stay off")
    func offOrNothing() {
        #expect(
            PageVideo(id: "1", src: "https://e.com/a.mp4", tracks: tracks)
                .startingSubtitleIndex(captionsAlwaysOn: false, preferredLanguages: []) == nil)
        #expect(
            PageVideo(id: "1", src: "https://e.com/a.mp4", pageCaptionsOn: true)
                .startingSubtitleIndex(captionsAlwaysOn: false, preferredLanguages: []) == nil)
    }

    @Test("The page's answer is read from its JSON, and missing means off")
    func decodes() throws {
        let on = try JSONDecoder().decode(PageVideo.self, from: Data(#"{"id":"1","pageCaptionsOn":true}"#.utf8))
        #expect(on.pageCaptionsOn)
        #expect(try !JSONDecoder().decode(PageVideo.self, from: Data(#"{"id":"1"}"#.utf8)).pageCaptionsOn)
    }

    @Test("The selector names the usual captions-on classes and YouTube's pressed button")
    func selector() {
        for part in [
            "subtitles-button--enabled", "captions-on", "subtitles-on", #".ytp-subtitles-button[aria-pressed="true"]"#,
        ] {
            #expect(PageVideo.pageCaptionsSelector.contains(part))
        }
    }
}
