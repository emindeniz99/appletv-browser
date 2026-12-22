import BrowserCore
import Foundation
import Testing

/// A page's playlist decides what the native player loads after the first address. Left to
/// AVFoundation, a playlist could make the player read `file:` and `data:` playlists, keys and
/// initialization sections (docs/bugs/2026-12-04-playlist-file-addresses.md). The browser loads
/// every playlist itself and rewrites it, so each address comes back through its loader as an
/// absolute http(s) address, and anything else is refused. These inputs are hostile on purpose:
/// any address that survives the rewrite in another form is one AVFoundation would load alone.
@Suite struct PlaylistRewriteTests {
    private let base = URL(string: "https://cdn.example/videos/film/master.m3u8?token=abc")

    private func rewrite(_ text: String, base: URL? = nil) throws -> PlaylistRewrite.Result {
        let base = try #require(base ?? self.base)
        return try PlaylistRewrite.rewrite(Data(text.utf8), base: base)
    }

    /// Every address in the rewritten text: the URI lines and the URI attributes.
    private func addresses(_ text: String) -> [String] {
        text.split(separator: "\n").flatMap { line -> [String] in
            if !line.hasPrefix("#") { return line.isEmpty ? [] : [String(line)] }
            return line.components(separatedBy: "URI=\"").dropFirst().compactMap { $0.split(separator: "\"").first }
                .map(String.init)
        }
    }

