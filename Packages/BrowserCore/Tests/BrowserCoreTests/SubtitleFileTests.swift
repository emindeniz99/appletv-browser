import Foundation
import Testing

@testable import BrowserCore

/// The owner picks a subtitle file on the phone for the film playing on the TV. Most are SubRip
/// files, many of them old: Windows line ends, a byte order mark, numbers that do not count, tags,
/// cues that overlap, and Turkish text in Windows-1254 rather than UTF-8. Each of those must give
/// the cues a player shows, at their times, with the letters right; anything else must fail
/// rather than show nothing.
@Suite struct SubtitleTextTests {
    /// "Şişli'de ığdır, İğne, Ğ" as Windows-1254 writes it: every letter where 1254 and 1252 differ.
    private static let turkish1254: [UInt8] = [
        0xDE, 0x69, 0xFE, 0x6C, 0x69, 0x27, 0x64, 0x65, 0x20, 0xFD, 0xF0, 0x64, 0xFD, 0x72, 0x2C, 0x20, 0xDD, 0xF0,
        0x6E, 0x65, 0x2C, 0x20, 0xD0,
    ]
    private static let turkish = "Şişli'de ığdır, İğne, Ğ"

    @Test("UTF-8 is read with or without its byte order mark, and the mark is not part of the text")
    func utf8() throws {
        let plain = try #require(SubtitleText.decode(Data("Çok güzel".utf8)))
        #expect(plain.text == "Çok güzel" && plain.encoding == .utf8)
        let marked = try #require(SubtitleText.decode(Data([0xEF, 0xBB, 0xBF] + Array("Çok güzel".utf8))))
        #expect(marked.text == "Çok güzel" && marked.encoding == .utf8)
    }

    @Test("UTF-16 is read by its byte order mark, little- and big-endian")
    func utf16() throws {
        let little = try #require(SubtitleText.decode(Data([0xFF, 0xFE, 0x5F, 0x01, 0x31, 0x01])))
        #expect(little.text == "şı" && little.encoding == .utf16LittleEndian)
        let big = try #require(SubtitleText.decode(Data([0xFE, 0xFF, 0x01, 0x5F, 0x01, 0x31])))
        #expect(big.text == "şı" && big.encoding == .utf16BigEndian)
        #expect(SubtitleText.decode(Data([0xFF, 0xFE, 0x41])) == nil, "an odd byte count is not UTF-16")
    }

    @Test("Bytes that are not UTF-8 and hold Turkish letters are Windows-1254")
    func windows1254() throws {
        let read = try #require(SubtitleText.decode(Data(Self.turkish1254)))
        #expect(read.encoding == .windows1254)
        #expect(read.text == Self.turkish)
    }

    @Test("Western European text without those six letters is Windows-1252, and its letters and quotes are right")
    func windows1252() throws {
        // "Ça a été « déjà » vu… “ok”" with 1252's own quotes and ellipsis at 85, 93, 94.
        let bytes: [UInt8] = [
            0xC7, 0x61, 0x20, 0x61, 0x20, 0xE9, 0x74, 0xE9, 0x20, 0xAB, 0x20, 0x64, 0xE9, 0x6A, 0xE0, 0x20, 0xBB,
            0x20, 0x76, 0x75, 0x85, 0x20, 0x93, 0x6F, 0x6B, 0x94,
        ]
        let read = try #require(SubtitleText.decode(Data(bytes)))
        #expect(read.encoding == .windows1252)
        #expect(read.text == "Ça a été « déjà » vu… “ok”")
    }

    @Test("Ž or ž, which Windows-1254 lacks, make a file Windows-1252 even with ð or þ in it")
    func windows1252ByItsOwnLetters() throws {
        // "Žurð": a Ž (8E) and an ð (F0), which 1254 would read as ğ.
        let read = try #require(SubtitleText.decode(Data([0x8E, 0x75, 0x72, 0xF0])))
        #expect(read.encoding == .windows1252)
        #expect(read.text == "Žurð")
    }

    @Test("The same Turkish bytes read as Windows-1252 would be wrong: the choice is what decides")
    func choiceMatters() {
        #expect(SubtitleText.codePage(of: Self.turkish1254) == .windows1254)
        #expect(SubtitleText.codePage(of: Array("plain ascii".utf8)) == .windows1252)
    }
}

