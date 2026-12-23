import BrowserCore
import Foundation
import Testing

/// Video Streams (C20): on a page that loaded an ad, a trailer and the film, the browser's own pick
/// (the newest stream) can be the ad. The chooser must put the film first, leave the ad out, and
/// show one row per film however many playlists of it the page loaded.
@Suite struct StreamChooserTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    private func stream(_ address: String, _ kind: CapturedStream.Kind = .manifest, at seconds: TimeInterval)
        throws -> CapturedStream
    {
        CapturedStream(url: try #require(URL(string: address)), kind: kind, date: start.addingTimeInterval(seconds))
    }

    private func details(_ pairs: [(CapturedStream, StreamDetails)]) -> [URL: StreamDetails] {
        Dictionary(uniqueKeysWithValues: pairs.map { ($0.0.url, $0.1) })
    }

    @Test("The film comes first, the trailer after it, and the pre-roll the page loaded last is left out")
    func longestFirstWithoutThePreroll() throws {
        let film = try stream("https://media.example/film/master.m3u8?token=a", at: 0)
        let trailer = try stream("https://media.example/trailer/index.m3u8", at: 1)
        let preroll = try stream("https://ads.example/preroll/index.m3u8", at: 5)
        var capture = StreamCapture()
        for entry in [film, trailer, preroll] { capture.record(entry) }
        // What the browser plays by itself: the first playlist of the newest burst, the ad's.
        #expect(capture.preferred?.url == preroll.url)
        let choices = StreamChooser.choices(
            StreamChooser.candidates(capture),
            details: details([
                (film, StreamDetails(duration: 5400, width: 1280, height: 720)),
                (trailer, StreamDetails(duration: 120)),
                (preroll, StreamDetails(duration: 8)),
            ]), playing: nil)
        #expect(choices.map(\.stream.url) == [film.url, trailer.url])
    }

    @Test("A clip of exactly the pre-roll length is left out; a second longer is offered")
    func shortClipBoundary() throws {
        let clip = try stream("https://a.example/clip.m3u8", at: 0)
        let longer = try stream("https://b.example/longer.m3u8", at: 1)
        let choices = StreamChooser.choices(
            [clip, longer],
            details: details([
                (clip, StreamDetails(duration: NativeOnPlay.shortClip)),
                (longer, StreamDetails(duration: NativeOnPlay.shortClip + 1)),
            ]), playing: nil)
        #expect(choices.map(\.stream.url) == [longer.url])
    }

    @Test("The stream playing now stays listed and marked, even a short one: the viewer sees they are on the ad")
    func playingShortClipStays() throws {
        let film = try stream("https://media.example/film.m3u8", at: 0)
        let preroll = try stream("https://ads.example/ad.m3u8", at: 4)
        let choices = StreamChooser.choices(
            [preroll, film],
            details: details([(film, StreamDetails(duration: 5400)), (preroll, StreamDetails(duration: 6))]),
            playing: preroll.url)
        #expect(choices.map(\.stream.url) == [film.url, preroll.url])
        #expect(choices.map(\.isPlaying) == [false, true])
    }

    @Test("A master playlist, its variants and its audio are one row, the master; another host's copy is its own")
    func oneRowPerFilm() throws {
        let master = try stream("https://media.example/f/master.m3u8", at: 0)
        let video = try stream("https://media.example/f/720/index.m3u8", at: 0.2)
        let audio = try stream("https://media.example/f/audio/index.m3u8", at: 0.3)
        // A variant asked for again later moves to the end of the capture with its new time.
        let mirror = try stream("https://mirror.example/f/master.m3u8", at: 9)
        let choices = StreamChooser.choices(
            [mirror, audio, video, master],
            details: details([
                (master, StreamDetails(duration: 5400.0, width: 1920, height: 1080)),
                (video, StreamDetails(duration: 5400.2, width: 1280, height: 720)),
                (audio, StreamDetails(duration: 5399.9)),
                (mirror, StreamDetails(duration: 5400.0)),
            ]), playing: nil)
        // Two rows of the same length: the order between them is the newer first.
        #expect(choices.map(\.stream.url) == [mirror.url, master.url])
    }

    @Test("When the player plays a variant, its row is the variant, so Playing now is true of the row")
    func playingVariantIsTheRow() throws {
        let master = try stream("https://media.example/f/master.m3u8", at: 0)
        let variant = try stream("https://media.example/f/720/index.m3u8", at: 0.2)
        let choices = StreamChooser.choices(
            [variant, master],
            details: details([(master, StreamDetails(duration: 5400)), (variant, StreamDetails(duration: 5400))]),
            playing: variant.url)
        #expect(choices.map(\.stream.url) == [variant.url])
        #expect(choices.first?.isPlaying == true)
    }

    @Test("A live stream comes first; a stream that could not be read comes last but stays, newest first")
    func liveAndUnknown() throws {
        let film = try stream("https://media.example/film.m3u8", at: 0)
        let live = try stream("https://tv.example/live.m3u8", at: 1)
        let unread1 = try stream("https://a.example/one.mp4", .progressive, at: 2)
        let unread2 = try stream("https://b.example/two.mp4", .progressive, at: 3)
        let choices = StreamChooser.choices(
            [unread2, unread1, live, film],
            details: details([(film, StreamDetails(duration: 5400)), (live, StreamDetails(isLive: true))]),
            playing: nil)
        #expect(choices.map(\.stream.url) == [live.url, film.url, unread2.url, unread1.url])
    }

    @Test("Candidates: newest first, each address once, DASH too, at most the read limit")
    func candidates() throws {
        var capture = StreamCapture()
        capture.record(try stream("https://e.example/film.m3u8", .element, at: 1))
        // The same address fetched by the player's script as well.
        capture.record(try stream("https://e.example/film.m3u8", .manifest, at: 1.1))
        for index in 0..<20 {
            capture.record(try stream("https://ads.example/\(index).mp4", .progressive, at: 2 + Double(index)))
        }
        let found = StreamChooser.candidates(capture)
        #expect(found.count == StreamChooser.readLimit)
        #expect(found.first?.url.lastPathComponent == "19.mp4")
        #expect(Set(found.map(\.url)).count == found.count)
        capture.record(try stream("https://e.example/a.mpd", .dash, at: 30))
        #expect(StreamChooser.candidates(capture).first?.kind == .dash)
    }

    @Test("The chooser is offered for two streams, or one besides the one playing; not for one")
    func offered() throws {
        var capture = StreamCapture()
        let film = try stream("https://e.example/film.m3u8", at: 0)
        capture.record(film)
        #expect(!StreamChooser.offers(capture))
        #expect(!StreamChooser.offers(capture, playing: film.url))
        #expect(StreamChooser.offers(capture, playing: URL(string: "https://e.example/own.mp4")))
        capture.record(try stream("https://e.example/trailer.m3u8", at: 2))
        #expect(StreamChooser.offers(capture))
    }

    /// A site that offers a film both ways loads both manifests: one row, and the one AVFoundation
    /// plays by itself.
    @Test("The same film in HLS and DASH is one row, HLS, unless the DASH one plays now")
    func sameFilmBothWays() throws {
        let dash = try stream("https://e.example/film.mpd", .dash, at: 0)
        let hls = try stream("https://e.example/film.m3u8", at: 1)
        let details = [dash.url: StreamDetails(duration: 5400), hls.url: StreamDetails(duration: 5400.2)]
        let idle = StreamChooser.choices([hls, dash], details: details, playing: nil)
        #expect(idle.map(\.stream.url) == [hls.url])
        let playing = StreamChooser.choices([hls, dash], details: details, playing: dash.url)
        #expect(playing.map(\.stream.url) == [dash.url])
    }

    @Test("A row shows the host alone: the path and query of a stream's address can carry a token")
    func hostOnly() throws {
        let choice = StreamChoice(
            stream: try stream("https://www.media.example/f/master.m3u8?token=secret&exp=1", at: 0),
            details: StreamDetails(), isPlaying: false)
        #expect(choice.host == "media.example")
    }

    @Test(
        "A picture size is named as a TV names it, by its width, so a cropped film still reads 1080p",
        arguments: [
            (3840, 2160, "4K"), (1920, 1080, "1080p"), (1920, 800, "1080p"), (1280, 720, "720p"),
            (960, 540, "540p"),
        ])
    func resolutionNames(width: Int, height: Int, name: String) {
        #expect(StreamDetails(width: width, height: height).resolutionName == name)
    }

    @Test("No size, no name")
    func noResolution() {
        #expect(StreamDetails(duration: 60).resolutionName == nil)
    }
}
