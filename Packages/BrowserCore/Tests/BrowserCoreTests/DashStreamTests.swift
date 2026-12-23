import Foundation
import Testing

@testable import BrowserCore

/// AVFoundation plays no DASH, so the browser writes the manifest as HLS. A wrong address, range or
/// length here is a film that stops midway or never starts, and what cannot be converted must say
/// why instead of failing in the player.
@Suite struct DashStreamTests {
    static let base = "https://cdn.example/films/one/manifest.mpd?token=abc"

    static func stream(
        _ manifest: String, base: String = base, isPlayable: (String) -> Bool = { _ in true }
    ) throws -> DashStream {
        try DashStream(manifest: Data(manifest.utf8), base: #require(URL(string: base)), isPlayable: isPlayable)
    }

    /// A manifest of one period around `sets`.
    static func manifest(_ sets: String, duration: String = "PT10S", attributes: String = "") -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <!-- made by hand -->
        <MPD xmlns="urn:mpeg:dash:schema:mpd:2011" type="static" mediaPresentationDuration="\(duration)" \(attributes)>
          <ProgramInformation><Title>A film</Title></ProgramInformation>
          <Period>\(sets)</Period>
        </MPD>
        """
    }

    /// A set with one picture whose segment information is `segments`.
    static func video(_ segments: String, base: String = "") -> String {
        """
        <AdaptationSet mimeType="video/mp4" codecs="avc1.64001f">
          <Representation id="v1" bandwidth="1000000" width="1280" height="720" frameRate="30000/1001">
            \(base)\(segments)
          </Representation>
        </AdaptationSet>
        """
    }

    static func noFile(_ address: String, _ offset: Int64, _ count: Int) async throws -> Data {
        Issue.record("the converter read \(address), which needs no reading")
        return Data()
    }

    static func playlist(_ stream: DashStream, _ track: Int = 0) async throws -> [String] {
        try await stream.playlist(track: track, read: noFile).split(separator: "\n").map(String.init)
    }

    /// The address lines, and the lengths before them.
    static func addresses(_ lines: [String]) -> [String] { lines.filter { !$0.hasPrefix("#") } }
    static func lengths(_ lines: [String]) -> [Double] {
        lines.filter { $0.hasPrefix("#EXTINF:") }.compactMap { Double($0.dropFirst(8).dropLast()) }
    }

    // MARK: Addressing modes

    @Test("$Number$: counted from startNumber, padded, as many as the film's length needs, the last one shorter")
    func numbered() async throws {
        let lines = try await Self.playlist(
            Self.stream(
                Self.manifest(
                    Self.video(
                        #"<SegmentTemplate timescale="1000" duration="4000" startNumber="5" "#
                            + #"initialization="$RepresentationID$/init-$Bandwidth$.mp4" media="$RepresentationID$/$Number%05d$$$.m4s"/>"#
                    ))))
        #expect(lines.contains(##"#EXT-X-MAP:URI="https://cdn.example/films/one/v1/init-1000000.mp4""##))
        #expect(
            Self.addresses(lines) == [
                "https://cdn.example/films/one/v1/00005$.m4s", "https://cdn.example/films/one/v1/00006$.m4s",
                "https://cdn.example/films/one/v1/00007$.m4s",
            ])
        #expect(Self.lengths(lines) == [4, 4, 2])
        #expect(lines.contains("#EXT-X-TARGETDURATION:4"))
        #expect(lines.last == "#EXT-X-ENDLIST")
    }

    @Test(
        "A length a few milliseconds past the last segment is rounding, not one more segment that would answer 404",
        arguments: [("PT8.004S", 2), ("PT8S", 2), ("PT8.5S", 3), ("PT0.5S", 1)])
    func roundedLength(duration: String, count: Int) async throws {
        let lines = try await Self.playlist(
            Self.stream(
                Self.manifest(
                    Self.video(#"<SegmentTemplate duration="4" initialization="i.mp4" media="$Number$.m4s"/>"#),
                    duration: duration)))
        #expect(Self.addresses(lines).count == count)
    }

    @Test("endNumber ends the count before the film's length does")
    func endNumber() async throws {
        let lines = try await Self.playlist(
            Self.stream(
                Self.manifest(
                    Self.video(
                        #"<SegmentTemplate duration="2" startNumber="3" endNumber="4" initialization="i" media="$Number$"/>"#
                    ))))
        #expect(Self.addresses(lines).map { $0.suffix(2) } == ["/3", "/4"])
    }

    @Test("$Time$ with a timeline: times add up, a repeat of -1 runs to the next entry, then to the film's end")
    func timeline() async throws {
        let lines = try await Self.playlist(
            Self.stream(
                Self.manifest(
                    Self.video(
                        """
                        <SegmentTemplate timescale="10" initialization="i.mp4" media="s-$Time$.m4s?n=$Number$">
                          <SegmentTimeline><S t="0" d="20" r="1"/><S d="10" r="-1"/><S t="60" d="15" r="-1"/></SegmentTimeline>
                        </SegmentTemplate>
                        """))))
        #expect(
            Self.addresses(lines).map { $0.replacing("https://cdn.example/films/one/", with: "") } == [
                "s-0.m4s?n=1", "s-20.m4s?n=2", "s-40.m4s?n=3", "s-50.m4s?n=4", "s-60.m4s?n=5", "s-75.m4s?n=6",
                "s-90.m4s?n=7",
            ])
        #expect(Self.lengths(lines) == [2, 2, 1, 1, 1.5, 1.5, 1.5])
    }

    @Test("A hole in the timeline is marked as one; a hole of a few frames only lengthens the segment before it")
    func holes() async throws {
        let lines = try await Self.playlist(
            Self.stream(
                Self.manifest(
                    Self.video(
                        """
                        <SegmentTemplate timescale="10" initialization="i.mp4" media="$Time$.m4s"><SegmentTimeline>
                        <S t="0" d="20"/><S t="21" d="20"/><S t="80" d="20"/></SegmentTimeline></SegmentTemplate>
                        """))))
        #expect(Self.lengths(lines) == [2.1, 2, 3.9, 2])
        #expect(lines.filter { $0 == "#EXT-X-GAP" }.count == 1)
    }

    @Test("A period that starts inside the media (presentationTimeOffset) leaves out the segments before it")
    func offset() async throws {
        let lines = try await Self.playlist(
            Self.stream(
                Self.manifest(
                    Self.video(
                        """
                        <SegmentTemplate presentationTimeOffset="100" initialization="i.mp4" media="$Time$.m4s">
                        <SegmentTimeline><S t="90" d="5" r="9"/></SegmentTimeline></SegmentTemplate>
                        """))))
        #expect(Self.addresses(lines).map { $0.suffix(7) } == ["100.m4s", "105.m4s"])
    }

    @Test("SegmentList: files of their own, or byte ranges of the representation's file")
    func list() async throws {
        let lines = try await Self.playlist(
            Self.stream(
                Self.manifest(
                    Self.video(
                        """
                        <SegmentList timescale="1000" duration="5000"><Initialization range="0-99"/>
                        <SegmentURL mediaRange="100-299"/><SegmentURL media="two.mp4" mediaRange="0-9"/></SegmentList>
                        """, base: "<BaseURL>v/film.mp4</BaseURL>"))))
        #expect(lines.contains(##"#EXT-X-MAP:URI="https://cdn.example/films/one/v/film.mp4",BYTERANGE="100@0""##))
        #expect(lines.contains("#EXT-X-BYTERANGE:200@100"))
        #expect(lines.contains("#EXT-X-BYTERANGE:10@0"))
        #expect(
            Self.addresses(lines) == [
                "https://cdn.example/films/one/v/film.mp4", "https://cdn.example/films/one/v/two.mp4",
            ])
        #expect(Self.lengths(lines) == [5, 5])
    }

    /// Measured with ffmpeg 9.1 (`-f dash -single_file 1 -c copy`): 4 segments of 8.3 s, each listed
    /// as 4 s, in a manifest that says 30 s.
    @Test("A SegmentList whose lengths do not add up to the film takes them from the file's index")
    func misstatedList() async throws {
        let index = SegmentIndexTests.sidx([.media(100, 15), .media(100, 15)])
        let file = SegmentIndexTests.box("moov", Data(count: 92)) + index
        let first = file.count
        let stream = try Self.stream(
            Self.manifest(
                Self.video(
                    """
                    <SegmentList duration="4"><Initialization range="0-99"/><SegmentURL mediaRange="\(first)-\(first + 99)"/>
                    <SegmentURL mediaRange="\(first + 100)-\(first + 199)"/></SegmentList>
                    """, base: "<BaseURL>film.mp4</BaseURL>"), duration: "PT30S"))
        let text = try await stream.playlist(track: 0) { SegmentIndexTests.part(of: file, $1, $2) }
        #expect(Self.lengths(text.split(separator: "\n").map(String.init)) == [15, 15])
        // No index to read: the list as it stands is better than nothing.
        let listed = try await stream.playlist(track: 0) { _, _, _ in Data() }
        #expect(Self.lengths(listed.split(separator: "\n").map(String.init)) == [4, 4])
    }

    @Test("SegmentBase: the index at indexRange gives each segment its byte range")
    func indexed() async throws {
        let stream = try Self.stream(
            Self.manifest(
                Self.video(
                    #"<SegmentBase indexRange="100-200"><Initialization range="0-99"/></SegmentBase>"#,
                    base: "<BaseURL>film.mp4</BaseURL>")))
        let file = Data(count: 100) + SegmentIndexTests.sidx(timescale: 10, [.media(500, 40), .media(700, 60)])
        let text = try await stream.playlist(track: 0) { address, offset, count in
            #expect(address == "https://cdn.example/films/one/film.mp4")
            return SegmentIndexTests.part(of: file, offset, count)
        }
        let lines = text.split(separator: "\n").map(String.init)
        #expect(lines.contains(##"#EXT-X-MAP:URI="https://cdn.example/films/one/film.mp4",BYTERANGE="100@0""##))
        #expect(lines.contains("#EXT-X-BYTERANGE:500@\(file.count)"))
        #expect(lines.contains("#EXT-X-BYTERANGE:700@\(file.count + 500)"))
        #expect(Self.lengths(lines) == [4, 6])
    }

    @Test("Segment information comes down from the period and the set; the lowest level wins")
    func inheritance() async throws {
        let lines = try await Self.playlist(
            Self.stream(
                Self.manifest(
                    """
                    <BaseURL>https://media.example/a/</BaseURL>
                    <SegmentTemplate timescale="1000" duration="9000" initialization="i.mp4"/>
                    <AdaptationSet contentType="video" mimeType="video/mp4"><BaseURL>b/</BaseURL>
                    <SegmentTemplate media="$Number$.m4s" duration="5000"/>
                    <Representation id="1" bandwidth="1"><BaseURL>c/</BaseURL><SegmentTemplate startNumber="7"/></Representation>
                    </AdaptationSet>
                    """)))
        #expect(
            Self.addresses(lines) == ["https://media.example/a/b/c/7.m4s", "https://media.example/a/b/c/8.m4s"])
        #expect(lines.contains(##"#EXT-X-MAP:URI="https://media.example/a/b/c/i.mp4""##))
    }

    // MARK: The master playlist

    static let template =
        #"<SegmentTemplate duration="2" initialization="$RepresentationID$" media="$RepresentationID$-$Number$"/>"#

    static func sound(_ attributes: String, _ representations: String, children: String = "") -> String {
        #"<AdaptationSet mimeType="audio/mp4" \#(attributes)>\#(children)\#(template)\#(representations)</AdaptationSet>"#
    }

    @Test("Variants carry the picture's size, rate and codecs, the sound's bandwidth and its group")
    func master() throws {
        let stream = try Self.stream(
            Self.manifest(
                Self.video(Self.template)
                    + Self.sound(
                        #"lang="eng" codecs="mp4a.40.02""#,
                        #"<Representation id="a1" bandwidth="64000"/><Representation id="a2" bandwidth="128000"/>"#,
                        children: #"<Role value="main"/><AudioChannelConfiguration value="2"/>"#)
                    + Self.sound(
                        #"lang="tr" codecs="mp4a.40.2" label="Türkçe""#,
                        #"<Representation id="a3" bandwidth="96000"/>"#,
                        children: #"<AudioChannelConfiguration value="2"/>"#)))
        let lines = stream.master.split(separator: "\n").map(String.init)
        #expect(
            lines.contains(
                #"#EXT-X-STREAM-INF:BANDWIDTH=1128000,CODECS="avc1.64001f,mp4a.40.2",RESOLUTION=1280x720,FRAME-RATE=29.970,AUDIO="audio0",CLOSED-CAPTIONS=NONE"#
            ), "\(stream.master)")
        let sounds = lines.filter { $0.hasPrefix("#EXT-X-MEDIA:TYPE=AUDIO") }
        #expect(sounds.count == 2, "one per language: the better of two bitrates")
        #expect(sounds.first?.contains(#"LANGUAGE="en",DEFAULT=YES"#) == true, "\(sounds)")
        #expect(sounds.first?.contains(#"URI="wbmedia-dash-https://cdn.example/2.m3u8""#) == true, "\(sounds)")
        #expect(sounds.last?.contains(#"NAME="Türkçe",LANGUAGE="tr",DEFAULT=NO"#) == true, "\(sounds)")
        #expect(stream.details == StreamDetails(duration: 10, width: 1280, height: 720))
    }

    @Test("A second sound codec gets its own group with every language in it, and each picture is listed per group")
    func audioGroups() throws {
        let stream = try Self.stream(
            Self.manifest(
                Self.video(Self.template)
                    + Self.sound(#"lang="en" codecs="mp4a.40.2""#, #"<Representation id="a" bandwidth="100"/>"#)
                    + Self.sound(#"lang="tr" codecs="mp4a.40.2""#, #"<Representation id="b" bandwidth="100"/>"#)
                    + Self.sound(
                        #"lang="en" codecs="ec-3""#, #"<Representation id="c" bandwidth="200"/>"#,
                        children:
                            #"<AudioChannelConfiguration schemeIdUri="tag:dolby.com,2014:dash:audio_channel_configuration:2011" value="F801"/>"#
                    )))
        let lines = stream.master.split(separator: "\n").map(String.init)
        #expect(lines.filter { $0.hasPrefix("#EXT-X-STREAM-INF") }.count == 2)
        let surround = lines.filter { $0.contains(#"GROUP-ID="audio1""#) }
        #expect(surround.count == 2, "a viewer who chose Turkish must find it in both groups: \(surround)")
        #expect(surround.first?.contains(#"CHANNELS="6""#) == true)
        #expect(lines.contains { $0.contains(#"CODECS="avc1.64001f,ec-3,mp4a.40.2""#) })
    }

    @Test("WebVTT files become a subtitle playlist as long as the film, CEA-608 channels become captions")
    func subtitles() async throws {
        let stream = try Self.stream(
            Self.manifest(
                #"<AdaptationSet mimeType="text/vtt" lang="de"><Representation id="t" bandwidth="1">"#
                    + "<BaseURL>https://subs.example/de.vtt</BaseURL></Representation></AdaptationSet>"
                    + #"<AdaptationSet mimeType="video/mp4">"#
                    + #"<Accessibility schemeIdUri="urn:scte:dash:cc:cea-608:2015" value="CC1=eng;CC3=swe"/>"#
                    + Self.template + #"<Representation id="v" bandwidth="1"/></AdaptationSet>"#))
        let master = stream.master
        #expect(master.contains(#"TYPE=SUBTITLES,GROUP-ID="subtitles""#) && master.contains(#"LANGUAGE="de""#))
        #expect(master.contains(#",LANGUAGE="en",DEFAULT=NO,AUTOSELECT=YES,INSTREAM-ID="CC1""#), "\(master)")
        #expect(master.contains(#",LANGUAGE="sv",DEFAULT=NO,AUTOSELECT=NO,INSTREAM-ID="CC3""#), "\(master)")
        #expect(master.contains(#"SUBTITLES="subtitles",CLOSED-CAPTIONS="captions""#), "\(master)")
        let lines = try await Self.playlist(stream, 0)
        #expect(Self.addresses(lines) == ["https://subs.example/de.vtt"])
        #expect(Self.lengths(lines) == [10])
        #expect(!stream.hasOnlyUnplayableSubtitles)
    }

    @Test("TTML and WebVTT inside MP4 are left out, the film plays, and the player can say so")
    func unplayableSubtitles() throws {
        for text in [
            #"mimeType="application/ttml+xml""#, #"contentType="text" mimeType="application/mp4" codecs="stpp""#,
            #"mimeType="application/mp4" codecs="wvtt""#,
        ] {
            let stream = try Self.stream(
                Self.manifest(
                    Self.video(Self.template)
                        + #"<AdaptationSet \#(text)>\#(Self.template)<Representation id="t"/></AdaptationSet>"#))
            #expect(stream.hasOnlyUnplayableSubtitles, "\(text)")
            #expect(!stream.master.contains("SUBTITLES"))
        }
    }

    @Test("Representations Apple TV cannot decode are dropped while one it can is left")
    func codecFilter() throws {
        let stream = try Self.stream(
            Self.manifest(
                #"<AdaptationSet mimeType="video/webm">\#(Self.template)<Representation id="w" bandwidth="1" codecs="vp9"/></AdaptationSet>"#
                    + #"<AdaptationSet mimeType="video/mp4">\#(Self.template)<Representation id="9" bandwidth="1" codecs="vp09.00.10.08"/>"#
                    + #"<Representation id="h" bandwidth="1" codecs="hev1.1.6.L93.B0"/><Representation id="x" bandwidth="1" codecs="odd.1"/>"#
                    + #"<Representation id="a" bandwidth="1" codecs="avc1.64001f"/></AdaptationSet>"#),
            isPlayable: { !$0.contains("odd") })
        #expect(stream.master.components(separatedBy: "#EXT-X-STREAM-INF").count == 2)
        #expect(stream.master.contains("avc1.64001f"))
    }

    @Test("Pictures for scrubbing and sets a player must understand first are not variants")
    func specialSets() throws {
        let stream = try Self.stream(
            Self.manifest(
                Self.video(Self.template)
                    + #"<AdaptationSet mimeType="video/mp4"><EssentialProperty schemeIdUri="http://dashif.org/guidelines/trickmode" value="1"/>\#(Self.template)<Representation id="t" bandwidth="1"/></AdaptationSet>"#
                    + #"<AdaptationSet mimeType="image/jpeg">\#(Self.template)<Representation id="i" bandwidth="1"/></AdaptationSet>"#
            ))
        #expect(stream.master.components(separatedBy: "#EXT-X-STREAM-INF").count == 2)
    }

    // MARK: What is refused, and why

    private func refusal(_ manifest: String, isPlayable: (String) -> Bool = { _ in true }) -> DashRefusal? {
        do {
            _ = try Self.stream(manifest, isPlayable: isPlayable)
            return nil
        } catch { return error as? DashRefusal }
    }

    @Test("Live, several periods, encryption and codecs each say their own reason")
    func refusals() {
        let film = Self.video(Self.template)
        #expect(refusal(Self.manifest(film).replacing(#"type="static""#, with: #"type="dynamic""#)) == .live)
        #expect(refusal(Self.manifest(film + "</Period><Period>" + film)) == .severalPeriods)
        let locked = #"<ContentProtection schemeIdUri="urn:mpeg:dash:mp4protection:2011" value="cenc"/>"#
        #expect(refusal(Self.manifest(Self.video(locked + Self.template))) == .protected)
        #expect(
            refusal(
                Self.manifest(
                    film + Self.sound("", #"<Representation id="a" bandwidth="1"/>"#, children: locked)))
                == .protected, "a film without its sound is not the film")
        #expect(refusal(Self.manifest(film), isPlayable: { _ in false }) == .format)
        #expect(refusal("<html><body>Not found</body></html>") == .unreadable)
        #expect(refusal(Self.manifest("")) == .format)
        #expect(DashRefusal.live.videoReason == .liveDash)
        #expect(DashRefusal.severalPeriods.videoReason == .severalParts)
        #expect(DashRefusal.protected.videoReason == .protected)
    }

    @Test("Sound that starts at another media time than the picture is refused: HLS would play it out of step")
    func clocks() {
        let late = #"<SegmentTemplate presentationTimeOffset="5" duration="2" initialization="i" media="$Number$"/>"#
        let sound =
            #"<AdaptationSet mimeType="audio/mp4">\#(late)<Representation id="a" bandwidth="1"/></AdaptationSet>"#
        #expect(refusal(Self.manifest(Self.video(Self.template) + sound)) == .format)
        #expect(refusal(Self.manifest(Self.video(late) + sound)) == nil)
    }

    @Test("DASH is recognised by its ending, its type, or its first element")
    func sniff() throws {
        #expect(PlaylistSniff.isDASH(try #require(URL(string: "https://a.example/x/Manifest.MPD?a=b"))))
        let bare = try #require(URL(string: "https://a.example/play?id=1"))
        #expect(PlaylistSniff.isDASH(bare, mimeType: "application/dash+xml; charset=utf-8"))
        #expect(!PlaylistSniff.isDASH(bare, mimeType: "video/mp4"))
        #expect(
            PlaylistSniff.isDASHManifest(
                Data("\u{FEFF}<?xml version=\"1.0\"?>\n<!-- a <b> -->\n<MPD xmlns=\"x\">".utf8)) == false)
        #expect(
            PlaylistSniff.isDASHManifest(Data("\u{FEFF}<?xml version=\"1.0\"?>\n<!-- made -->\n<MPD xmlns=\"x\">".utf8))
        )
        #expect(!PlaylistSniff.isDASHManifest(Data("<html><MPD >".utf8)))
        #expect(!PlaylistSniff.isDASHManifest(Data("#EXTM3U".utf8)))
    }

    @Test("ISO 8601 lengths")
    func lengths() throws {
        #expect(try DashManifest.duration("PT0H10M54.00S") == 654)
        #expect(try DashManifest.duration("P1DT1H") == 90_000)
        for text in ["", "P", "PT", "10", "PT-5S", "PTS"] {
            #expect(throws: DashRefusal.self, "\(text)") { try DashManifest.duration(text) }
        }
    }
}