    /// The loader's own scheme for each address, or refused: never an address AVFoundation would
    /// load without the loader.
    private func expectOnlyLoaderAddresses(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) {
        for address in addresses(text) {
            let url = URL(string: address)
            let isLoader = url.flatMap(MediaLoaderAddress.original(of:)) != nil
            #expect(
                isLoader || address == MediaLoaderAddress.refused?.absoluteString,
                "AVFoundation would load \(address) by itself", sourceLocation: sourceLocation)
        }
    }

    @Test("A master's variants, renditions and I-frame playlists come back to the loader as playlists")
    func master() throws {
        let result = try rewrite(
            """
            #EXTM3U
            #EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",NAME="English, CC",LANGUAGE="en",URI="subs/en.m3u8"
            #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Main",DEFAULT=YES
            #EXT-X-I-FRAME-STREAM-INF:BANDWIDTH=8000,URI="/iframes.m3u8"
            #EXT-X-STREAM-INF:BANDWIDTH=200000,CODECS="avc1.64001f,mp4a.40.2",SUBTITLES="s",AUDIO="a"
            720p/index.m3u8?sig=1
            #EXT-X-STREAM-INF:BANDWIDTH=100000
            https://other.example/360p.m3u8
            """)
        #expect(result.isMaster)
        #expect(result.refused.isEmpty)
        let found = addresses(result.text).compactMap { URL(string: $0).flatMap(MediaLoaderAddress.original(of:)) }
        #expect(
            found.map(\.url.absoluteString) == [
                "https://cdn.example/videos/film/subs/en.m3u8", "https://cdn.example/iframes.m3u8",
                "https://cdn.example/videos/film/720p/index.m3u8?sig=1", "https://other.example/360p.m3u8",
            ])
        #expect(found.allSatisfy { $0.kind == .playlist })
        // An attribute with a comma inside its quotes and one without a URI are kept as they were.
        #expect(result.text.contains(#"NAME="English, CC""#))
        #expect(result.text.contains(#"#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Main",DEFAULT=YES"#))
    }

    @Test("A media playlist's segments are segments; keys, initialization sections and parts come back too")
    func media() throws {
        let result = try rewrite(
            """
            #EXTM3U
            #EXT-X-TARGETDURATION:6
            #EXT-X-MAP:URI="init.mp4",BYTERANGE="720@0"
            #EXT-X-KEY:METHOD=AES-128,URI="https://keys.example/k?id=1",IV=0x0123
            #EXTINF:6.0,
            seg0.m4s
            #EXT-X-PART:DURATION=1.0,URI="part1.m4s"
            #EXT-X-PRELOAD-HINT:TYPE=PART,URI="part2.m4s"
            #EXT-X-PRELOAD-HINT:TYPE=MAP,URI="init2.mp4"
            #EXT-X-RENDITION-REPORT:URI="../720p/index.m3u8",LAST-MSN=4
            """)
        #expect(!result.isMaster)
        let kinds = addresses(result.text).compactMap { URL(string: $0).flatMap(MediaLoaderAddress.original(of:)) }
            .map { "\($0.kind.rawValue) \($0.url.lastPathComponent)" }
        #expect(
            kinds == [
                "resource init.mp4", "resource k", "segment seg0.m4s", "segment part1.m4s", "segment part2.m4s",
                "resource init2.mp4", "playlist index.m3u8",
            ])
        #expect(result.text.contains(#"BYTERANGE="720@0""#))
        #expect(result.text.contains("IV=0x0123"))
    }

    @Test(
        "Anything but an http(s) address is refused, whatever tag names it",
        arguments: [
            ("file:///private/var/mobile/variant.m3u8", "file"),
            ("data:application/vnd.apple.mpegurl;base64,I0VYVE0zVQ==", "data"),
            ("skd://key", "skd"), ("javascript:alert(1)", "other scheme"), ("https:no-host", "unreadable"),
            ("https://", "unreadable"), ("http://192.0.2.1/a", "http from https"),
            ("{$undefined}/seg.ts", "unreadable"),
        ])
    func refused(address: String, reason: String) throws {
        let master = try rewrite(
            """
            #EXTM3U
            #EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",NAME="x",URI="\(address)"
            #EXT-X-STREAM-INF:BANDWIDTH=1
            \(address)
            """)
        #expect(master.refused == [reason, reason])
        expectOnlyLoaderAddresses(master.text)
        #expect(!master.text.contains(address))
        let media = try rewrite(
            """
            #EXTM3U
            #EXT-X-TARGETDURATION:6
            #EXT-X-KEY:METHOD=AES-128,URI="\(address)"
            #EXT-X-MAP:URI="\(address)"
            #EXTINF:6,
            \(address)
            """)
        #expect(media.refused == [reason, reason, reason])
        expectOnlyLoaderAddresses(media.text)
    }

    /// Old sites list plain http pieces in an https stream, and refusing them broke those videos
    /// (owner, 2026-12-05). Playing them over http would send the stream's Referer (the page's
    /// address) and its cookies in clear: AVFoundation adds the asset's Referer to every segment
    /// it fetches after the loader's redirect. So they are upgraded to https, as Safari, Firefox and
    /// Chrome upgrade mixed video, and never fetched over http
    /// (docs/research/2026-12-05-mixed-content-in-streams.md).
    @Test("From an https playlist, plain http is upgraded to https for every kind of address; never left http")
    func mixedContentIsUpgraded() throws {
        let master = try rewrite(
            """
            #EXTM3U
            #EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",NAME="x",URI="http://cdn.example/subs.m3u8"
            #EXT-X-STREAM-INF:BANDWIDTH=1
            http://old.example:8080/v.m3u8?sig=1
            """)
        #expect(master.refused.isEmpty)
        #expect(master.upgraded == 2)
        let variants = addresses(master.text).compactMap { URL(string: $0).flatMap(MediaLoaderAddress.original(of:)) }
        #expect(
            variants.map(\.url.absoluteString) == [
                "https://cdn.example/subs.m3u8", "https://old.example:8080/v.m3u8?sig=1",
            ])
        let media = try rewrite(
            """
            #EXTM3U
            #EXT-X-TARGETDURATION:6
            #EXT-X-KEY:METHOD=AES-128,URI="http://keys.example/k"
            #EXT-X-MAP:URI="http://cdn.example:80/init.mp4"
            #EXTINF:6,
            http://segments.example/seg0.ts
            """)
        #expect(media.refused.isEmpty)
        let found = addresses(media.text).compactMap { URL(string: $0).flatMap(MediaLoaderAddress.original(of:)) }
        // Port 80 is http's: the upgraded address goes to https's own port.
        #expect(
            found.map(\.url.absoluteString) == [
                "https://keys.example/k", "https://cdn.example/init.mp4", "https://segments.example/seg0.ts",
            ])
        #expect(found.map(\.kind) == [.resource, .resource, .segment])
        #expect(!media.text.contains("-http:"), "an http address reached AVFoundation: \(media.text)")
    }

    @Test(
        "An http address whose host is an IP address is refused from an https playlist, as browsers block it",
        arguments: ["http://192.0.2.7/seg.ts", "http://[2001:db8::1]/seg.ts", "http://192.0.2.7:8080/seg.ts"])
    func mixedContentToAnAddressIsRefused(address: String) throws {
        let media = try rewrite("#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXTINF:6,\n\(address)\n")
        #expect(media.refused == ["http from https"])
        #expect(media.upgraded == 0)
        expectOnlyLoaderAddresses(media.text)
    }

    @Test("From an http playlist, http stays http and https stays https: there is nothing to keep secure")
    func plainPlaylistKeepsSchemes() throws {
        let fromHTTP = try rewrite(
            "#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXTINF:6,\nhttp://cdn.example/a.ts\n#EXTINF:6,\nhttps://cdn.example/b.ts\n",
            base: URL(string: "http://cdn.example/index.m3u8"))
        #expect(fromHTTP.refused.isEmpty)
        #expect(fromHTTP.upgraded == 0)
        let found = addresses(fromHTTP.text).compactMap { URL(string: $0).flatMap(MediaLoaderAddress.original(of:)) }
        #expect(found.map(\.url.absoluteString) == ["http://cdn.example/a.ts", "https://cdn.example/b.ts"])
    }

    @Test("Interstitials, content steering and tags with addresses the rewrite does not know are left out")
    func dropped() throws {
        let result = try rewrite(
            """
            #EXTM3U
            #EXT-X-CONTENT-STEERING:SERVER-URI="file:///steer.json",PATHWAY-ID="a"
            #EXT-X-SESSION-DATA:DATA-ID="com.example.title",VALUE="Film"
            #EXT-X-STREAM-INF:BANDWIDTH=1
            v.m3u8
            """)
        #expect(result.dropped == ["EXT-X-CONTENT-STEERING"])
        #expect(!result.text.contains("steer"))
        #expect(result.text.contains(#"VALUE="Film""#))
        let media = try rewrite(
            """
            #EXTM3U
            #EXT-X-TARGETDURATION:6
            #EXT-X-DATERANGE:ID="ad",CLASS="com.apple.hls.interstitial",START-DATE="2026-01-01T00:00:00Z",X-ASSET-URI="file:///ad.m3u8"
            #EXT-X-DATERANGE:ID="b",START-DATE="2026-01-01T00:00:00Z",X-ASSET-LIST="http://ads.example/list.json"
            #EXT-X-DATERANGE:ID="c",START-DATE="2026-01-01T00:00:00Z",X-COM-EXAMPLE-NOTE="chapter"
            #EXT-X-FUTURE-TAG:URI="file:///x"
            #ext-x-key:METHOD=AES-128,URI="file:///key"
            #EXTINF:6,
            s.ts
            """)
        // The log names what was left out, from a private tab too: a tag the specification does not
        // have is the page's own word (docs/bugs/2026-12-22-playlist-tag-names-reach-the-log.md).
        #expect(media.dropped == ["EXT-X-DATERANGE", "EXT-X-DATERANGE", "other tag", "EXT-X-KEY"])
        #expect(!media.text.contains("file:"))
        #expect(media.text.contains(#"ID="c""#))
        expectOnlyLoaderAddresses(media.text)
    }

    @Test("Odd attribute lists: lower-case, repeated and unquoted URIs, spaces, an unterminated quote")
    func oddAttributes() throws {
        let result = try rewrite(
            """
            #EXTM3U
            #EXT-X-TARGETDURATION:6
            #EXT-X-KEY:METHOD=AES-128,uri="file:///a"
            #EXT-X-KEY:METHOD=AES-128,URI="https://k.example/1",URI="file:///b"
            #EXT-X-MAP:URI=file:///c
            #EXT-X-MAP:URI = "init.mp4"
            #EXT-X-MAP:BYTERANGE="1@0",URI="file:///d
            #EXTINF:6,
            s.ts
            """)
        #expect(!result.text.contains("file:"))
        #expect(result.refused == ["file", "file", "file", "file"])
        expectOnlyLoaderAddresses(result.text)
        // A URI= inside another attribute's quotes is that attribute's text, not an address.
        let quoted = try rewrite(
            """
            #EXTM3U
            #EXT-X-TARGETDURATION:6
            #EXT-X-KEY:METHOD=AES-128,KEYFORMAT="identity, URI=file:///e",URI="k2"
            #EXTINF:6,
            s.ts
            """)
        #expect(quoted.refused.isEmpty)
        #expect(quoted.text.contains(#"KEYFORMAT="identity, URI=file:///e""#))
        expectOnlyLoaderAddresses(quoted.text)
    }

    @Test("Comments stay, CRLF and CR line ends and a byte-order mark are read, blank space trimmed")
    func lineEnds() throws {
        let text =
            "\u{FEFF}#EXTM3U\r\n# a comment with file:///x\r\n#EXT-X-TARGETDURATION:6\r#EXTINF:6,\r\n  s.ts  \r\n"
        let result = try rewrite(text)
        #expect(result.text.contains("# a comment with file:///x"))
        #expect(!result.text.contains("\r"))
        #expect(addresses(result.text).count == 1)
        expectOnlyLoaderAddresses(result.text)
    }

    @Test("A variable is substituted before the address is checked, and EXT-X-DEFINE is left out")
    func variables() throws {
        let result = try rewrite(
            """
            #EXTM3U
            #EXT-X-DEFINE:NAME="where",VALUE="file:///etc"
            #EXT-X-DEFINE:QUERYPARAM="token"
            #EXT-X-TARGETDURATION:6
            #EXTINF:6,
            {$where}/s.ts
            #EXTINF:6,
            s.ts?t={$token}
            """)
        #expect(result.refused == ["file"])
        #expect(result.dropped == ["EXT-X-DEFINE", "EXT-X-DEFINE"])
        let last = try #require(addresses(result.text).last.flatMap { URL(string: $0) })
        #expect(MediaLoaderAddress.original(of: last)?.url.query == "t=abc")
    }

    /// The address of each `EXT-X-DEFINE` example's one segment, `{$b}` in its path.
    private func segment(_ definitions: [String], line: String = "v-{$b}.ts") throws -> String? {
        let result = try rewrite(
            (["#EXTM3U"] + definitions.map { "#EXT-X-DEFINE:" + $0 } + ["#EXT-X-TARGETDURATION:6", "#EXTINF:6,", line])
                .joined(separator: "\n"))
        #expect(result.refused.count <= 1)
        let address = addresses(result.text).last.flatMap { URL(string: $0) }
        return address.flatMap(MediaLoaderAddress.original(of:))?.url.lastPathComponent
    }

    // A value was looked through again for every other variable, in the random order of a
    // dictionary: 20 variables in 3 KB grew to 280 MB, and each further one doubled it
    // (docs/bugs/2026-12-22-playlist-variables-use-up-memory.md).
    @Test("A variable's value goes in as it is, once, however the variables name each other")
    func variablesOnce() throws {
        #expect(try segment([#"NAME="a",VALUE="A""#, #"NAME="b",VALUE="bee""#]) == "v-bee.ts")
        #expect(try segment([#"NAME="b",VALUE="bee""#], line: "{$b}{$b}-{$b}.ts") == "beebee-bee.ts")
        // AVFoundation asks for the text `{$a}` here; the browser refuses what looks unfilled.
        #expect(try segment([#"NAME="a",VALUE="A""#, #"NAME="b",VALUE="b{$a}b""#]) == nil)
        #expect(try segment([], line: "v-{$b}.ts") == nil, "a name the playlist does not define")
        let doubling = (1...40).map { #"NAME="v\#($0)",VALUE="{$v\#($0 - 1)}{$v\#($0 - 1)}""# }
        #expect(try segment([#"NAME="v0",VALUE="x""#] + doubling, line: "{$v40}.ts") == nil)
    }

    @Test("Variables, an address and the whole playlist have limits, far above a real stream's")
    func variableLimits() throws {
        let many = (0..<1001).map { #"NAME="v\#($0)",VALUE="x\#($0)""# }
        #expect(try segment(many, line: "{$v999}.ts") == "x999.ts")
        #expect(try segment(many, line: "{$v1000}.ts") == nil)
        let long = String(repeating: "x", count: 60_000)
        #expect(try segment([#"NAME="b",VALUE="\#(long)""#])?.count == 60_005)
        #expect(try segment([#"NAME="b",VALUE="\#(long)""#], line: "{$b}{$b}.ts") == nil)
        // Each address within its limit, together too much.
        let line = "#EXTINF:6,\n{$b}.ts\n"
        #expect(throws: PlaylistRewrite.Failure.tooLong) {
            try rewrite(
                "#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXT-X-DEFINE:NAME=\"b\",VALUE=\"\(long)\"\n"
                    + String(repeating: line, count: 600))
        }
        // A line of a million commas once was read a million times over.
        #expect(throws: PlaylistRewrite.Failure.tooLong) {
            try rewrite("#EXTM3U\n#EXT-X-KEY:" + String(repeating: ",", count: 2_000_000) + "\n#EXTINF:6,\ns.ts\n")
        }
        let commas = try rewrite("#EXTM3U\n#EXT-X-KEY:" + String(repeating: ",", count: 100_000) + "\n#EXTINF:6,\ns.ts")
        #expect(addresses(commas.text).count == 1)
    }

    @Test("Not a playlist, or a playlist that is both kinds or neither, is not read at all")
    func notPlaylists() {
        let base = URL(fileURLWithPath: "/")
        #expect(throws: PlaylistRewrite.Failure.notAPlaylist) {
            try PlaylistRewrite.rewrite(Data("<html>#EXTM3U</html>".utf8), base: base)
        }
        #expect(throws: PlaylistRewrite.Failure.notAPlaylist) { try PlaylistRewrite.rewrite(Data(), base: base) }
        #expect(throws: PlaylistRewrite.Failure.notAPlaylist) {
            try PlaylistRewrite.rewrite(Data([0, 0, 0, 0x20, 0x66, 0x74, 0x79, 0x70]), base: base)
        }
        // AVFoundation and the rewrite could read a URI line differently: as a variant or a segment.
        #expect(throws: PlaylistRewrite.Failure.masterAndMedia) {
            try PlaylistRewrite.rewrite(
                Data("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\n#EXTINF:6,\nv.m3u8\n".utf8), base: base)
        }
        #expect(throws: PlaylistRewrite.Failure.noTags) {
            try PlaylistRewrite.rewrite(Data("#EXTM3U\nfile:///x.m3u8\n".utf8), base: base)
        }
    }

    @Test("A huge playlist is rewritten in one pass")
    func huge() throws {
        var lines = ["#EXTM3U", "#EXT-X-TARGETDURATION:2"]
        for index in 0..<100_000 { lines += ["#EXTINF:2,", "seg\(index).ts"] }
        let text = lines.joined(separator: "\n")
        var result: PlaylistRewrite.Result?
        // CPU time, not wall time: the parallel suites around this test can starve it of the CPU for
        // longer than the bound, while one pass takes a fraction of it.
        let cost = try threadCPUTime { result = try rewrite(text) }
        #expect(addresses(try #require(result).text).count == 100_000)
        #expect(cost < .seconds(10), "\(cost)")
    }

    /// The hosts a media playlist puts its segments on are what the loader may send a failed
    /// segment to (`SegmentMirrors`): each once, in the order the playlist names them, after
    /// relative addresses are resolved and http upgraded; never a playlist's, key's or refused one.
    @Test("A media playlist reports the origins of its segments, each once, in order")
    func segmentOrigins() throws {
        let result = try rewrite(
            """
            #EXTM3U
            #EXT-X-TARGETDURATION:10
            #EXT-X-KEY:METHOD=AES-128,URI="https://keys.example/k"
            #EXT-X-MAP:URI="https://init.example/init.mp4"
            #EXTINF:10,
            https://b.example/f/1.jpg?v=1
            #EXTINF:10,
            seg/2.ts
            #EXTINF:10,
            https://b.example/f/3.jpg?v=1
            #EXTINF:10,
            http://c.example:8080/f/4.jpg
            #EXTINF:10,
            file:///etc/5.ts
            #EXT-X-ENDLIST
            """)
        #expect(result.segmentOrigins == ["https://b.example", "https://cdn.example", "https://c.example:8080"])
        let master = try rewrite("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nhttps://v.example/a.m3u8\n")
        #expect(master.segmentOrigins.isEmpty)
    }

    @Test("The loader's address keeps the original's path and query, and only http(s) has one")
    func loaderAddresses() throws {
        let url = try #require(URL(string: "https://cdn.example:8443/a/b.m3u8?x=1#frag"))
        let loader = try #require(MediaLoaderAddress.loaderURL(for: url, kind: .playlist))
        #expect(loader.absoluteString == "wbmedia-playlist-https://cdn.example:8443/a/b.m3u8?x=1")
        #expect(loader.pathExtension == "m3u8")
        let back = try #require(MediaLoaderAddress.original(of: loader))
        #expect(back.url.absoluteString == "https://cdn.example:8443/a/b.m3u8?x=1")
        #expect(back.kind == .playlist)
        for address in ["file:///a", "data:,x", "ftp://h/x", "wbmedia-playlist-https://h/x"] {
            #expect(MediaLoaderAddress.loaderURL(for: try #require(URL(string: address)), kind: .root) == nil)
        }
        for address in ["wbmedia-refused://refused/", "wbmedia-playlist-file:///x", "wbmedia-other-https://h/x"] {
            #expect(MediaLoaderAddress.original(of: try #require(URL(string: address))) == nil)
        }
    }

    // MARK: FairPlay (the player's recovery, gap 5)

    @Test(
        "A FairPlay key, by its format or its skd: address, marks the stream as WebKit's alone",
        arguments: [
            #"#EXT-X-KEY:METHOD=SAMPLE-AES,URI="skd://k1",KEYFORMAT="com.apple.streamingkeydelivery",KEYFORMATVERSIONS="1""#,
            #"#EXT-X-KEY:METHOD=SAMPLE-AES-CTR,URI="https://keys.example/k",KEYFORMAT="com.apple.streamingkeydelivery""#,
            #"#EXT-X-KEY:METHOD=SAMPLE-AES,URI="SKD://k2""#,
        ])
    func fairPlay(key: String) throws {
        let result = try rewrite("#EXTM3U\n#EXT-X-TARGETDURATION:4\n\(key)\n#EXTINF:4,\nseg0.ts\n")
        #expect(result.usesFairPlay)
    }

    @Test("AES-128 and a master's session key of another format are no FairPlay")
    func notFairPlay() throws {
        let aes = try rewrite(
            "#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXT-X-KEY:METHOD=AES-128,URI=\"key.bin\"\n#EXTINF:4,\nseg0.ts\n")
        #expect(!aes.usesFairPlay)
        let widevine = try rewrite(
            "#EXTM3U\n#EXT-X-SESSION-KEY:METHOD=SAMPLE-AES,URI=\"data:text/plain;base64,AAAA\","
                + "KEYFORMAT=\"urn:uuid:edef8ba9-79d6-4ace-a3c8-27dcd51d21ed\"\n"
                + "#EXT-X-STREAM-INF:BANDWIDTH=1\nv.m3u8\n")
        #expect(!widevine.usesFairPlay)
        let fairPlaySession = try rewrite(
            "#EXTM3U\n#EXT-X-SESSION-KEY:METHOD=SAMPLE-AES,URI=\"skd://k\","
                + "KEYFORMAT=\"com.apple.streamingkeydelivery\"\n#EXT-X-STREAM-INF:BANDWIDTH=1\nv.m3u8\n")
        #expect(fairPlaySession.usesFairPlay)
    }
}
