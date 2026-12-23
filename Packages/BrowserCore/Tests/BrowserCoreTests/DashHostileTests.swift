import Foundation
import Testing

@testable import BrowserCore

/// A DASH manifest is a stranger's file that decides what the player loads next. Whatever it holds,
/// three things must stay true: AVFoundation gets no address but the loader's own
/// (docs/bugs/2026-12-04-playlist-file-addresses.md), what comes out is bounded however large the
/// numbers are, and nothing traps.
@Suite struct DashHostileTests {
    /// The same damage every run, so a failure's seed names its input.
    private struct Generator: RandomNumberGenerator {
        var state: UInt64
        init(seed: Int) { state = UInt64(seed) &* 0x9E37_79B9_7F4A_7C15 }
        mutating func next() -> UInt64 {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return state
        }
    }

    private static let good = DashStreamTests.manifest(
        """
        <BaseURL>media/</BaseURL>
        <AdaptationSet contentType="video" mimeType="video/mp4" codecs="avc1.64001f" frameRate="25">
          <Accessibility schemeIdUri="urn:scte:dash:cc:cea-608:2015" value="CC1=eng"/>
          <SegmentTemplate timescale="1000" initialization="$RepresentationID$.mp4" media="$RepresentationID$-$Time$.m4s">
            <SegmentTimeline><S t="0" d="2000" r="3"/><S d="1000" r="-1"/></SegmentTimeline>
          </SegmentTemplate>
          <Representation id="a" bandwidth="100000" width="640" height="360"/>
        </AdaptationSet>
        <AdaptationSet contentType="audio" mimeType="audio/mp4" lang="en" codecs="mp4a.40.2"><Label>English</Label>
          <SegmentTemplate duration="2" startNumber="1" initialization="b.mp4" media="b-$Number%04d$.m4s"/>
          <Representation id="b" bandwidth="64000"/>
        </AdaptationSet>
        <AdaptationSet contentType="audio" mimeType="audio/mp4" lang="tr" codecs="mp4a.40.2">
          <Representation id="c" bandwidth="64000"><BaseURL>c.mp4</BaseURL>
          <SegmentList duration="5"><Initialization range="0-99"/><SegmentURL mediaRange="100-199"/>
          <SegmentURL mediaRange="200-299"/></SegmentList></Representation>
        </AdaptationSet>
        <AdaptationSet mimeType="text/vtt" lang="de"><Representation id="t"><BaseURL>t.vtt</BaseURL></Representation>
        </AdaptationSet>
        """)

    /// What AVFoundation would be handed for `manifest`, every playlist after the rewrite the
    /// loader puts it through; nil when it was refused.
    private func converted(_ manifest: Data) async throws -> [String]? {
        let base = try #require(URL(string: DashStreamTests.base))
        let stream: DashStream
        do { stream = try DashStream(manifest: manifest, base: base) { _ in true } } catch { return nil }
        var texts = [stream.master]
        for track in 0..<12 {
            let text: String
            do {
                text = try await stream.playlist(track: track) { _, offset, count in
                    // A server that answers with an index whatever is asked.
                    SegmentIndexTests.part(of: SegmentIndexTests.sidx([.media(9, 1)]), offset, count)
                }
            } catch is DashRefusal { continue }
            #expect(text.utf8.count <= PlaybackLoading.maxPlaylistBytes + 1024)
            texts.append(try PlaylistRewrite.rewrite(Data(text.utf8), base: base).text)
        }
        return texts
    }