@Suite struct SubRipTests {
    @Test("A plain SubRip file: numbers, comma milliseconds, blank lines between blocks")
    func plain() throws {
        let file = "1\n00:00:01,000 --> 00:00:02,500\nHello\n\n2\n00:00:03,000 --> 00:00:04,000\nTwo\nlines\n"
        let cues = try #require(Self.cues(file))
        let expected = [
            SubtitleCue(start: 1, end: 2.5, text: "Hello"), SubtitleCue(start: 3, end: 4, text: "Two\nlines"),
        ]
        #expect(cues == expected)
    }

    @Test("Windows line ends and a byte order mark change nothing")
    func crlfAndBOM() throws {
        let file = "1\r\n00:00:01,000 --> 00:00:02,000\r\nHello\r\n\r\n2\r\n00:00:03,000 --> 00:00:04,000\r\nAgain\r\n"
        let marked = Data([0xEF, 0xBB, 0xBF]) + Data(file.utf8)
        let parsed = try SubtitleFile.read(marked).get()
        #expect(parsed.format == .subRip)
        #expect(parsed.cues.map(\.text) == ["Hello", "Again"])
        #expect(parsed.cues[0].start == 1)
    }

    @Test("Tags and override blocks go; other angle brackets and braces stay as text")
    func markup() throws {
        let file = """
            1
            00:00:01,000 --> 00:00:02,000
            {\\an8}<i>Up</i> <b>here</b> <font color="#ffff00">now</font>
            <U>under</U> a < b {not a tag} <3

            """
        let cues = try #require(Self.cues(file))
        #expect(cues.first?.text == "Up here now\nunder a < b {not a tag} <3")
    }

    @Test(
        "A line-break tag in any spelling is a line break, never shown as text",
        arguments: ["<br>", "<BR>", "<br/>", "<br />", " <BR /> ", "</br>"])
    func lineBreakTag(tag: String) throws {
        // Kept as text before, a viewer read "<br>" between two speakers' lines.
        let cues = try #require(Self.cues("1\n00:00:01,000 --> 00:00:02,000\n-Fine.\(tag)-Is it?\n"))
        #expect(cues.first?.text == "-Fine.\n-Is it?")
    }

    @Test("Character references are decoded, not shown as typed; a bare & stays")
    func entities() throws {
        let cues = try #require(
            Self.cues("1\n00:00:01,000 --> 00:00:02,000\nTom &amp; Jerry&nbsp;&#33; It&rsquo;s R&D\n"))
        #expect(cues.first?.text == "Tom & Jerry\u{00A0}! It’s R&D")
    }

    @Test("A bare BR where the file lost its tag's brackets is a line break")
    func bareBR() throws {
        let cues = try #require(Self.cues("1\n00:00:01,000 --> 00:00:02,000\n-Fine. BR -Is it?\n"))
        #expect(cues.first?.text == "-Fine.\n-Is it?")
    }

    @Test("Overlapping cues both show, one per line, in start order")
    func overlapping() throws {
        let file = "1\n00:00:01,000 --> 00:00:05,000\nLong one\n\n2\n00:00:02,000 --> 00:00:03,000\nShort one\n"
        let timeline = SubtitleTimeline(cues: try #require(Self.cues(file)))
        #expect(timeline.text(at: 2.5) == "Long one\nShort one")
        #expect(timeline.text(at: 4) == "Long one")
    }

    @Test("Hours past 99, a full stop, and one or two fraction digits are read as players read them")
    func times() {
        #expect(SubRip.time("100:00:00,000") == 360_000)
        #expect(SubRip.time("123:04:05,678") == 442_800 + 245.678)
        #expect(SubRip.time("00:00:01.500") == 1.5)
        #expect(SubRip.time("00:00:01,5") == 1.5)
        #expect(SubRip.time("0:0:1,25") == 1.25)
        #expect(SubRip.time("00:00:01") == 1)
        for bad in ["00:60:00,000", "00:00:60,000", "00:00:01,0000", "-1:00:00,000", "00:00", "a:b:c", "00:+1:00,000"] {
            #expect(SubRip.time(bad) == nil, "\(bad)")
        }
    }

    @Test("Missing numbers, a missing blank line, a number line in the wrong place, and a blank line inside a cue")
    func loose() throws {
        let file = """
            00:00:01,000 --> 00:00:02,000
            No number
            7
            00:00:03,000 --> 00:00:04,000
            Missing blank line above

            still the same cue
            00:00:05,000 --> 00:00:06,000 X1:100 X2:200 Y1:10 Y2:20
            With positions
            """
        let cues = try #require(Self.cues(file))
        #expect(cues.map(\.text) == ["No number", "Missing blank line above\nstill the same cue", "With positions"])
        #expect(cues.map(\.start) == [1, 3, 5])
    }

    @Test("A cue that ends before it starts, or has no text, is left out")
    func dropsEmpty() throws {
        let file =
            "1\n00:00:05,000 --> 00:00:04,000\nBackwards\n\n2\n00:00:06,000 --> 00:00:07,000\n\n\n"
            + "3\n00:00:08,000 --> 00:00:09,000\nKept\n"
        #expect(try #require(Self.cues(file)).map(\.text) == ["Kept"])
    }

    @Test("A Windows-1254 SubRip file shows its Turkish letters")
    func turkishFile() throws {
        var bytes = Array("1\r\n00:00:01,000 --> 00:00:02,000\r\n".utf8)
        bytes += [0xDE, 0x69, 0xFE, 0x6C, 0x69, 0x20, 0xFD, 0xF0, 0x64, 0xFD, 0x72] + Array("\r\n".utf8)
        let parsed = try SubtitleFile.read(Data(bytes)).get()
        #expect(parsed.encoding == .windows1254)
        #expect(parsed.cues.first?.text == "Şişli ığdır")
    }

    private static func cues(_ text: String) -> [SubtitleCue]? {
        try? SubtitleFile.read(Data(text.utf8)).get().cues
    }
}

