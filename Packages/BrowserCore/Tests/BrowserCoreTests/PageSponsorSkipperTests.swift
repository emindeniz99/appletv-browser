import BrowserCore
import Foundation
import Testing

/// Skip Sponsored Segments in the page's own player. The skipping rules are `SponsorSkipper`'s
/// (`SponsorBlockTests`); these are about the one `<video>` that also plays ads and other videos:
/// skipping in those would cut something nobody marked.
@Suite struct PageSponsorSkipperTests {
    private static let id = "dQw4w9WgXcQ"
    private static let sponsor = SponsorSegment(
        start: 8, end: 16, category: .sponsor, id: "a", videoDuration: 600)

    /// A page player fed at four samples a second, as `timeupdate` comes.
    private struct Player {
        var skipper = PageSponsorSkipper()
        var wall = 0.0
        var video: String? = PageSponsorSkipperTests.id
        var load = 0
        var duration: Double? = 600
        var isAd = false
        var lookUps: [String] = []
        var skips: [Double] = []

        mutating func sample(_ time: Double, rate: Double = 1) {
            let sample = PageVideoSample(
                element: "1", load: load, videoID: video, time: time, duration: duration, rate: rate, isAd: isAd)
            switch skipper.observe(sample, wall: wall, categories: [.sponsor]) {
            case .lookUp(let id)?: lookUps.append(id)
            case .skip(_, let element, let to)?:
                #expect(element == "1")
                skips.append(to)
                skipper.moved()
            case nil: break
            }
        }

        mutating func play(from start: Double, to end: Double) {
            var time = start
            while time < end {
                sample(time)
                time += 0.25
                wall += 0.25
            }
        }
    }

    @Test("Playing the video asks once and skips a marked part as playback reaches it")
    func skips() {
        var player = Player()
        // An embed that only sits in the page asks nothing: its visitor may never play it.
        player.sample(0, rate: 0)
        #expect(player.lookUps.isEmpty)
        player.play(from: 0, to: 2)
        player.skipper.set(segments: [Self.sponsor], for: Self.id)
        player.play(from: 2, to: 8.5)
        #expect(player.lookUps == [Self.id])
        #expect(player.skips.first == 16)
    }

    @Test("A seek into a marked part plays it, as in the native player")
    func seek() {
        var player = Player()
        player.play(from: 0, to: 2)
        player.skipper.set(segments: [Self.sponsor], for: Self.id)
        player.play(from: 10, to: 16)
        #expect(player.skips.isEmpty)
    }

    @Test("An ad in the video's element is never skipped in, by the player's mark or by its length")
    func adsAreLeftAlone() {
        for marked in [true, false] {
            var player = Player()
            player.play(from: 0, to: 1)
            player.skipper.set(segments: [Self.sponsor], for: Self.id)
            player.isAd = marked
            player.load = 1
            // An unmarked ad gives itself away by its length alone.
            player.duration = marked ? 600 : 20
            player.play(from: 0, to: 20)
            #expect(player.skips.isEmpty, "marked: \(marked)")
        }
    }

    @Test("A part right after an ad in the middle is still skipped: the ad's time does not count")
    func adDoesNotShiftTheTime() {
        for marked in [true, false] {
            var player = Player()
            player.play(from: 0, to: 2)
            player.skipper.set(segments: [Self.sponsor], for: Self.id)
            player.play(from: 2, to: 8)
            (player.isAd, player.load, player.duration) = (marked, 1, 20)
            player.play(from: 0, to: 20)
            (player.isAd, player.load, player.duration) = (false, 2, 600)
            player.play(from: 8, to: 8.3)
            #expect(player.skips == [16], "marked: \(marked)")
        }
    }

    @Test("An unmarked ad before the video, seen before the segments came, does not hide a read at 0 s")
    func prerollBeforeTheAnswer() {
        var player = Player()
        player.duration = 20
        player.play(from: 0, to: 20)
        player.skipper.set(
            segments: [SponsorSegment(start: 0, end: 5, category: .sponsor, id: "b", videoDuration: 600)], for: Self.id)
        (player.load, player.duration) = (1, 600)
        player.sample(0.1)
        #expect(player.skips == [5])
    }

    @Test("The next video's address over the last one's picture: nothing is skipped until it plays")
    func singlePageNavigation() {
        let next = "aqz-KE-bpKQ"
        // With and without the length SponsorBlock marked the part in.
        for length in [Optional(300.0), nil] {
            var player = Player()
            player.play(from: 0, to: 9)
            player.video = next
            player.play(from: 9, to: 9.5)
            #expect(player.lookUps == [Self.id, next])
            let read = SponsorSegment(start: 10, end: 20, category: .sponsor, id: "c", videoDuration: length)
            // The last video's answer, late, is not the next one's.
            player.skipper.set(segments: [Self.sponsor], for: Self.id)
            player.skipper.set(segments: [read], for: next)
            player.play(from: 9.5, to: 11)
            #expect(player.skips.isEmpty, "skipped in the last video (length \(String(describing: length)))")
            (player.load, player.duration) = (1, 300)
            player.play(from: 0, to: 10.3)
            #expect(player.skips == [20], "the next video's part was not skipped")
        }
    }

