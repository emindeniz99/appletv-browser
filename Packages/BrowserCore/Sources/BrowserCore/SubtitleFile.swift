//
//  SubtitleFile.swift
//  BrowserCore
//
//  A subtitle file sent from the phone for the video in the native player (docs/engine.md, A
//  subtitle file from the phone): its bytes read as text (`SubtitleText`), then as SubRip (`.srt`),
//  WebVTT or Advanced SubStation (`.ass`, `.ssa`) into the cues the player draws (`SubtitleCue`).
//  The content decides the format, not the name: an `.srt` that is WebVTT inside reads as WebVTT.
//  Styling, positions and karaoke are dropped, as for a page's WebVTT. The file is remembered for
//  its video under `PlaybackResume.key`: in the profile's store for a normal tab, in `Memory` for
//  a private one.
//

import Foundation

public enum SubtitleFile {
    /// The largest file the phone may send, in bytes. A two-hour film's SubRip file is 50 to
    /// 150 KB, and a UTF-16 one twice that; 2 MB leaves room for a long series file without
    /// letting a wrong pick (a video, an archive) take the TV's memory.
    public static let maxBytes = 2 * 1024 * 1024
    /// The store and the private memory keep the files of this many videos, the newest.
    public static let maxEntries = 20
    /// And at most this many bytes of cues in all (`Entry.size`); past it the oldest go.
    public static let maxStoredBytes = 8 * 1024 * 1024

    public enum Format: String, Sendable, Equatable {
        case subRip = "SRT"
        case webVTT = "WebVTT"
        case substation = "ASS"
    }

    public enum Failure: Error, Sendable, Equatable {
        /// Over `maxBytes`.
        case tooLarge
        /// Not text in any encoding read here, or no cue in it.
        case unreadable
    }

    public struct Parsed: Sendable, Equatable {
        public var cues: [SubtitleCue]
        public var format: Format
        public var encoding: SubtitleText.Encoding
    }

    /// The cues of `data`, the file's bytes.
    public static func read(_ data: Data) -> Result<Parsed, Failure> {
        guard data.count <= maxBytes else { return .failure(.tooLarge) }
        guard let (text, encoding) = SubtitleText.decode(data) else { return .failure(.unreadable) }
        let format = format(of: text)
        let cues: [SubtitleCue]? =
            switch format {
            case .webVTT: WebVTT.parse(text)
            case .substation: Substation.parse(text)
            case .subRip: SubRip.parse(text)
            }
        guard let cues, !cues.isEmpty else { return .failure(.unreadable) }
        return .success(Parsed(cues: cues, format: format, encoding: encoding))
    }

    static func format(of text: String) -> Format {
        let start = text.drop { $0 == "\u{FEFF}" || $0.isWhitespace }
        if start.hasPrefix("WEBVTT") { return .webVTT }
        if start.hasPrefix("[Script Info]") || text.contains("\n[Events]") { return .substation }
        return .subRip
    }

    /// A file as it is remembered: the name the phone gave it and its cues.
    public struct Entry: Codable, Equatable, Sendable {
        public var name: String
        public var cues: [SubtitleCue]

        public init(name: String, cues: [SubtitleCue]) {
            self.name = name
            self.cues = cues
        }

        /// The cues as the store keeps them.
        public var encoded: Data { (try? JSONEncoder().encode(cues)) ?? Data() }

        public init?(name: String, encoded: Data) {
            guard let cues = try? JSONDecoder().decode([SubtitleCue].self, from: encoded) else { return nil }
            self.init(name: name, cues: cues)
        }

        /// What it counts for against `maxStoredBytes`.
        public var size: Int { encoded.count + name.utf8.count }
    }

    /// The name shown for a file: its last path part, one line, at most 80 characters; "Subtitles"
    /// when the phone sent none.
    public static func displayName(_ name: String?) -> String? {
        let base = (name ?? "").split(separator: "/").last.map(String.init) ?? ""
        let line = base.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let clean = String(String.UnicodeScalarView(line)).trimmingCharacters(in: .whitespaces)
        return clean.isEmpty ? nil : String(clean.prefix(80))
    }

    /// Private tabs' files, in memory only, ended with the last private tab. Deliberately not
    /// Codable, so nothing in it can be written anywhere.
    public struct Memory: Equatable, Sendable {
        private var entries: [String: Entry] = [:]
        private var sizes: [String: Int] = [:]
        /// Keys oldest first, for the caps.
        private var order: [String] = []

