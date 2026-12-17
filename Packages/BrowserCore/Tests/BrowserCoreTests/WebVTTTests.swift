import BrowserCore
import Foundation
import Testing

/// The native player shows a page's WebVTT subtitles itself, because AVPlayer never sees `<track>` files. A
/// parsing slip shows the wrong line at the wrong time, or nothing, so these tests pin what a viewer reads.
@Suite struct WebVTTTests {
    @Test("Cues come out with their times in seconds and their text without markup")
    func basicFile() throws {
        let cues = try #require(
            WebVTT.parse(
                """
                WEBVTT - Example

                NOTE A comment that is not a cue

                intro
                00:01.000 --> 00:04.500 line:85% align:center
                <v Narrator>Hello &amp; welcome</v>
                <i>second line</i>

                01:02:03.250 --> 01:02:05.000
                Later &lt;cue&gt;
                """))
        #expect(
            cues == [
                SubtitleCue(start: 1, end: 4.5, text: "Hello & welcome\nsecond line"),
                SubtitleCue(start: 3723.25, end: 3725, text: "Later <cue>"),
            ])
    }

    @Test("Windows and old Mac line endings, and a byte-order mark, read the same as Unix ones")
    func lineEndings() throws {
        let unix = "WEBVTT\n\n00:00.000 --> 00:01.000\nA\n\n00:01.000 --> 00:02.000\nB\n"
        let windows = "\u{FEFF}" + unix.replacingOccurrences(of: "\n", with: "\r\n")
        let mac = unix.replacingOccurrences(of: "\n", with: "\r")
        #expect(WebVTT.parse(windows) == WebVTT.parse(unix))
        #expect(WebVTT.parse(mac) == WebVTT.parse(unix))
        #expect(WebVTT.parse(unix)?.count == 2)
    }

    @Test(
        "A file that is not WebVTT is refused, so the player can say the track failed",
        arguments: ["<!doctype html><title>404</title>", "1\n00:00:01,000 --> 00:00:02,000\nSRT\n", "", "WEBVTTX\n"])
    func notWebVTT(source: String) {
        #expect(WebVTT.parse(source) == nil)
    }

    @Test("STYLE and REGION blocks are not shown as subtitles")
    func styleAndRegion() throws {
        let cues = try #require(
            WebVTT.parse(
                """
                WEBVTT

                STYLE
                ::cue { color: yellow }

                REGION
                id:bottom width:40%

                00:00.000 --> 00:02.000
                Shown
                """))
        #expect(cues.map(\.text) == ["Shown"])
    }

    @Test(
        "Broken timings drop only their own cue",
        arguments: [
            "00:05.000 --> 00:04.000", "00:05.000 --> 00:05.000", "0:01.000 --> 0:02.000", "00:61.000 --> 00:62.000",
            "00:01.00 --> 00:02.00", "00:01.000 -> 00:02.000",
        ])
    func brokenTiming(timing: String) throws {
        let cues = try #require(WebVTT.parse("WEBVTT\n\n\(timing)\nBroken\n\n00:10.000 --> 00:11.000\nGood\n"))
        #expect(cues.map(\.text) == ["Good"])
    }

    @Test("Cues are put in start order, keeping the file's order for equal starts")
    func ordering() throws {
        let cues = try #require(
            WebVTT.parse(
                "WEBVTT\n\n00:10.000 --> 00:12.000\nC\n\n00:01.000 --> 00:03.000\nA\n\n00:01.000 --> 00:02.000\nB\n"))
        #expect(cues.map(\.text) == ["A", "B", "C"])
    }

    @Test("Numeric character references decode; an unknown one stays as typed")
    func entities() {
        #expect(WebVTT.plainText("caf&#233; &#x1F600; &bogus; 5 &lt 6") == "café 😀 &bogus; 5 &lt 6")
    }

    @Test("Karaoke timestamps and class tags inside a cue are not shown")
    func innerTags() {
        #expect(WebVTT.plainText("<c.yellow>Never</c> <00:00:01.500>gonna") == "Never gonna")
    }

    @Test(
        "A line-break tag in any spelling puts the two speakers on two lines, not on one run-together line",
        arguments: ["<br>", "<BR>", "<br/>", "<br />", " <Br  /> ", "</br>", "<br clear=\"all\">"])
    func lineBreakTag(tag: String) {
        // WebVTT has no <br>, but files converted from SubRip keep it; dropped like any tag, it
        // glued "-Fine.-Is it?" together.
        #expect(WebVTT.plainText("-Fine.\(tag)-Is it?") == "-Fine.\n-Is it?")
    }

    @Test("Override blocks a SubRip conversion left in a WebVTT file are not shown; other braces are text")
    func overrideBlocks() {
        #expect(WebVTT.plainText("{\\an8}Up here {not a tag}") == "Up here {not a tag}")
    }

    @Test(
        "A bare BR where a file lost its tag's brackets is a line break, alone or glued to the words around it",
        arguments: [
            ("-Fine. BR -Is it?", "-Fine.\n-Is it?"), ("-Fine.BR-Is it?", "-Fine.\n-Is it?"),
            ("-Fine.\nBR\n-Is it?", "-Fine.\n-Is it?"), ("the long BR sentence", "the long\nsentence"),
            ("Why? BR Because.", "Why?\nBecause."), ("Fine.BRIs it?", "Fine.\nIs it?"),
            ("the longBRsentence", "the long\nsentence"), ("Well, BRmaybe", "Well,\nmaybe"),
        ])
    func bareBR(cue: String, shown: String) {
        #expect(WebVTT.plainText(cue) == shown)
    }

    @Test(
        "BR in a word in capitals, a name, a road number or a code is text, not a break",
        arguments: [
            "Sent from SITE.COM.BR", "Take the BR-116 north", "BRB", "ABR", "COBRA", "BRAVO!", "The BRCA gene", "BR9",
            "Br is bromine", "bR",
        ])
    func notBareBR(cue: String) {
        #expect(WebVTT.plainText(cue) == cue)
    }

    @Test("Punctuation spelled as HTML spells it reads as the punctuation")
    func namedPunctuation() {
        #expect(
            WebVTT.plainText("It&rsquo;s &ldquo;fine&rdquo; &ndash; really&hellip; &mdash;")
                == "It’s “fine” – really… —")
    }

    @Test("An hour count too large for whole seconds is read as a time, not a crash")
    func hugeHours() throws {
        // A subtitle file is whatever the page serves. Hours past 2.5e15 times 3600 overflowed
        // Int, and the trap took the app down with the native player open (crash-audit.md).
        let cues = try #require(
            WebVTT.parse("WEBVTT\n\n3000000000000000:00:00.000 --> 3000000000000001:00:00.000\nLate\n"))
        #expect(cues.map(\.text) == ["Late"])
        #expect(cues.first?.start == 3_000_000_000_000_000.0 * 3_600)
    }
}