@Suite struct SubtitleFileFormatTests {
    @Test("A WebVTT file is read as WebVTT whatever its name, and keeps the WebVTT rules")
    func webVTT() throws {
        let parsed = try SubtitleFile.read(Data("WEBVTT\n\n00:01.000 --> 00:02.000\n<v Ann>Hi &amp; bye\n".utf8)).get()
        #expect(parsed.format == .webVTT)
        #expect(parsed.cues == [SubtitleCue(start: 1, end: 2, text: "Hi & bye")])
    }

    @Test("Advanced SubStation: Dialogue lines by the Format line, commas in the text, overrides and \\N")
    func substation() throws {
        let file = """
            [Script Info]
            Title: Test

            [V4+ Styles]
            Format: Name, Fontname
            Style: Default,Arial

            [Events]
            Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
            Comment: 0,0:00:00.00,0:00:09.00,Default,,0,0,0,,A comment
            Dialogue: 0,0:00:01.00,0:00:02.50,Default,,0,0,0,,{\\i1}Hello{\\i0}, world\\Nsecond line
            Dialogue: 0,0:00:03.00,0:00:04.00,Default,,0,0,0,,{\\p1}m 0 0 l 100 0 100 100{\\p0}
            Dialogue: 0,1:00:00.25,1:00:01.00,Default,,0,0,0,,Late
            """
        let parsed = try SubtitleFile.read(Data(file.utf8)).get()
        #expect(parsed.format == .substation)
        let expected = [
            SubtitleCue(start: 1, end: 2.5, text: "Hello, world\nsecond line"),
            SubtitleCue(start: 3600.25, end: 3601, text: "Late"),
        ]
        #expect(parsed.cues == expected)
    }

    @Test(
        "Two speakers split by a line-break tag show on two lines in every format a file can be",
        arguments: [
            "1\n00:00:01,000 --> 00:00:02,000\n-Fine.<br>-Is it?\n",
            "WEBVTT\n\n00:01.000 --> 00:02.000\n-Fine.<br>-Is it?\n",
            "[Script Info]\n[Events]\nFormat: Layer, Start, End, Style, Text\n"
                + "Dialogue: 0,0:00:01.00,0:00:02.00,Default,-Fine.<br>-Is it?\n",
        ])
    func lineBreakTagInEveryFormat(file: String) throws {
        let cues = try SubtitleFile.read(Data(file.utf8)).get().cues
        #expect(cues == [SubtitleCue(start: 1, end: 2, text: "-Fine.\n-Is it?")])
    }