    @Test("Undo plays the part and stays; it is offered for half a minute, and never into an ad")
    func undo() throws {
        var player = Player()
        let nothing = player.skipper.undo()
        #expect(nothing == nil)
        player.play(from: 0, to: 2)
        player.skipper.set(segments: [Self.sponsor], for: Self.id)
        player.play(from: 2, to: 8.2)
        #expect(player.skips == [16])
        let skippedAt = player.wall
        player.play(from: 16, to: 17)
        #expect(player.skipper.offersUndo(at: skippedAt + 20))
        #expect(!player.skipper.offersUndo(at: skippedAt + 40))
        player.isAd = true
        player.sample(1)
        #expect(!player.skipper.offersUndo(at: skippedAt + 5))
        let duringAd = player.skipper.undo()
        #expect(duringAd == nil)
        player.isAd = false
        player.sample(17)
        let answer = player.skipper.undo()
        let undone = try #require(answer)
        #expect(undone.element == "1")
        #expect(undone.to == 8)
        player.skipper.moved()
        player.play(from: 8, to: 16)
        #expect(player.skips == [16], "the part the viewer took back was skipped again")
        #expect(!player.skipper.offersUndo(at: player.wall))
    }

    @Test("A sample taken before a skip landed is of the old place: the part is not taken for one sought into")
    func samplesUnderWay() {
        var skipper = PageSponsorSkipper()
        func at(_ time: Double) -> PageVideoSample {
            PageVideoSample(
                element: "1", load: 0, videoID: Self.id, time: time, duration: 600, rate: 1, isAd: false)
        }
        _ = skipper.observe(at(7), wall: 0, categories: [.sponsor])
        skipper.set(segments: [Self.sponsor], for: Self.id)
        let first = skipper.observe(at(8), wall: 1, categories: [.sponsor])
        #expect(first == .skip(Self.sponsor, element: "1", to: 16))
        let underWay = skipper.observe(at(8.25), wall: 1.2, categories: [.sponsor])
        #expect(underWay == nil)
        skipper.moved()
        _ = skipper.observe(at(16), wall: 1.4, categories: [.sponsor])
        // Rewound to before it and played on, it is skipped again, as in the native player.
        _ = skipper.observe(at(7.5), wall: 1.6, categories: [.sponsor])
        let again = skipper.observe(at(8.1), wall: 2.2, categories: [.sponsor])
        #expect(again == .skip(Self.sponsor, element: "1", to: 16))
    }

    @Test("A posted sample is read with its frame's video; anything else is not a sample")
    func message() throws {
        let body: [String: Any] = [
            "frame": "f", "event": "time", "id": "3", "load": 2, "time": 7.5, "duration": 600, "rate": 1,
            "ad": true, "page": "https://m.youtube.com/watch?v=\(Self.id)", "link": "",
        ]
        #expect(
            PageVideoSample(body: body)
                == PageVideoSample(
                    element: "3", load: 2, videoID: Self.id, time: 7.5, duration: 600, rate: 1, isAd: true))
        #expect(PageVideoSample(body: body.merging(["duration": -1]) { $1 })?.duration == nil)
        #expect(PageVideoSample(body: body.merging(["event": "play"]) { $1 }) == nil)
        #expect(PageVideoSample(body: "time") == nil)
    }

    @Test("An embed's video is the one its player names, since a playlist keeps its address")
    func embedVideo() {
        func video(_ page: String, _ link: String? = nil) -> String? {
            SponsorBlock.videoID(inFrame: URL(string: page), playerLink: link.flatMap(URL.init(string:)))
        }
        let other = "https://www.youtube.com/watch?v=aqz-KE-bpKQ"
        #expect(video("https://www.youtube-nocookie.com/embed/\(Self.id)?autoplay=1") == Self.id)
        #expect(video("https://www.youtube.com/embed/\(Self.id)", other) == "aqz-KE-bpKQ")
        #expect(video("https://www.youtube.com/embed/videoseries?list=PL1") == nil)
        #expect(video("https://www.youtube.com/embed/videoseries?list=PL1", other) == "aqz-KE-bpKQ")
        // On YouTube's own page the address is the video's; the link may still name the last one.
        #expect(video("https://m.youtube.com/watch?v=\(Self.id)", other) == Self.id)
        #expect(video("https://video.example/embed/\(Self.id)", other) == nil)
    }

    @Test("Only frames from YouTube are asked for their video's time")
    func frames() {
        let test = URL(string: "http://127.0.0.1:8123")
        #expect(SponsorBlock.mayHoldPlayer(host: "www.youtube-nocookie.com", port: 0))
        #expect(SponsorBlock.mayHoldPlayer(host: "m.youtube.com", port: 0))
        #expect(!SponsorBlock.mayHoldPlayer(host: "notyoutube.com", port: 0))
        #expect(!SponsorBlock.mayHoldPlayer(host: "127.0.0.1", port: 8123))
        #expect(SponsorBlock.mayHoldPlayer(host: "127.0.0.1", port: 8123, testServer: test))
        #expect(!SponsorBlock.mayHoldPlayer(host: "localhost", port: 8123, testServer: test))
    }
}