        public init() {}

        public var count: Int { entries.count }

        /// What the kept files count for against `maxStoredBytes`.
        public var size: Int { sizes.values.reduce(0, +) }

        public func entry(forKey key: String) -> Entry? { entries[key] }

        /// Keeps `entry` for `key` as the newest; nil forgets the video. Past `maxEntries`, or past
        /// `maxStoredBytes` in all, the oldest go; the newest stays whatever its size.
        public mutating func set(_ entry: Entry?, forKey key: String) {
            order.removeAll { $0 == key }
            entries[key] = entry
            sizes[key] = entry?.size
            guard entry != nil else { return }
            order.append(key)
            while order.count > SubtitleFile.maxEntries || (order.count > 1 && size > SubtitleFile.maxStoredBytes) {
                let oldest = order.removeFirst()
                entries[oldest] = nil
                sizes[oldest] = nil
            }
        }
    }
}

/// SubRip (`.srt`): numbered blocks of a timing line (`00:01:02,345 --> 00:01:04,000`) and text.
/// Read loosely, as players do: the numbers may be missing or wrong, blank lines may be missing
/// between blocks or doubled inside one, the fraction may use a full stop and one to three digits,
/// hours may run past 99. Tags (`<i>`, `<b>`, `<u>`, `<font …>`) and override blocks (`{\an8}`)
/// go; `\N` and `<br>` are line breaks; character references (`&amp;`, `&nbsp;`) are decoded.
/// Overlapping cues stay: the player shows both, one per line.
enum SubRip {
    static func parse(_ text: String) -> [SubtitleCue] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false).map {
                $0.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}").union(.whitespaces))
            }
        let timings = lines.indices.compactMap { index in timing(lines[index]).map { (index, $0) } }
        var cues: [SubtitleCue] = []
        for (position, (index, time)) in timings.enumerated() {
            let next = position + 1 < timings.count ? timings[position + 1].0 : lines.count
            var body = Array(lines[(index + 1)..<next])
            // The next block's number sits just above its timing line.
            if next < lines.count, let last = body.last, !last.isEmpty, last.allSatisfy(\.isASCII),
                Int(last) != nil
            {
                body.removeLast()
            }
            let cue = cleaned(body.joined(separator: "\n"))
            if !cue.isEmpty, time.end > time.start {
                cues.append(SubtitleCue(start: time.start, end: time.end, text: cue))
            }
        }
        return cues.enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
            .map(\.element)
    }

    /// `start --> end`, with anything after the end (SubRip's `X1:… Y1:…` positions) ignored.
    private static func timing(_ line: String) -> (start: Double, end: Double)? {
        guard line.contains("-->") else { return nil }
        let halves = line.components(separatedBy: "-->")
        guard halves.count == 2, let start = time(halves[0].trimmingCharacters(in: .whitespaces)),
            let endField = halves[1].split(whereSeparator: { $0 == " " || $0 == "\t" }).first,
            let end = time(String(endField))
        else { return nil }
        return (start, end)
    }

    /// Seconds for `h:mm:ss,fff`: any number of hour digits, one or two for minutes and seconds,
    /// one to three for the fraction after a comma or a full stop (`,5` is half a second).
    static func time(_ string: String) -> Double? {
        let parts = string.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 3, let hours = Int(parts[0]), hours >= 0, parts[0].allSatisfy(\.isASCII),
            let minutes = Int(parts[1]), (0..<60).contains(minutes), (1...2).contains(parts[1].count)
        else { return nil }
        let seconds = parts[2].split(omittingEmptySubsequences: false, whereSeparator: { $0 == "," || $0 == "." })
        guard (1...2).contains(seconds.count), let whole = Int(seconds[0]), (0..<60).contains(whole),
            (1...2).contains(seconds[0].count)
        else { return nil }
        var fraction = 0.0
        if seconds.count == 2 {
            let digits = seconds[1]
            guard (1...3).contains(digits.count), digits.allSatisfy({ $0.isASCII }), let value = Int(digits), value >= 0
            else { return nil }
            fraction = Double(value) / pow(10, Double(digits.count))
        }
        guard parts.allSatisfy({ !$0.contains("-") && !$0.contains("+") }) else { return nil }
        return Double(hours) * 3600 + Double(minutes * 60 + whole) + fraction
    }

    /// The cue's text without markup, character references decoded, its lines trimmed and empty
    /// ones dropped (`CueText.tidy`).
    static func cleaned(_ text: String) -> String {
        let breaks = withoutMarkup(text).replacingOccurrences(of: "\\N", with: "\n")
            .replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\h", with: "\u{00A0}")
        return CueText.tidy(WebVTT.decodeEntities(breaks))
    }

    /// The tags SubRip files use (`<i>`, `</b>`, `<font color="…">`) and override blocks (`{\an8}`)
    /// removed, and a line-break tag (`<br>`, `<BR/>`) made a line break; any other `<` or `{` is
    /// text ("a < b", "<3").
    static func withoutMarkup(_ text: String) -> String {
        var output = ""
        var rest = Substring(text)
        while let index = rest.firstIndex(where: { $0 == "<" || $0 == "{" }) {
            output += rest[..<index]
            let after = rest[rest.index(after: index)...]
            let close: Character = rest[index] == "<" ? ">" : "}"
            if let end = after.prefix(200).firstIndex(of: close), isMarkup(after[..<end], brace: close == "}") {
                if close == ">", CueText.isLineBreak(after[..<end]) { output.append("\n") }
                rest = after[after.index(after: end)...]
            } else {
                output.append(rest[index])
                rest = after
            }
        }
        return output + rest
    }

    private static func isMarkup(_ inside: Substring, brace: Bool) -> Bool {
        if brace { return inside.hasPrefix("\\") }
        let name = inside.drop { $0 == "/" }.prefix { $0.isLetter }.lowercased()
        let rest = inside.drop { $0 == "/" }.dropFirst(name.count)
        return ["i", "b", "u", "s", "font"].contains(name) && (rest.isEmpty || rest.first?.isWhitespace == true)
            || CueText.isLineBreak(inside)
    }
}