    /// Every address of a playlist is the loader's, every line one the writer makes.
    private func expectOnlyLoaderAddresses(_ texts: [String], _ what: String) {
        for text in texts {
            for line in text.split(separator: "\n") {
                var addresses = line.hasPrefix("#") ? [] : [String(line)]
                if line.hasPrefix("#") {
                    #expect(line.hasPrefix("#EXT"), "\(what): a line of the manifest's own: \(line)")
                    addresses += AttributeList(line.drop { $0 != ":" }.dropFirst()).attributes
                        .filter { $0.name == "URI" }.map(\.value)
                }
                for address in addresses {
                    let isLoader = URL(string: address).flatMap(MediaLoaderAddress.original(of:)) != nil
                    #expect(
                        isLoader || address == MediaLoaderAddress.refused?.absoluteString,
                        "\(what): AVFoundation would load \(address) by itself")
                }
            }
        }
    }

    @Test("The sample the other tests bend converts as it stands")
    func sampleConverts() async throws {
        let texts = try #require(try await converted(Data(Self.good.utf8)))
        #expect(texts.count == 5)
        expectOnlyLoaderAddresses(texts, "the sample")
    }

    @Test(
        "An address that is not http(s) is refused in every place a manifest can name one",
        arguments: [
            "file:///etc/passwd", "data:text/plain,x", "ftp://a.example/", "skd://key", "//", "http://10.0.0.1/x",
        ])
    func addresses(address: String) async throws {
        let places = [
            Self.good.replacing("media/", with: address), Self.good.replacing("c.mp4", with: address),
            Self.good.replacing("t.vtt", with: address),
            Self.good.replacing("b-$Number%04d$.m4s", with: address + "$Number$"),
            Self.good.replacing(#"initialization="b.mp4""#, with: #"initialization="\#(address)""#),
            Self.good.replacing(#"<Initialization range"#, with: #"<Initialization sourceURL="\#(address)" range"#),
            Self.good.replacing(
                #"<SegmentURL mediaRange="100"#, with: #"<SegmentURL media="\#(address)" mediaRange="100"#),
        ]
        for place in places {
            #expect(place != Self.good)
            guard let texts = try await converted(Data(place.utf8)) else { continue }
            expectOnlyLoaderAddresses(texts, address)
            // "//" stands in every address; the check above covers it.
            if address != "//" { #expect(!texts.joined().contains(address), "\(address) reached a playlist") }
        }
    }

    /// The master does not go through `PlaylistRewrite`, so a label must not be able to add a line
    /// or an attribute to it.
    @Test("Labels, languages, ids and codecs cannot write a line or an attribute of their own")
    func injection() async throws {
        let attack = "x&quot;,URI=&quot;file:///a&quot;&#10;#EXT-X-MEDIA:URI=&quot;file:///b&quot;&#13;file:///c"
        for place in [
            Self.good.replacing("English", with: attack),
            Self.good.replacing(#"lang="en""#, with: #"lang="\#(attack)""#),
            Self.good.replacing(#"id="a""#, with: #"id="\#(attack)""#),
            Self.good.replacing("mp4a.40.2", with: attack), Self.good.replacing("CC1=eng", with: attack),
            Self.good.replacing(#"width="640""#, with: #"width="\#(attack)""#),
            Self.good.replacing("t.vtt", with: attack),
        ] {
            #expect(place != Self.good)
            guard let texts = try await converted(Data(place.utf8)) else { continue }
            expectOnlyLoaderAddresses(texts, "an injected label")
        }
    }

    @Test("Document types and entities are refused, in UTF-16 too: nothing outside is read, nothing expands")
    func entities() async throws {
        let types = [
            #"<!DOCTYPE MPD [<!ENTITY a SYSTEM "file:///etc/passwd">]>"#,
            #"<!DOCTYPE MPD SYSTEM "http://a.example/x.dtd">"#,
            #"<!DOCTYPE x [<!ENTITY a "aaaaaaaaaa"><!ENTITY b "&a;&a;&a;&a;&a;&a;&a;&a;">]>"#, "<!doctype MPD>",
        ]
        for type in types {
            let text = Self.good.replacing("<!-- made by hand -->", with: type)
            #expect(try await converted(Data(text.utf8)) == nil, "\(type)")
            #expect(try await converted(#require(text.data(using: .utf16))) == nil, "\(type) in UTF-16")
        }
        #expect(try await converted(#require(Self.good.data(using: .utf16))) != nil, "UTF-16 itself is fine")
    }

    @Test("Numbers that ask for billions of segments are refused in little time", .timeLimit(.minutes(1)))
    func hugeCounts() async throws {
        let huge = "9223372036854775807"
        let places = [
            Self.good.replacing(#"r="3""#, with: #"r="\#(huge)""#).replacing("PT10S", with: "P300D"),
            Self.good.replacing(#"d="2000" r="3""#, with: #"d="1" r="-1""#).replacing("PT10S", with: "P300D"),
            Self.good.replacing(#"d="2000""#, with: #"d="\#(huge)""#),
            Self.good.replacing(#"t="0""#, with: #"t="\#(huge)""#),
            Self.good.replacing(#"startNumber="1""#, with: #"startNumber="\#(huge)""#),
            Self.good.replacing(#"startNumber="1""#, with: #"timescale="\#(huge)" endNumber="\#(huge)""#),
            Self.good.replacing(#"duration="2" startNumber="1""#, with: #"duration="1" timescale="1000000000""#),
            Self.good.replacing(#"timescale="1000""#, with: #"timescale="\#(huge)""#),
            Self.good.replacing(#"timescale="1000""#, with: #"timescale="1000" presentationTimeOffset="\#(huge)""#),
            Self.good.replacing(#"mediaRange="100-199""#, with: #"mediaRange="0-\#(huge)""#),
            Self.good.replacing(#"bandwidth="64000""#, with: #"bandwidth="\#(huge)""#),
            Self.good.replacing("%04d", with: "%0\(huge)d"), Self.good.replacing("PT10S", with: "PT\(huge)S"),
        ]
        for place in places {
            #expect(place != Self.good)
            guard let texts = try await converted(Data(place.utf8)) else { continue }
            expectOnlyLoaderAddresses(texts, "a huge number")
        }
        // A long address repeated for each segment: the bytes are counted, not only the segments.
        let long = Self.good.replacing("b-$Number", with: String(repeating: "x", count: 7000) + "$Number")
            .replacing("PT10S", with: "P1D")
        _ = try await converted(Data(long.utf8))
    }

    @Test("Too many elements, entries, bytes or levels are refused")
    func limits() {
        func refusal(_ text: String, _ limits: DashXML.Limits) -> DashRefusal? {
            do {
                _ = try DashXML.parse(Data(text.utf8), limits: limits)
                return nil
            } catch { return error }
        }
        var limits = DashXML.Limits()
        #expect(refusal(Self.good, limits) == nil)
        let deep = "<MPD>" + String(repeating: "<x>", count: 5000) + String(repeating: "</x>", count: 5000) + "</MPD>"
        #expect(refusal(deep, limits) == .tooLarge)
        let many =
            "<MPD><SegmentTimeline>" + String(repeating: #"<S d="1"/>"#, count: 2000) + "</SegmentTimeline></MPD>"
        #expect(refusal(many, limits) == nil)
        limits.timelineEntries = 1000
        #expect(refusal(many, limits) == .tooLarge)
        limits = DashXML.Limits()
        limits.elements = 10
        #expect(refusal(Self.good, limits) == .tooLarge)
        limits = DashXML.Limits()
        limits.bytes = 100
        #expect(refusal(Self.good, limits) == .tooLarge)
        limits = DashXML.Limits()
        limits.children = 3
        #expect(refusal("<MPD>" + String(repeating: "<Period/>", count: 4) + "</MPD>", limits) == .tooLarge)
        let list = "<MPD><SegmentList>" + String(repeating: "<SegmentURL/>", count: 4) + "</SegmentList></MPD>"
        #expect(refusal(list, limits) == nil, "a film of many short segments lists each")
        limits = DashXML.Limits()
        limits.time = .zero
        #expect(refusal(many, limits) == .tooLarge, "the clock ends a slow read")
    }

    // What a set says holds for each of its representations, so a manifest of a few MB could write
    // it out 400 times: 60,000 listed segments took 968 MB, and an id named over and over in a
    // template as much (docs/bugs/2026-12-23-dash-manifest-uses-up-memory.md). Smaller here, so that a
    // failure is an expectation and not a dead test host.
    @Test("What representations inherit is not multiplied past a bound")
    func inherited() throws {
        let base = try #require(URL(string: DashStreamTests.base))
        func read(_ set: String, representations: Int = 1) throws(DashRefusal) -> DashManifest {
            let each = (0..<representations).map { #"<Representation id="r\#($0)" bandwidth="1000"/>"# }.joined()
            let text = DashStreamTests.manifest(
                #"<AdaptationSet mimeType="video/mp4" codecs="avc1.64001f">\#(set)\#(each)</AdaptationSet>"#)
            return try DashManifest(Data(text.utf8), base: base) { _ in true }
        }
        func list(_ count: Int) -> String {
            #"<SegmentList duration="1"><Initialization range="0-9"/>"#
                + String(repeating: #"<SegmentURL media="a"/>"#, count: count) + "</SegmentList>"
        }
        func listed(_ manifest: DashManifest) -> Int {
            manifest.tracks.reduce(0) { sum, track in
                guard case .list(let segments, _, _) = track.addressing else { return sum }
                return sum + segments.count
            }
        }
        #expect(try listed(read(list(1500), representations: 10)) == 15_000, "a ladder that shares one list plays")
        #expect(try listed(read(list(1500), representations: 300)) <= DashManifest.maxListed)

        // A thousand parts by name on one set are not a film's.
        let roles = (0..<3000).map { #"<Role value="\#($0)"/>"# }.joined()
        #expect(throws: DashRefusal.tooLarge) { try read(roles + list(2)) }

        // An id of 60 KB, named again and again in the template.
        let id = String(repeating: "i", count: 60_000)
        let names = String(repeating: "$RepresentationID$", count: 50)
        let template = #"<SegmentTemplate duration="1" initialization="i" media="\#(names)$Number$"/>"#
        #expect(throws: DashRefusal.tooLarge) {
            try read(template + #"<Representation id="\#(id)" bandwidth="1"/>"#, representations: 0)
        }
    }

    // Each attribute is at most 8 KB, but a template can name an id of 8 KB hundreds of times. The media
    // address was put together one at a time and refused then; the initialization section's was
    // written out for each representation as the manifest was read, 1 GB for one of 3 MB
    // (docs/bugs/2026-12-23-dash-initialization-uses-up-memory.md).
    @Test(
        "No template makes an address past the bound, whatever it names and however often",
        arguments: ["media", "initialization"])
    func templates(attribute: String) throws {
        let base = try #require(URL(string: DashStreamTests.base))
        func read(_ template: String, id: String) throws -> DashManifest {
            let number = attribute == "media" ? "$Number$" : ""
            let other = attribute == "media" ? #"initialization="i.mp4""# : #"media="$Number$.m4s""#
            let text = DashStreamTests.manifest(
                #"<AdaptationSet mimeType="video/mp4" codecs="avc1.64001f">"#
                    + #"<SegmentTemplate duration="1" \#(attribute)="\#(template)\#(number)" \#(other)/>"#
                    + #"<Representation id="\#(id)" bandwidth="1000"/><Representation id="b" bandwidth="1000"/>"#
                    + "</AdaptationSet>")
            return try DashManifest(Data(text.utf8), base: base) { _ in true }
        }
        /// The longest address the tracks name, with the longest number there is.
        func longest(_ manifest: DashManifest) -> Int {
            manifest.tracks.map { track in
                guard case .template(let media, _, let initialization) = track.addressing else { return 0 }
                return max(
                    media.address(number: .min, time: .min).utf8.count, initialization?.address?.utf8.count ?? 0)
            }.max() ?? 0
        }
        let id = String(repeating: "i", count: 8000)
        let once = try read("$RepresentationID$", id: id)
        #expect(once.tracks.count == 2, "a long id alone is no attack")
        #expect(longest(once) >= 8000)

        // Twice is past the bound: that representation is left out, and the one beside it plays.
        let twice = try read("$RepresentationID$$RepresentationID$", id: id)
        #expect(twice.tracks.count == 1)
        #expect(twice.droppedRepresentations == 1)
        #expect(longest(twice) <= DashTemplate.maxAddressBytes)
        let names = String(repeating: "$RepresentationID$", count: 450)
        let often = try read(names, id: id)
        #expect(longest(often) <= DashTemplate.maxAddressBytes)

        // Every representation too long: the film is refused, not played without its picture.
        #expect(throws: DashRefusal.tooLarge) {
            try read(String(repeating: "$Bandwidth%032d$", count: 300), id: id)
        }
    }

    @Test("Numbers count at their longest, and an escaped dollar sign as one byte")
    func templateBounds() throws {
        let most = DashTemplate.maxAddressBytes
        func fits(_ template: String) -> Bool { (try? DashTemplate(template, id: "a", bandwidth: 1)) != nil }
        #expect(fits(String(repeating: "x", count: most)))
        #expect(!fits(String(repeating: "x", count: most + 1)))
        #expect(fits(String(repeating: "$$", count: most)))
        #expect(!fits(String(repeating: "$$", count: most + 1)))
        // An Int64 has up to 20 characters, whatever its width says.
        #expect(fits(String(repeating: "$Time$", count: most / 20)))
        #expect(!fits(String(repeating: "$Time$", count: most / 20 + 1)))
        #expect(!fits(String(repeating: "$Number%032d$", count: most / 32 + 1)))
        let dollars = try DashTemplate("a$$b$Number%03d$c$$", id: nil, bandwidth: nil)
        #expect(dollars.address(number: 7, time: 0) == "a$b007c$")
    }

    /// Random damage to a manifest that works, the same every run: bytes changed, pieces cut out,
    /// doubled or swapped, numbers replaced by odd ones. Whatever still converts must be safe.
    @Test("A damaged manifest is refused or converts to a safe one", .timeLimit(.minutes(5)))
    func fuzz() async throws {
        let odd = [
            "-1", "0", "9223372036854775807", "9223372036854775808", "1e9", "", "\"", "$", "$$", "$Time$", "%",
            "file:///a",
            "data:,", "\n", "\r\n", "&#0;", "&quot;", "<", "/>", "]]>", "<![CDATA[", "\u{2028}", "🎬", "é",
        ]
        var converted = 0
        for seed in 1...2000 {
            var random = Generator(seed: seed)
            var bytes = Array(Self.good.utf8)
            for _ in 0..<Int.random(in: 1...3, using: &random) {
                let at = Int.random(in: 0..<bytes.count, using: &random)
                let end = min(bytes.count, at + Int.random(in: 1...40, using: &random))
                // Mostly attribute values: most other damage is no longer XML, and stops at the parser.
                switch Int.random(in: 0..<20, using: &random) {
                case 0: bytes[at] = UInt8.random(in: 0...255, using: &random)
                case 1: bytes.removeSubrange(at..<end)
                case 2: bytes.insert(contentsOf: bytes[at..<end], at: at)
                case 3: bytes.replaceSubrange(at..<end, with: Array((odd.randomElement(using: &random) ?? "").utf8))
                default:
                    // The next attribute's value.
                    guard let open = bytes[at...].firstIndex(of: 0x22),
                        let close = bytes[(open + 1)...].firstIndex(of: 0x22)
                    else { continue }
                    bytes.replaceSubrange(
                        (open + 1)..<close, with: Array((odd.randomElement(using: &random) ?? "").utf8))
                }
                if bytes.isEmpty { bytes = [0x3C] }
            }
            guard let texts = try await self.converted(Data(bytes)) else { continue }
            converted += 1
            expectOnlyLoaderAddresses(texts, "seed \(seed)")
        }
        // A fuzz whose every input is refused at the first check would prove nothing.
        #expect(converted > 300, "only \(converted) of 2000 converted")
    }

    /// The index box damaged the same way: its reader must end with segments or a refusal.
    @Test("A damaged index is refused or gives ranges in order", .timeLimit(.minutes(5)))
    func fuzzIndex() async throws {
        let child = SegmentIndexTests.sidx(version: 1, timescale: 90, [.media(50, 90), .media(60, 90)])
        let file =
            SegmentIndexTests.box("ftyp", Data(count: 12)) + SegmentIndexTests.box("moov", Data(count: 40))
            + SegmentIndexTests.sidx([.index(UInt32(child.count + 110)), .index(UInt32(child.count + 110))])
            + child + Data(count: 110) + child + Data(count: 110)
        for seed in 1...3000 {
            var generator = Generator(seed: seed)
            var damaged = file
            for _ in 0..<Int.random(in: 1...6, using: &generator) {
                damaged[Int.random(in: 0..<200, using: &generator)] = UInt8.random(in: 0...255, using: &generator)
            }
            let copy = damaged
            do {
                let index = try await SegmentIndex.read(indexRange: nil, initialization: nil, maxEntries: 1000) {
                    SegmentIndexTests.part(of: copy, $0, $1)
                }
                #expect(index.entries.allSatisfy { $0.range.first >= 0 && $0.range.length > 0 && $0.duration.isFinite })
            } catch is DashRefusal {}
        }
    }
}
