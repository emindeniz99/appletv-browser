//
//  WebVTT.swift
//  BrowserCore
//
//  Subtitles for the native player. AVPlayer never sees a page's `<track>` files (they are not
//  part of an MP4 or an HLS stream), so the browser fetches the WebVTT file, parses it here and
//  draws the cues itself. The parser follows the WebVTT spec where it matters for reading
//  (header, cue timings, cue text) and drops styling, positions and regions, which a TV
//  subtitle line does not use.
//
//  An independent implementation of the WebVTT spec (W3C, WebVTT: The Web Video Text Tracks
//  Format): header checking, NOTE/STYLE/REGION blocks, strict timestamps and numeric entities.
//

import Foundation

/// One subtitle line or group of lines, shown from `start` until just before `end` (seconds).
public struct SubtitleCue: Codable, Equatable, Sendable {
    public var start: Double
    public var end: Double
    public var text: String

    public init(start: Double, end: Double, text: String) {
        self.start = start
        self.end = end
        self.text = text
    }
}

public enum WebVTT {

    /// The cues of a WebVTT file in start order, or nil when `source` is not WebVTT (an error
    /// page or an SRT file served in its place), so the player can say the track failed
    /// instead of showing nothing.
    public static func parse(_ source: String) -> [SubtitleCue]? {
        let text = source.hasPrefix("\u{FEFF}") ? String(source.dropFirst()) : source
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        // "WEBVTT" alone, or followed by a space or tab and a free-form title.
        guard let header = lines.first,
            header == "WEBVTT" || header.hasPrefix("WEBVTT ") || header.hasPrefix("WEBVTT\t")
        else { return nil }

        var cues: [SubtitleCue] = []
        var block: [String] = []
        // Header lines after the signature ("Kind: captions") have no timing, so they never
        // pass for a cue.
        for line in lines.dropFirst() + [""] {
            if line.isEmpty {
                if let cue = cue(from: block) { cues.append(cue) }
                block = []
            } else {
                block.append(line)
            }
        }
        // Sorting is stable, so cues that start together keep the file's order.
        return cues.enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
            .map(\.element)
    }

    /// A cue block: an optional identifier line, the timing line, then the text.
    private static func cue(from block: [String]) -> SubtitleCue? {
        guard let first = block.first,
            !first.hasPrefix("NOTE"), !first.hasPrefix("STYLE"), !first.hasPrefix("REGION"),
            let timingIndex = block.prefix(2).firstIndex(where: { $0.contains("-->") })
        else { return nil }
        let timing = block[timingIndex].components(separatedBy: "-->")
        guard timing.count == 2,
            let start = timestamp(timing[0].trimmingCharacters(in: .whitespaces)),
            // Cue settings ("line:85% align:start") follow the end time.
            let endField = timing[1].split(whereSeparator: { $0 == " " || $0 == "\t" }).first,
            let end = timestamp(String(endField)), end > start
        else { return nil }
        let text = plainText(block[(timingIndex + 1)...].joined(separator: "\n"))
        return text.isEmpty ? nil : SubtitleCue(start: start, end: end, text: text)
    }

    /// Seconds for "hh:mm:ss.ttt" (hours of any length) or "mm:ss.ttt". Minutes and seconds
    /// take two digits below 60 and the fraction three digits, as the spec requires; a comma
    /// before the fraction, as in SRT, is accepted.
    static func timestamp(_ string: String) -> Double? {
        let parts = string.replacingOccurrences(of: ",", with: ".").split(
            separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3 else { return nil }
        let secondsPart = parts[parts.count - 1].split(separator: ".", omittingEmptySubsequences: false)
        guard secondsPart.count == 2, secondsPart[0].count == 2, secondsPart[1].count == 3,
            let seconds = Int(secondsPart[0]), seconds < 60, let millis = Int(secondsPart[1]),
            parts[parts.count - 2].count == 2, let minutes = Int(parts[parts.count - 2]), minutes < 60
        else { return nil }
        var hours = 0
        if parts.count == 3 {
            guard parts[0].count >= 2, let value = Int(parts[0]) else { return nil }
            hours = value
        }
        guard seconds >= 0, minutes >= 0, hours >= 0, millis >= 0 else { return nil }
        // In Double: the file is the page's, and its hours times 3600 can overflow Int.
        return Double(hours) * 3600 + Double(minutes * 60 + seconds) + Double(millis) / 1000
    }

    /// Cue text without markup: tags (`<v Name>`, `<i>`, `<c.yellow>`, `<00:00:01.000>`) go, a
    /// line-break tag (`<br>`, which WebVTT lacks but files converted from SubRip carry) is a line
    /// break, override blocks left by such a conversion (`{\an8}`) go, character references are
    /// decoded, and each line is trimmed (`CueText.tidy`).
    public static func plainText(_ payload: String) -> String {
        var output = ""
        var tag: String?
        for character in payload {
            if tag != nil {
                if character == ">" {
                    if CueText.isLineBreak(tag ?? "") { output.append("\n") }
                    tag = nil
                } else {
                    tag?.append(character)
                }
            } else if character == "<" {
                tag = ""
            } else {
                output.append(character)
            }
        }
        return CueText.tidy(decodeEntities(SubRip.withoutMarkup(output)))
    }

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}",
        "lrm": "\u{200E}", "rlm": "\u{200F}",
        // Punctuation that files written from web pages spell as HTML does.
        "hellip": "\u{2026}", "ndash": "\u{2013}", "mdash": "\u{2014}", "lsquo": "\u{2018}", "rsquo": "\u{2019}",
        "ldquo": "\u{201C}", "rdquo": "\u{201D}",
    ]

    /// `&amp;`, `&#233;`, `&#x1F600;` and the names above decoded; anything else stays as typed.
    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var output = ""
        var rest = Substring(text)
        while let amp = rest.firstIndex(of: "&") {
            output += rest[..<amp]
            let after = rest[rest.index(after: amp)...]
            if let semicolon = after.prefix(10).firstIndex(of: ";"),
                let decoded = entity(String(after[..<semicolon]))
            {
                output += decoded
                rest = after[after.index(after: semicolon)...]
            } else {
                output += "&"
                rest = after
            }
        }
        return output + rest
    }

    private static func entity(_ name: String) -> String? {
        if let named = namedEntities[name] { return named }
        guard name.hasPrefix("#") else { return nil }
        let digits = name.dropFirst()
        let value = digits.first == "x" || digits.first == "X" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
        return value.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
    }
}

