import BrowserCore
import Foundation
import Testing

/// Skip Sponsored Segments (SponsorBlock): a viewer on YouTube should not sit through a sponsor
/// read the community already marked, but must never lose a part they chose to watch, and the
/// lookup must not tell the server which video they watch.
@Suite struct SponsorBlockTests {
    private static func segment(
        _ start: Double, _ end: Double, _ category: SponsorCategory = .sponsor, id: String = "a"
    )
        -> SponsorSegment
    {
        SponsorSegment(start: start, end: end, category: category, id: id)
    }

    // MARK: The lookup

    @Test("Only four hex digits of the id's SHA-256 travel, never the id: the server cannot tell the video")
    func hashPrefix() {
        // sha256("dQw4w9WgXcQ") starts 5f6b0…
        #expect(SponsorBlock.hashPrefix(videoID: "dQw4w9WgXcQ") == "5f6b")
        let url = SponsorBlock.lookup(videoID: "dQw4w9WgXcQ")
        #expect(url.host() == "sponsor.ajay.app")
        #expect(url.path() == "/api/skipSegments/5f6b")
        #expect(!url.absoluteString.contains("dQw4w9WgXcQ"))
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(query.first { $0.name == "actionTypes" }?.value == "[\"skip\"]")
        // Every kind is asked for, so turning a switch on later needs no second request.
        let categories = query.first { $0.name == "categories" }?.value ?? ""
        for category in SponsorCategory.allCases { #expect(categories.contains("\"\(category.rawValue)\"")) }
    }

    @Test("The answer holds the whole bucket: only this video's skip segments of known kinds are kept, sorted")
    func filtering() throws {
        let answer = """
            [{"videoID":"otherVideo1","segments":[{"segment":[1,2],"category":"sponsor","actionType":"skip","UUID":"x"}]},
             {"videoID":"dQw4w9WgXcQ","segments":[
               {"segment":[40,55.5],"category":"selfpromo","actionType":"skip","UUID":"b"},
               {"segment":[3,8],"category":"sponsor","actionType":"skip","UUID":"a"},
               {"segment":[10,20],"category":"sponsor","actionType":"mute","UUID":"m"},
               {"segment":[0,0],"category":"exclusive_access","actionType":"full","UUID":"f"},
               {"segment":[30,25],"category":"sponsor","actionType":"skip","UUID":"backwards"},
               {"segment":[30,1e300],"category":"sponsor","actionType":"skip","UUID":"past any video"},
               {"segment":[60,70],"category":"newKindOfSegment","actionType":"skip","UUID":"n"}]}]
            """
        let segments = try #require(SponsorBlock.segments(from: Data(answer.utf8), videoID: "dQw4w9WgXcQ"))
        #expect(segments == [Self.segment(3, 8, id: "a"), Self.segment(40, 55.5, .selfpromo, id: "b")])
        #expect(SponsorBlock.segments(from: Data("[]".utf8), videoID: "dQw4w9WgXcQ") == [])
        #expect(SponsorBlock.segments(from: Data("<html>".utf8), videoID: "dQw4w9WgXcQ") == nil)
    }

    @Test("The length a part was marked in is kept; the server's 0 means it does not know")
    func videoDuration() {
        let answer = """
            [{"videoID":"dQw4w9WgXcQ","segments":[
               {"segment":[3,8],"category":"sponsor","actionType":"skip","UUID":"a","videoDuration":212.1},
               {"segment":[9,12],"category":"sponsor","actionType":"skip","UUID":"b","videoDuration":0}]}]
            """
        let segments = SponsorBlock.segments(from: Data(answer.utf8), videoID: "dQw4w9WgXcQ")
        #expect(segments?.map(\.videoDuration) == [212.1, nil])
    }

    @Test("Parts marked in another cut are left out, by the length or by an end past this one's")
    func anotherCut() {
        func part(_ id: String, _ end: Double, _ length: Double?) -> SponsorSegment {
            SponsorSegment(start: 10, end: end, category: .sponsor, id: id, videoDuration: length)
        }
        func kept(_ parts: [SponsorSegment]) -> [String]? {
            SponsorBlock.segments(parts, markedIn: 1120)?.map { "\($0.id) \(Int($0.end))" }
        }
        // The Apple TV's case: a video of 1120 s, a part up to 1133 s, no length known.
        #expect(kept([part("past", 1133, nil), part("unknown", 40, nil)]) == ["unknown 40"])
        #expect(kept([part("this", 1121, 1121), part("longer", 40, 1133), part("past", 1133, nil)]) == ["this 1119"])
        // All known lengths of another video: an ad plays, or the wrong video.
        #expect(kept([part("a", 40, 30), part("b", 50, nil)]) == nil)
        #expect(kept([]) == [])
    }

    @Test("Only YouTube video pages are asked about, and a test server only in its own host and port")
    func videoPages() {
        #expect(SponsorBlock.videoID(onPage: URL(string: "https://m.youtube.com/watch?v=dQw4w9WgXcQ")) == "dQw4w9WgXcQ")
        #expect(SponsorBlock.videoID(onPage: URL(string: "https://video.example/watch?v=dQw4w9WgXcQ")) == nil)
        #expect(SponsorBlock.videoID(onPage: URL(string: "https://m.youtube.com/")) == nil)
        let server = URL(string: "http://127.0.0.1:8200")
        #expect(
            SponsorBlock.videoID(
                onPage: URL(string: "http://127.0.0.1:8200/sponsorblock?v=dQw4w9WgXcQ"), testServer: server)
                == "dQw4w9WgXcQ")
        #expect(
            SponsorBlock.videoID(
                onPage: URL(string: "http://127.0.0.1:8300/sponsorblock?v=dQw4w9WgXcQ"), testServer: server)
                == nil)
        #expect(
            SponsorBlock.videoID(onPage: URL(string: "http://127.0.0.1:8200/sponsorblock?v=short"), testServer: server)
                == nil)
    }

    // MARK: What to skip

    /// Samples every 0.1 s of playback at 1×, from `from` to `to`, and returns the skips.
    private static func play(
        _ skipper: inout SponsorSkipper, from: Double, to: Double, wall: inout Double
    ) -> [(segment: SponsorSegment, to: Double)] {
        var skips: [(segment: SponsorSegment, to: Double)] = []
        var time = from
        while time <= to {
            if let skip = skipper.observe(time: time, wall: wall, rate: 1) {
                skips.append(skip)
                time = skip.to
            }
            time += 0.1
            wall += 0.1
        }
        return skips
    }

    @Test("Playback that reaches a segment of a kind that is on skips to its end; other kinds play")
    func skipsOnPlayback() {
        var skipper = SponsorSkipper(
            segments: [Self.segment(3, 8, id: "a"), Self.segment(12, 15, .intro, id: "i")], categories: [.sponsor])
        var wall = 100.0
        let skips = Self.play(&skipper, from: 0, to: 20, wall: &wall)
        #expect(skips.map(\.segment.id) == ["a"])
        #expect(skips.first?.to == 8)
    }

    @Test("A sponsor read at the very start is skipped from the first sample")
    func skipsAtTheStart() {
        var skipper = SponsorSkipper(segments: [Self.segment(0, 30)], categories: [.sponsor])
        #expect(skipper.observe(time: 0.2, wall: 1, rate: 1)?.to == 30)
    }

    @Test("Segments that arrive while one plays still skip it: the lookup may answer a second late")
    func lateArrival() {
        var skipper = SponsorSkipper()
        var wall = 0.0
        #expect(Self.play(&skipper, from: 0, to: 5, wall: &wall).isEmpty)
        skipper.set(segments: [Self.segment(0, 30)], categories: [.sponsor])
        #expect(skipper.observe(time: 5.1, wall: wall, rate: 1)?.to == 30)
        // A player that opened at a remembered 12 s inside it, with no playback before, leaves it.
        var resumed = SponsorSkipper(segments: [Self.segment(0, 30)], categories: [.sponsor])
        #expect(resumed.observe(time: 12, wall: 0, rate: 1) == nil)
    }

    @Test("A seek into a segment is the viewer's choice: it plays, now and when they come back to it")
    func seekIntoPlays() {
        var skipper = SponsorSkipper(segments: [Self.segment(20, 40)], categories: [.sponsor])
        #expect(skipper.observe(time: 5, wall: 1, rate: 1) == nil)
        // The viewer scrubs to 25 s: a jump of 20 s in 0.1 s of wall time.
        #expect(skipper.observe(time: 25, wall: 1.1, rate: 1) == nil)
        #expect(skipper.observe(time: 25.1, wall: 1.2, rate: 1) == nil)
        // Back before it and played through: still theirs.
        #expect(skipper.observe(time: 19, wall: 1.3, rate: 1) == nil)
        #expect(skipper.observe(time: 20.05, wall: 2.35, rate: 1) == nil)
    }

    @Test("A seek made while paused counts as a seek, however long the pause")
    func seekWhilePaused() {
        var skipper = SponsorSkipper(segments: [Self.segment(20, 40)], categories: [.sponsor])
        #expect(skipper.observe(time: 15, wall: 1, rate: 1) == nil)
        // Paused for a minute, then moved to 22 s before playing.
        #expect(skipper.observe(time: 22, wall: 61, rate: 0) == nil)
        #expect(skipper.observe(time: 22.1, wall: 61.1, rate: 1) == nil)
    }

    @Test("Undo plays the segment from its start and it is not skipped again")
    func undo() {
        var skipper = SponsorSkipper(segments: [Self.segment(3, 8)], categories: [.sponsor])
        var wall = 0.0
        let skip = Self.play(&skipper, from: 0, to: 3.5, wall: &wall).first
        #expect(skip?.to == 8)
        guard let skip else { return }
        #expect(skipper.undo(skip.segment) == 3)
        #expect(skipper.observe(time: 3, wall: wall + 0.1, rate: 1) == nil)
        #expect(Self.play(&skipper, from: 3.1, to: 10, wall: &wall).isEmpty)
    }

    @Test("The old time that comes once more before a skip lands is no move by the viewer")
    func lateOldTime() {
        var skipper = SponsorSkipper(segments: [Self.segment(24, 29)], categories: [.sponsor])
        #expect(skipper.observe(time: 23.9, wall: 1, rate: 1) == nil)
        #expect(skipper.observe(time: 24, wall: 1.1, rate: 1)?.to == 29)
        skipper.moving()
        #expect(skipper.isMoving)
        // As AVPlayer reported it on 2026-12-23. Followed, it was a seek back into the segment.
        #expect(skipper.observe(time: 24.007, wall: 1.13, rate: 1) == nil)
        skipper.moved()
        #expect(skipper.observe(time: 29, wall: 1.5, rate: 1) == nil)
        // The viewer goes back before it and plays on: skipped again, as nobody chose to watch it.
        #expect(skipper.observe(time: 23.5, wall: 2, rate: 1) == nil)
        #expect(skipper.observe(time: 24, wall: 2.5, rate: 1)?.to == 29)
    }

    @Test("Nothing is skipped in a segment's last second: the jump would be shorter than the seek's stutter")
    func lastSecond() {
        var skipper = SponsorSkipper(
            segments: [Self.segment(3, 3.8), Self.segment(10, 20, id: "b")], categories: [.sponsor])
        var wall = 0.0
        // The 0.8 s segment is all last second; the 10 s one is skipped.
        #expect(Self.play(&skipper, from: 0, to: 25, wall: &wall).map(\.segment.id) == ["b"])
        // Playing into the last second of one (a resumed position) leaves it.
        var late = SponsorSkipper(segments: [Self.segment(10, 20)], categories: [.sponsor])
        #expect(late.observe(time: 19.2, wall: 0, rate: 1) == nil)
    }

    @Test("Back-to-back segments are skipped in one jump, not as a skip that lands in a seek")
    func chained() {
        var skipper = SponsorSkipper(
            segments: [Self.segment(5, 10, id: "a"), Self.segment(10, 18, .selfpromo, id: "b")],
            categories: [.sponsor, .selfpromo])
        #expect(skipper.observe(time: 4.95, wall: 0, rate: 1) == nil)
        #expect(skipper.observe(time: 5.05, wall: 0.1, rate: 1)?.to == 18)
    }

    @Test("A failed lookup is not asked again for five minutes, and each video is asked once per run")
    @MainActor
    func cache() async {
        let cache = SponsorSegmentCache()
        var asked = 0
        func answer(_ segments: [SponsorSegment]?) -> @MainActor () async -> [SponsorSegment]? {
            {
                asked += 1
                return segments
            }
        }
        let now = Date(timeIntervalSince1970: 1000)
        let id = "aaaaaaaaaaa"
        #expect(await cache.segments(for: id, now: now, fetch: answer(nil)) == nil)
        #expect(await cache.segments(for: id, now: now.addingTimeInterval(60), fetch: answer([])) == nil)
        #expect(asked == 1)
        #expect(await cache.segments(for: id, now: now.addingTimeInterval(301), fetch: answer([])) == [])
        #expect(await cache.segments(for: id, now: now.addingTimeInterval(400), fetch: answer(nil)) == [])
        #expect(asked == 2)
    }

    @Test("Paid, self-promotion and interaction reminders are on by default; filler, the docs' aggressive one, is not")
    func defaults() {
        #expect(SponsorCategory.defaultOn == [.sponsor, .selfpromo, .interaction])
        #expect(Set(SponsorCategory.allCases.map(\.settingID)).count == SponsorCategory.allCases.count)
    }
}
