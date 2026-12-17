import BrowserCore
import Testing

/// After a long seek on a film site's stream, AVFoundation asked the browser's loader for the same
/// four I-frame byte ranges about 55 times a second for 40 s, each answered with a redirect it
/// fetched again, and the address log of the loop pushed every earlier line out of the 128 KB
/// diagnostics files (docs/bugs/2026-12-05-film-source-stalls-after-seek.md). The guard refuses
/// such repeats and turns the flood into two log lines; a stream that plays must never meet it.
@Suite struct RequestRepeatsTests {
    private static let range = "seg-33-f1-v1-a2.ts bytes=564-9775"

    /// The loop as the device trace had it: `perSecond` requests for `key`, evenly spread over
    /// `seconds`, from `start`.
    private static func loop(
        _ repeats: inout RequestRepeats, _ key: String = range, perSecond: Int, seconds: Int, start: Double = 100
    ) -> [RequestRepeats.Verdict] {
        var verdicts: [RequestRepeats.Verdict] = []
        for n in 0..<(perSecond * seconds) {
            verdicts.append(repeats.record(key, label: "segment", at: start + Double(n) / Double(perSecond)))
        }
        return verdicts
    }

    @Test("55 requests a second for 40 s: ten a second answered, the rest refused, one loop logged once")
    func theDeviceLoop() throws {
        var repeats = RequestRepeats()
        let verdicts = Self.loop(&repeats, perSecond: 55, seconds: 40)
        let answered = verdicts.filter { $0 == .answer }.count
        let starts = verdicts.filter { $0 == .refuse(startsLoop: true) }.count
        // A second's first ten go on to the server; the 45 after them never reach it.
        #expect(answered == 40 * RequestRepeats.limit)
        #expect(starts == 1)
        // Still looping: nothing has ended yet, so nothing more is logged.
        #expect(repeats.ended(at: 140).isEmpty)
        let ended = repeats.ended(at: 145)
        #expect(ended.count == 1)
        let loop = try #require(ended.first)
        #expect(loop.requests == 2_200)
        #expect(loop.refused == 2_200 - 400)
        #expect(loop.logLine == "Native player loader: the same segment was asked for 2200 times in 40 s; 1800 refused")
        // Reported once.
        #expect(repeats.ended(at: 200).isEmpty)
    }

    @Test("A film that plays and seeks never meets the guard")
    func normalPlaybackIsAnswered() {
        var repeats = RequestRepeats()
        var verdicts: [RequestRepeats.Verdict] = []
        // 360 segments, each asked for once, two of its I-frame ranges twice; a seek cancels and
        // asks the segment it lands in three times within the second.
        for segment in 0..<360 {
            let at = Double(segment) * 10
            verdicts.append(repeats.record("seg-\(segment).ts", label: "segment", at: at))
            for range in ["bytes=564-9000", "bytes=100000-110000"] {
                verdicts.append(repeats.record("seg-\(segment).ts \(range)", label: "segment", at: at + 1))
                verdicts.append(repeats.record("seg-\(segment).ts \(range)", label: "segment", at: at + 1.1))
            }
            for n in 0..<3 {
                let time = at + 5 + Double(n) * 0.2
                verdicts.append(repeats.record("seg-\(segment).ts", label: "segment", at: time))
            }
        }
        #expect(verdicts.allSatisfy { $0 == .answer })
        #expect(repeats.ended(at: nil).isEmpty)
    }

    @Test("Ten a second is answered; the eleventh within the second is not")
    func theLimit() {
        var repeats = RequestRepeats()
        let verdicts = Self.loop(&repeats, perSecond: 11, seconds: 1)
        #expect(Array(verdicts.prefix(10)).allSatisfy { $0 == .answer })
        #expect(verdicts.last == .refuse(startsLoop: true))
    }

    @Test("Byte ranges of one segment count apart: two I-frames in one segment are not a loop")
    func rangesCountApart() {
        var repeats = RequestRepeats()
        var verdicts: [RequestRepeats.Verdict] = []
        for n in 0..<16 {
            verdicts.append(repeats.record("seg-1.ts bytes=564-4000", label: "segment", at: 10 + Double(n) * 0.06))
            verdicts.append(repeats.record("seg-1.ts bytes=90000-99000", label: "segment", at: 10 + Double(n) * 0.06))
        }
        // Each range was asked for 16 times in a second: both loop, each on its own.
        #expect(verdicts.filter { $0 == .refuse(startsLoop: true) }.count == 2)
        #expect(repeats.ended(at: nil).count == 2)
    }

    @Test("After a loop the address is answered again: a new item asking for it once is not refused")
    func answeredAfterTheLoop() {
        var repeats = RequestRepeats()
        _ = Self.loop(&repeats, perSecond: 55, seconds: 5)
        // The recovery ladder's new item, 3 s later, asks for the same range once.
        #expect(repeats.record(Self.range, label: "segment", at: 108) == .answer)
    }

    @Test("A loop still running when the player closes is reported then")
    func reportedAtClose() {
        var repeats = RequestRepeats()
        _ = Self.loop(&repeats, perSecond: 30, seconds: 3)
        let ended = repeats.ended(at: nil)
        #expect(ended.count == 1)
        #expect(ended.first?.requests == 90)
        #expect(ended.first?.refused == 60)
    }

    @Test("A loop that went quiet and came back is logged as two")
    func twoLoops() {
        var repeats = RequestRepeats()
        _ = Self.loop(&repeats, perSecond: 30, seconds: 2, start: 100)
        let second = Self.loop(&repeats, perSecond: 30, seconds: 2, start: 110)
        #expect(second.filter { $0 == .refuse(startsLoop: true) }.count == 1)
        let ended = repeats.ended(at: nil)
        #expect(ended.map(\.requests) == [60, 60])
    }

    @Test("The log lines never carry the address")
    func linesWithoutTheAddress() {
        var repeats = RequestRepeats()
        _ = Self.loop(&repeats, "https://media.example/seg-1.ts?token=secret bytes=0-9", perSecond: 30, seconds: 1)
        let lines = repeats.ended(at: nil).map(\.logLine) + [RequestRepeats.startLine(label: "segment")]
        #expect(lines.allSatisfy { !$0.contains("media.example") && !$0.contains("token") })
    }
}