    @Test("SubStation Alpha (v4, .ssa) reads the same way")
    func ssa() throws {
        let file =
            "[Script Info]\n[Events]\nFormat: Marked, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n"
            + "Dialogue: Marked=0,0:00:05.10,0:00:06.00,Default,,0000,0000,0000,,Old style\n"
        let cues = try SubtitleFile.read(Data(file.utf8)).get().cues
        #expect(cues == [SubtitleCue(start: 5.1, end: 6, text: "Old style")])
    }

    @Test("A file with no cue, or one over 2 MB, fails and says which")
    func failures() {
        #expect(SubtitleFile.read(Data("just some text\nno timings".utf8)) == .failure(.unreadable))
        #expect(SubtitleFile.read(Data("WEBVTT\n\nNOTE nothing\n".utf8)) == .failure(.unreadable))
        #expect(SubtitleFile.read(Data()) == .failure(.unreadable))
        #expect(SubtitleFile.read(Data(count: SubtitleFile.maxBytes + 1)) == .failure(.tooLarge))
    }

    @Test("The name shown is the file's own, one line, never empty")
    func displayName() {
        #expect(SubtitleFile.displayName("Film.2024.tr.srt") == "Film.2024.tr.srt")
        #expect(SubtitleFile.displayName("folder/inner/Film.srt") == "Film.srt")
        #expect(SubtitleFile.displayName("two\nlines.srt") == "twolines.srt")
        #expect(SubtitleFile.displayName("  ") == nil)
        #expect(SubtitleFile.displayName(nil) == nil)
        #expect(SubtitleFile.displayName(String(repeating: "x", count: 300))?.count == 80)
    }

    @Test("An entry comes back from its stored form unchanged")
    func entryRoundTrip() throws {
        let entry = SubtitleFile.Entry(name: "a.srt", cues: [SubtitleCue(start: 1, end: 2, text: "Şı <3")])
        #expect(SubtitleFile.Entry(name: "a.srt", encoded: entry.encoded) == entry)
        #expect(entry.size == entry.encoded.count + 5)
    }
}

/// Private tabs keep their files in memory, with the store's caps, so a private session cannot
/// grow without end either.
@Suite struct SubtitleFileMemoryTests {
    private func entry(_ name: String, bytes: Int = 10) -> SubtitleFile.Entry {
        let text = String(repeating: "x", count: bytes)
        return SubtitleFile.Entry(name: name, cues: [SubtitleCue(start: 0, end: 1, text: text)])
    }

    @Test("Kept per video, replaced by a later file, nil forgets it")
    func perVideo() {
        var memory = SubtitleFile.Memory()
        memory.set(entry("a"), forKey: "1")
        memory.set(entry("b"), forKey: "1")
        #expect(memory.entry(forKey: "1")?.name == "b" && memory.count == 1)
        memory.set(nil, forKey: "1")
        #expect(memory.entry(forKey: "1") == nil && memory.count == 0)
    }

    @Test("Past 20 files the oldest go; one written again counts as new")
    func keepsNewest() {
        var memory = SubtitleFile.Memory()
        for n in 0..<SubtitleFile.maxEntries { memory.set(entry("\(n)"), forKey: "\(n)") }
        memory.set(entry("0 again"), forKey: "0")
        memory.set(entry("new"), forKey: "new")
        #expect(memory.count == SubtitleFile.maxEntries)
        #expect(memory.entry(forKey: "0")?.name == "0 again")
        #expect(memory.entry(forKey: "1") == nil, "the oldest after 0 was rewritten")
    }

    @Test("Past 8 MB in all the oldest go, and the newest stays")
    func sizeCap() {
        var memory = SubtitleFile.Memory()
        let big = SubtitleFile.maxStoredBytes / 3
        for n in 0..<4 { memory.set(entry("\(n)", bytes: big), forKey: "\(n)") }
        #expect(memory.size <= SubtitleFile.maxStoredBytes)
        #expect(memory.entry(forKey: "0") == nil && memory.entry(forKey: "3") != nil)
        memory.set(entry("huge", bytes: SubtitleFile.maxStoredBytes + 1), forKey: "huge")
        #expect(memory.count == 1 && memory.entry(forKey: "huge") != nil)
    }
}