@Suite struct SubtitleTimelineTests {
    private let timeline = SubtitleTimeline(cues: [
        SubtitleCue(start: 0, end: 4, text: "first"),
        SubtitleCue(start: 4, end: 8, text: "second"),
        SubtitleCue(start: 5, end: 6, text: "overlap"),
        SubtitleCue(start: 20, end: 22, text: "later"),
    ])

    @Test("A cue shows from its start up to, not including, its end, so back-to-back cues never stack")
    func boundaries() {
        #expect(timeline.text(at: 0) == "first")
        #expect(timeline.text(at: 3.999) == "first")
        #expect(timeline.text(at: 4) == "second")
    }

    @Test("Overlapping cues show together, in start order")
    func overlap() {
        #expect(timeline.text(at: 5.5) == "second\noverlap")
    }

    @Test("Gaps, the time before the first cue and after the last, and a broken time show nothing")
    func nothing() {
        #expect(timeline.text(at: 10) == nil)
        #expect(timeline.text(at: -1) == nil)
        #expect(timeline.text(at: 30) == nil)
        #expect(timeline.text(at: .nan) == nil)
    }

    @Test("A long cue that started before shorter ones still shows")
    func longCue() {
        let long = SubtitleTimeline(cues: [
            SubtitleCue(start: 0, end: 100, text: "sign"),
            SubtitleCue(start: 10, end: 11, text: "speech"),
        ])
        #expect(long.text(at: 50) == "sign")
        #expect(long.text(at: 10.5) == "sign\nspeech")
    }
}
