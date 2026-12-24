import BrowserCore
import Foundation
import Testing

/// A video whose source is `blob:` has no address AVPlayer can open, but the page fetched the
/// stream that fills it. The browser keeps those addresses per tab and plays the right one: the
/// master playlist rather than a variant or a segment, and a DASH manifest only when nothing AVPlayer can
/// play.
@Suite struct StreamCaptureTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    private func message(_ url: String, _ kind: String) -> [String: Any] { ["url": url, "kind": kind] }

    @Test(
        "Requests count by the extension of their path; segments and other files do not",
        arguments: [
            ("https://cdn.example.com/hls/master.m3u8?token=a", CapturedStream.Kind?.some(.manifest)),
            ("https://cdn.example.com/dash/manifest.MPD", .some(.dash)),
            ("https://cdn.example.com/v/movie.mp4", .some(.progressive)),
            ("https://cdn.example.com/v/clip.m4v", .some(.progressive)),
            ("https://cdn.example.com/v/clip.mov#t=3", .some(.progressive)),
            ("https://cdn.example.com/hls/seg-001.ts", nil),
            ("https://cdn.example.com/hls/seg-001.m4s", nil),
            ("https://cdn.example.com/hls/audio.aac", nil),
            ("https://cdn.example.com/hls/subs.vtt", nil),
            ("https://cdn.example.com/hls/key.key", nil),
            ("https://cdn.example.com/api/player?file=movie.mp4", nil),
            ("ftp://cdn.example.com/movie.mp4", nil),
        ])
    func requestKinds(url: String, kind: CapturedStream.Kind?) throws {
        #expect(StreamCapture.requestKind(try #require(URL(string: url))) == kind)
    }

    @Test("A message names an http(s) address and where it came from; anything else is dropped")
    func messages() {
        var capture = StreamCapture()
        let added1 = capture.record(message: message("https://e.com/a.m3u8", "request"), frameHost: "e.com", at: start)
        #expect(added1)
        let added2 = capture.record(message: message("https://e.com/movie", "element"), frameHost: "e.com", at: start)
        #expect(added2)
        let added3 = capture.record(message: message("https://e.com/seg.ts", "request"), frameHost: "e.com", at: start)
        #expect(!added3)
        let added4 = capture.record(message: message("blob:https://e.com/1", "element"), frameHost: "e.com", at: start)
        #expect(!added4)
        let added5 = capture.record(message: message("https://e.com/a.mp4", "other"), frameHost: "e.com", at: start)
        #expect(!added5)
        let added6 = capture.record(message: "https://e.com/a.mp4", frameHost: "e.com", at: start)
        #expect(!added6)
        #expect(capture.entries.map(\.kind) == [.manifest, .element])
        #expect(capture.entries.first?.frameHost == "e.com")
    }

    @Test("A stream keeps the frame that loaded it, so the player can send that frame's Referer, as the frame did")
    func frameOfAStream() throws {
        var capture = StreamCapture()
        let frame = try #require(URL(string: "https://media-b.example/embed/abc"))
        capture.record(
            message: message("https://s230.media-b.example/hls/master.m3u8", "element"), frameHost: "media-b.example",
            frameURL: frame, at: start)
        #expect(capture.preferred?.frameURL == frame)
        // The main frame's streams carry none: the tab's page is their document.
        capture.record(message: message("https://e.com/b.mp4", "element"), frameHost: "e.com", at: at(1))
        #expect(capture.preferred?.frameURL == nil)
    }

    @Test("The same load within a second is one entry; a later one moves to the end")
    func repeats() throws {
        var capture = StreamCapture()
        let a = try #require(URL(string: "https://e.com/a.m3u8"))
        let b = try #require(URL(string: "https://e.com/b.m3u8"))
        let added7 = capture.record(CapturedStream(url: a, kind: .manifest, date: at(0)))
        #expect(added7)
        let added8 = capture.record(CapturedStream(url: a, kind: .manifest, date: at(0.5)))
        #expect(!added8)
        let added9 = capture.record(CapturedStream(url: b, kind: .manifest, date: at(0.6)))
        #expect(added9)
        let added10 = capture.record(CapturedStream(url: a, kind: .manifest, date: at(2)))
        #expect(added10)
        #expect(capture.entries.map(\.url) == [b, a])
    }

    @Test("A tab keeps the newest 50 addresses, and a navigation clears them")
    func capacityAndClear() throws {
        var capture = StreamCapture()
        for index in 0..<60 {
            let url = try #require(URL(string: "https://e.com/\(index).mp4"))
            capture.record(CapturedStream(url: url, kind: .progressive, date: at(Double(index))))
        }
        #expect(capture.entries.count == StreamCapture.capacity)
        #expect(capture.entries.first?.url.lastPathComponent == "10.mp4")
        capture.clear()
        #expect(capture.entries.isEmpty)
        #expect(capture.preferred == nil)
    }

    @Test("A <video> source wins over every request")
    func elementFirst() throws {
        var capture = StreamCapture()
        capture.record(message: message("https://e.com/movie.mp4", "element"), frameHost: "", at: at(0))
        capture.record(message: message("https://e.com/master.m3u8", "request"), frameHost: "", at: at(1))
        #expect(capture.preferred?.url.absoluteString == "https://e.com/movie.mp4")
    }

    @Test("Of the newest burst of manifests, the first (the master playlist) plays, not a variant")
    func masterOfNewestBurst() {
        var capture = StreamCapture()
        // An older video's playlists, then the current one's master and its variants.
        capture.record(message: message("https://e.com/old/master.m3u8", "request"), frameHost: "", at: at(0))
        capture.record(message: message("https://e.com/new/master.m3u8", "request"), frameHost: "", at: at(10))
        capture.record(message: message("https://e.com/new/720p.m3u8", "request"), frameHost: "", at: at(11))
        capture.record(message: message("https://e.com/new/audio.m3u8", "request"), frameHost: "", at: at(12.5))
        capture.record(message: message("https://e.com/new/movie.mp4", "request"), frameHost: "", at: at(13))
        #expect(capture.preferred?.url.absoluteString == "https://e.com/new/master.m3u8")
    }

    @Test("Without a source or a manifest the newest whole file plays; a DASH manifest only when nothing else came")
    func progressiveThenNothing() {
        var capture = StreamCapture()
        capture.record(message: message("https://e.com/manifest.mpd", "request"), frameHost: "", at: at(0))
        #expect(capture.preferred?.kind == .dash)
        capture.record(message: message("https://e.com/a.mp4", "request"), frameHost: "", at: at(1))
        capture.record(message: message("https://e.com/b.mp4", "request"), frameHost: "", at: at(2))
        capture.record(message: message("https://e.com/manifest2.mpd", "request"), frameHost: "", at: at(3))
        #expect(capture.preferred?.url.absoluteString == "https://e.com/b.mp4")
    }

    @Test("The player takes the video's own address first, then a captured stream, then the page's enlarged video")
    func playbackSource() throws {
        let own = PageVideo(id: "1", src: "https://e.com/own.mp4")
        let blob = PageVideo(id: "1", src: "blob:https://e.com/9")
        let empty = PageVideo(id: "1", src: "")
        let stream = CapturedStream(
            url: try #require(URL(string: "https://e.com/m.m3u8")), kind: .manifest, date: start)
        let dash = CapturedStream(url: try #require(URL(string: "https://e.com/m.mpd")), kind: .dash, date: start)
        #expect(
            StreamCapture.source(for: own, captured: stream)
                == .video(try #require(URL(string: "https://e.com/own.mp4"))))
        #expect(StreamCapture.source(for: blob, captured: stream) == .stream(stream))
        #expect(StreamCapture.source(for: empty, captured: stream) == .stream(stream))
        #expect(StreamCapture.source(for: nil, captured: stream) == .stream(stream))
        #expect(StreamCapture.source(for: blob, captured: nil) == .inPage)
        #expect(StreamCapture.source(for: blob, captured: dash) == .stream(dash))
        #expect(StreamCapture.source(for: empty, captured: nil) == .unavailable)
        #expect(StreamCapture.source(for: nil, captured: nil) == .unavailable)
        // A protected video's captured manifest is protected too: the page plays it.
        let protected = PageVideo(id: "4", src: "blob:https://e.com/9", isEncrypted: true)
        #expect(StreamCapture.source(for: protected, captured: stream) == .inPage)
    }

    // MARK: A fresh address from the page (the native player's recovery, freshLink)

    private func stream(_ url: String, _ kind: CapturedStream.Kind, _ host: String = "e.com", at second: TimeInterval)
        -> CapturedStream
    {
        CapturedStream(
            url: URL(string: url) ?? URL(fileURLWithPath: "/"), kind: kind, frameHost: host, date: at(second))
    }

    @Test("Only what the page loaded after the player asked is fresh")
    func freshOnlyAfterAsking() {
        var capture = StreamCapture()
        _ = capture.record(stream("https://e.com/old.m3u8", .manifest, at: 0))
        #expect(capture.fresh(since: at(5), now: at(20)) == nil)
        _ = capture.record(stream("https://e.com/new.m3u8?t=2", .manifest, at: 6))
        #expect(capture.fresh(since: at(5), now: at(8))?.url.absoluteString == "https://e.com/new.m3u8?t=2")
    }

    @Test("A video element's source is taken at once; manifests wait until the burst settles")
    func freshSettles() {
        var capture = StreamCapture()
        _ = capture.record(stream("https://e.com/master.m3u8", .manifest, at: 6))
        _ = capture.record(stream("https://e.com/720.m3u8", .manifest, at: 6.4))
        // The variant came 0.3 s ago: more may follow.
        #expect(capture.fresh(since: at(5), now: at(6.7)) == nil)
        // Settled: the burst's first manifest, the master playlist.
        #expect(capture.fresh(since: at(5), now: at(7.5))?.url.absoluteString == "https://e.com/master.m3u8")
        _ = capture.record(stream("https://e.com/film.mp4", .element, at: 7.6))
        #expect(capture.fresh(since: at(5), now: at(7.6))?.kind == .element)
    }

    @Test(
        "A stream no page named goes by its file and its site, or by its site alone",
        arguments: [
            ("https://www.cdn.example/films/My%20Film.mp4?token=secret", "My Film.mp4", "cdn.example"),
            ("https://cdn.example/live/master.m3u8", "master.m3u8", "cdn.example"),
            ("https://cdn.example/", "cdn.example", nil), ("https://cdn.example", "cdn.example", nil),
        ] as [(String, String, String?)])
    func names(address: String, title: String, site: String?) throws {
        let names = CapturedStream.names(for: try #require(URL(string: address)))
        #expect(names.title == title)
        #expect(names.site == site)
    }

    @Test("A reloaded frame's own captures count, not another frame's; DASH only when nothing else came")
    func freshFromItsFrame() {
        var capture = StreamCapture()
        _ = capture.record(stream("https://ads.example/ad.m3u8", .manifest, "ads.example", at: 6))
        _ = capture.record(stream("https://player.example/x.mpd", .dash, "player.example", at: 6))
        #expect(capture.fresh(since: at(5), frameHost: "player.example", now: at(9))?.kind == .dash)
        _ = capture.record(stream("https://cdn.example/x.m3u8", .manifest, "player.example", at: 7))
        #expect(
            capture.fresh(since: at(5), frameHost: "player.example", now: at(9))?.url.host() == "cdn.example")
    }
}
