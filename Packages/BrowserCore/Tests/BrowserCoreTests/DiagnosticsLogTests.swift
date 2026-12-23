import BrowserCore
import Foundation
import Testing

/// The diagnostics log is read off the TV with devicectl, so it must stay small, stay one event per line,
/// and never hold what a private tab visited or what a query string carried.
@Suite struct DiagnosticsLogTests {
    private let date = Date(timeIntervalSince1970: 1_793_000_000)

    @Test("A private tab's page is never written, not even its host")
    func privateTabsLeaveNoAddress() {
        let line = DiagnosticsLog.page(URL(string: "https://secret.example/account?id=7"), isPrivate: true)
        #expect(line == "(private tab)")
        #expect(!line.contains("secret"))
    }

    @Test("A normal tab's page keeps scheme, host, port and path, never the query or fragment")
    func normalTabsLoseQueryAndFragment() {
        #expect(
            DiagnosticsLog.page(URL(string: "https://www.google.com/search?q=my+symptoms#top"), isPrivate: false)
                == "https://www.google.com/search")
        #expect(
            DiagnosticsLog.page(URL(string: "http://127.0.0.1:8000/signin?token=abc"), isPrivate: false)
                == "http://127.0.0.1:8000/signin")
        #expect(DiagnosticsLog.page(nil, isPrivate: false) == "-")
    }

    @Test("A private tab's line names no script, and no text of a system error, which can hold the host")
    func privateTabsLeaveNoNames() {
        #expect(DiagnosticsLog.addOn(.userscript, "Shop Helper", isPrivate: false) == "Userscript Shop Helper")
        #expect(DiagnosticsLog.addOn(.addOnExtension, "Shop Helper", isPrivate: false) == "Extension Shop Helper")
        for kind in [DiagnosticsLog.AddOnKind.userscript, .addOnExtension] {
            #expect(!DiagnosticsLog.addOn(kind, "Shop Helper", isPrivate: true).contains("Shop"))
        }
        let error = NSError(
            domain: NSURLErrorDomain, code: NSURLErrorServerCertificateUntrusted,
            userInfo: [NSLocalizedDescriptionKey: "a server that is pretending to be “secret.example”"])
        #expect(DiagnosticsLog.failure(error, isPrivate: true) == "NSURLErrorDomain -1202")
        #expect(DiagnosticsLog.failure(error, isPrivate: false).contains("secret.example"))
    }

    @Test("Every event is one line, so the file reads and greps line by line")
    func oneLinePerEvent() {
        let line = DiagnosticsLog.line(.navigation, "first\nsecond\r\nthird", at: date)
        #expect(line.hasSuffix("\n"))
        #expect(line.dropLast().contains("\n") == false)
        #expect(line.contains(" navigation first second  third"))
    }

    @Test("A runaway message is cut")
    func longMessagesAreCut() {
        let line = DiagnosticsLog.line(.engine, String(repeating: "x", count: 10_000), at: date)
        #expect(line.count < DiagnosticsLog.maxMessageLength + 60)
    }

    @Test("The file rotates before it would pass its cap, and never while empty")
    func rotation() {
        #expect(!DiagnosticsLog.shouldRotate(currentBytes: 0, adding: 500_000))
        #expect(!DiagnosticsLog.shouldRotate(currentBytes: DiagnosticsLog.maxFileBytes - 100, adding: 100))
        #expect(DiagnosticsLog.shouldRotate(currentBytes: DiagnosticsLog.maxFileBytes - 100, adding: 101))
    }

    // MARK: Captured streams (C48)

    private func capture(_ addresses: [(String, CapturedStream.Kind)]) -> StreamCapture {
        var capture = StreamCapture()
        for (offset, (address, kind)) in addresses.enumerated() {
            capture.record(CapturedStream(url: URL(string: address)!, kind: kind, date: date + Double(offset * 10)))
        }
        return capture
    }

    @Test("A stream keeps its host and short path segments, never its query or a token in its path")
    func streamAddressLosesTokens() {
        #expect(
            DiagnosticsLog.stream(URL(string: "https://cdn.example/hls/v1/master.m3u8?token=abc&exp=9")!)
                == "https://cdn.example/hls/v1/master.m3u8")
        // A signed path (seen on a film site's stream, 2026-12-18: a 43-character segment).
        #expect(
            DiagnosticsLog.stream(
                URL(string: "https://s3.media.example/Xk29fj3kd9sdf0sdQpLm7vB2nC8xZ4wR6tY1uI5oP0a/index.txt")!)
                == "https://s3.media.example/…/index.txt")
        // A film's title as its file name says what was watched.
        #expect(
            DiagnosticsLog.stream(URL(string: "http://127.0.0.1:8000/films/the-long-title-of-a-film-2024.mp4")!)
                == "http://127.0.0.1:8000/films/….mp4")
        // Parameters inside the path (`;`, `=`, `,`) and an extension that is no extension.
        #expect(
            DiagnosticsLog.stream(URL(string: "https://a.example/hls/key=7f3a/seg;jsessionid=1/v.m3u8")!)
                == "https://a.example/hls/…/…/v.m3u8")
        #expect(
            DiagnosticsLog.stream(URL(string: "https://a.example/p/a.Xk29fj3kd9sdf0sd")!) == "https://a.example/p/…")
    }

    @Test("The streams line names the newest three, newest first, and how many the tab has")
    func streamsLineNewestFirst() {
        let streams = capture([
            ("https://a.example/one.mp4", .progressive), ("https://b.example/hls/master.m3u8", .manifest),
            ("https://c.example/dash/manifest.mpd", .dash), ("https://d.example/v.mp4?sig=secret", .element),
        ])
        let line = DiagnosticsLog.streams(streams, isPrivate: false)
        #expect(
            line
                == "Captured streams: 4, newest first element https://d.example/v.mp4, "
                + "dash https://c.example/dash/manifest.mpd, manifest https://b.example/hls/master.m3u8")
        #expect(!line.contains("secret"))
        #expect(streams.recent(2).map(\.url.host) == ["d.example", "c.example"])
        #expect(DiagnosticsLog.streams(StreamCapture(), isPrivate: false) == "Captured streams: none")
    }

    @Test("A private tab's streams are never named, as its page is not")
    func privateTabStreamsLeaveNoAddress() {
        let line = DiagnosticsLog.streams(capture([("https://secret.example/v.m3u8", .manifest)]), isPrivate: true)
        #expect(line == "Captured streams: (private tab)")
        #expect(!DiagnosticsReader.namesAddress(line))
    }

    @Test("The streams line carries its profile's tag, so another profile's phone sees no stream host")
    func streamsLineIsRedactedForOtherProfiles() {
        let streams = capture([
            ("https://a.example/hls/master.m3u8", .manifest),
            ("https://s1.media.example/Xk29fj3kd9sdf0sdQpLm7vB2/index.txt", .manifest),
            ("https://cdn.example/v.mp4", .progressive),
        ])
        let message = DiagnosticsLog.streams(streams, isPrivate: false)
        // Each address is one whole word the reader finds, the comma after it left outside.
        let hidden = DiagnosticsReader.replacingAddresses(in: message, with: "(another profile)")
        #expect(!hidden.contains("example"))
        #expect(hidden.contains("manifest (another profile), manifest (another profile)"))
        #expect(DiagnosticsLog.line(.video, message, at: date, profile: 2).contains(" video [profile 2] Captured"))
    }
}