/// What every subtitle format does to a cue's text once its own markup is gone (`WebVTT.plainText`,
/// `SubRip.cleaned`, which SubStation uses too): a viewer sees lines of words, never markup.
enum CueText {
    /// Whether `inside`, the text between `<` and `>`, is a line-break tag: `br`, `br/`, `br /`,
    /// `/br` or `br` with attributes, in any case.
    static func isLineBreak(_ inside: some StringProtocol) -> Bool {
        let name = inside.drop { $0 == "/" }
        guard name.prefix(2).lowercased() == "br" else { return false }
        let rest = name.dropFirst(2)
        return rest.isEmpty || rest.first == "/" || rest.first?.isWhitespace == true
    }

    /// `text` with the bare word `BR` as a line break (`bareLineBreaks`), each line trimmed and
    /// empty lines dropped.
    static func tidy(_ text: String) -> String {
        bareLineBreaks(text).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// A line break written as the bare letters `BR`: a file whose `<BR>` tags lost their angle
    /// brackets before it was published. A film site's WebVTT file did (2026-12-17, 80 of its
    /// 3,384 cues), so the site's own player and the native one both drew "BR" between two lines:
    /// on its own ("Fine. BR -Is it?"), or glued to the words around it ("Fine.BRIs it?",
    /// "wordBRword"). The capital pair counts where no word has it: after the start, a space,
    /// punctuation or a small letter, and before the end, a space, the next speaker's dash, a small
    /// letter or a capitalised word. All capitals (`COBRA`, `BRAVO`, `BRB`), a name
    /// (`SITE.COM.BR`) and a road number (`BR-116`) stay.
    static func bareLineBreaks(_ text: String) -> String {
        guard text.contains("BR") else { return text }
        let characters = Array(text)
        var output = ""
        var index = 0
        while index < characters.count {
            if isBareBreak(characters, at: index) {
                while let last = output.last, last.isWhitespace, last != "\n" { output.removeLast() }
                output.append("\n")
                index += 2
                while index < characters.count, characters[index].isWhitespace, characters[index] != "\n" { index += 1 }
            } else {
                output.append(characters[index])
                index += 1
            }
        }
        return output
    }

    private static func isBareBreak(_ characters: [Character], at index: Int) -> Bool {
        guard index + 1 < characters.count, characters[index] == "B", characters[index + 1] == "R" else { return false }
        if index > 0 {
            let before = characters[index - 1]
            if before == "." {
                // "SITE.COM.BR": a full stop inside a capitalised name, not a sentence's end.
                if index > 1, characters[index - 2].isUppercase { return false }
            } else if before.isUppercase || before.isNumber
                || !(before.isLetter || before.isWhitespace || before.isPunctuation)
            {
                return false
            }
        }
        let after = index + 2
        guard after < characters.count else { return true }
        let next = characters[after]
        let following = after + 1 < characters.count ? characters[after + 1] : nil
        if next.isWhitespace || next.isLowercase { return true }
        // The next line's capitalised first word ("BRIs"), not a word in capitals ("BRAVO").
        if next.isUppercase { return following?.isLowercase == true }
        // The next speaker's dash, not a number's ("BR-116").
        return next == "-" && following?.isNumber != true
    }
}

/// The cues of one track, asked for the text to show at a playback time.
public struct SubtitleTimeline: Sendable {
    public let cues: [SubtitleCue]

    public init(cues: [SubtitleCue]) {
        self.cues = cues.sorted { $0.start < $1.start }
    }

    /// Every cue showing at `time`, in start order, one per line; nil when none is. A cue
    /// shows from its start up to, not including, its end, so back-to-back cues never overlap.
    public func text(at time: Double) -> String? {
        guard time.isFinite else { return nil }
        // Cues are sorted by start, so only those before the first later start can show.
        var low = 0
        var high = cues.count
        while low < high {
            let mid = (low + high) / 2
            if cues[mid].start <= time { low = mid + 1 } else { high = mid }
        }
        let showing = cues[..<low].filter { time < $0.end }.map(\.text)
        return showing.isEmpty ? nil : showing.joined(separator: "\n")
    }
}