/// Advanced SubStation Alpha and SubStation Alpha (`.ass`, `.ssa`): the `[Events]` section's
/// `Dialogue:` lines, read by the section's `Format:` line (Start, End and Text, which is last and
/// may hold commas). Times are `h:mm:ss.cc`. Override blocks (`{\pos(…)}`, `{\i1}`) go and `\N` is a
/// line break; a cue in drawing mode (`{\p1}`) is a shape, not text, and is left out. Styles,
/// layers and positions are not read.
enum Substation {
    static func parse(_ text: String) -> [SubtitleCue] {
        var inEvents = false
        var fields: [String] = []
        var cues: [SubtitleCue] = []
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n")
        {
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}").union(.whitespaces))
            if line.hasPrefix("[") {
                inEvents = line.lowercased() == "[events]"
                continue
            }
            guard inEvents, let colon = line.firstIndex(of: ":") else { continue }
            let kind = line[..<colon].lowercased()
            let value = line[line.index(after: colon)...]
            if kind == "format" {
                fields = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                continue
            }
            guard kind == "dialogue", let startIndex = fields.firstIndex(of: "start"),
                let endIndex = fields.firstIndex(of: "end"), fields.last == "text"
            else { continue }
            let columns = value.split(separator: ",", maxSplits: fields.count - 1, omittingEmptySubsequences: false)
            guard columns.count == fields.count,
                let start = time(columns[startIndex].trimmingCharacters(in: .whitespaces)),
                let end = time(columns[endIndex].trimmingCharacters(in: .whitespaces)), end > start
            else { continue }
            let body = String(columns[columns.count - 1])
            if isDrawing(body) { continue }
            let cue = SubRip.cleaned(body)
            if !cue.isEmpty { cues.append(SubtitleCue(start: start, end: end, text: cue)) }
        }
        return cues.enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
            .map(\.element)
    }

    /// An override block that turns on drawing mode (`\p1` to `\p9`).
    private static func isDrawing(_ body: String) -> Bool {
        var rest = Substring(body)
        while let open = rest.firstIndex(of: "{") {
            let after = rest[rest.index(after: open)...]
            guard let close = after.firstIndex(of: "}") else { return false }
            let block = after[..<close]
            var search = block[...]
            while let mark = search.range(of: "\\p") {
                if let digit = search[mark.upperBound...].first, ("1"..."9").contains(digit) { return true }
                search = search[mark.upperBound...]
            }
            rest = after[after.index(after: close)...]
        }
        return false
    }

    /// Seconds for `h:mm:ss.cc` (centiseconds; one to three fraction digits are taken as written).
    static func time(_ string: String) -> Double? {
        SubRip.time(string)
    }
}
