//
//  DashManifest.swift
//  BrowserCore
//
//  What a DASH manifest offers, read down its three levels (period, adaptation set,
//  representation): each picture, sound and subtitle track the TV's player can take, with its
//  segments (`DashAddressing`). Phase 1 of
//  docs/research/2026-12-18-videos-the-native-player-cannot-take.md: on demand, one period, not
//  encrypted. What is left out says why (`DashRefusal`), and tracks the TV cannot decode are
//  dropped while others remain.
//

import Foundation

struct DashManifest: Sendable {
    enum Kind: Equatable, Sendable {
        case video
        case audio
        case text
    }

    /// One representation the player can take.
    struct Track: Sendable {
        var kind: Kind
        /// The address the representation's own are resolved against, or its file.
        var base: URL
        var addressing: DashAddressing
        var bandwidth: Int64
        var codecs: String?
        var width: Int?
        var height: Int?
        var frameRate: Double?
        var channels: Int?
        /// The adaptation set's: a language tag, its label, its roles.
        var language: String?
        var label: String?
        var roles: Set<String>
        /// Audio that describes the picture.
        var describesVideo: Bool
    }

    /// A caption channel inside the picture (CEA-608).
    struct Captions: Equatable, Sendable {
        var channel: String
        var language: String?
    }

    /// The film's length in seconds; nil when the manifest does not say.
    var duration: Double?
    var tracks: [Track] = []
    var captions: [Captions] = []
    /// Subtitle tracks in a form HLS has no place for (TTML, WebVTT inside MP4).
    var droppedSubtitles = 0
    /// Representations left out for their codec or container.
    var droppedRepresentations = 0

    /// More representations than any ladder has.
    static let maxRepresentations = 400
    /// The segments of all lists together. One `SegmentList` can serve every representation, and
    /// each holds its own copy with its own addresses.
    static let maxListed = 200_000

    /// Reads the manifest `data` fetched from `base` (its address after redirects). `isPlayable`
    /// answers for a type with its codecs (`AVURLAsset.isPlayableExtendedMIMEType` in the app).
    init(_ data: Data, base: URL, limits: DashXML.Limits = .init(), isPlayable: (String) -> Bool) throws(DashRefusal) {
        let root = try DashXML.parse(data, limits: limits)
        if root.string("type")?.lowercased() == "dynamic" { throw .live }
        let periods = root.all("Period")
        guard periods.count <= 1 else { throw .severalPeriods }
        // A period behind an address of its own (`xlink:href`) is not fetched.
        guard let period = periods.first, period.attributes["xlink:href"] == nil else { throw .unreadable }

        let whole = try Self.duration(root.string("mediaPresentationDuration"))
        let start = try Self.duration(period.string("start")) ?? 0
        duration = try Self.duration(period.string("duration")) ?? whole.map { $0 - start }
        if let duration, duration <= 0 { throw .unreadable }

        let periodBase = Self.resolve(period, against: Self.resolve(root, against: base))
        var refused: [Kind: Set<DashRefusal>] = [:]
        var count = 0
        var listed = 0
        for set in period.all("AdaptationSet") where set.attributes["xlink:href"] == nil {
            guard !Self.isSpecial(set) else { continue }
            let setBase = Self.resolve(set, against: periodBase)
            let representations = set.all("Representation")
            count += representations.count
            guard count <= Self.maxRepresentations else { throw .tooLarge }
            for representation in representations where !Self.isSpecial(representation) {
                guard let kind = Self.kind(set, representation) else { continue }
                do throws(DashRefusal) {
                    guard listed <= Self.maxListed else { throw .tooLarge }
                    if [period, set, representation].contains(where: { $0.first("ContentProtection") != nil }) {
                        throw .protected
                    }
                    let track = try Self.track(
                        kind, levels: [period, set, representation],
                        base: Self.resolve(representation, against: setBase), isPlayable: isPlayable)
                    if case .list(let segments, _, _) = track.addressing {
                        listed += segments.count
                        guard listed <= Self.maxListed else { throw .tooLarge }
                    }
                    tracks.append(track)
                } catch {
                    // A malformed representation refuses only itself.
                    refused[kind, default: []].insert(error)
                    if kind == .text { droppedSubtitles += 1 } else { droppedRepresentations += 1 }
                }
            }
            if Self.kind(set, representations.first) == .video { addCaptions(of: set) }
        }

        let hasVideo = tracks.contains { $0.kind == .video }
        let hasAudio = tracks.contains { $0.kind == .audio }
        // A film without its sound, or its sound alone, is not the film: what was refused says why.
        if !hasVideo, let why = refused[.video] { throw Self.reason(why) }
        if !hasAudio, let why = refused[.audio] { throw Self.reason(why) }
        guard hasVideo || hasAudio else { throw .format }
        try checkClocks()
    }

    /// The refusal to tell when nothing of a kind is left: protection first, since a protected
    /// ladder often has a codec the TV lacks beside it.
    private static func reason(_ reasons: Set<DashRefusal>) -> DashRefusal {
        [.protected, .tooLarge, .format].first(where: reasons.contains) ?? .unreadable
    }

    /// HLS lines separate picture and sound up by the times inside their segments. A manifest can
    /// start each at its own media time (`presentationTimeOffset`), which HLS cannot say: with
    /// different offsets the sound would run beside the picture, so the film is refused instead.
    private func checkClocks() throws(DashRefusal) {
        let offsets = tracks.filter { $0.kind != .text }.map(\.addressing.startOffset)
        guard let least = offsets.min(), let most = offsets.max() else { return }
        if most - least > 0.2 { throw .format }
    }

    // MARK: Tracks

    private static func track(
        _ kind: Kind, levels: [DashElement], base: URL, isPlayable: (String) -> Bool
    ) throws(DashRefusal) -> Track {
        let set = levels[1]
        let representation = levels[2]
        func inherited(_ name: String) -> String? { representation.string(name) ?? set.string(name) }

        let type = inherited("mimeType")?.lowercased()
        let codecs = try inherited("codecs").map(Self.codecs)
        if kind == .text {
            guard type == "text/vtt" else { throw .format }
        } else {
            guard let type, Self.canDecode(type: type, codecs: codecs, isPlayable: isPlayable) else { throw .format }
        }
        let id = representation.string("id")
        let bandwidth = try representation.integer("bandwidth")
        let addressing = try addressing(levels, id: id, bandwidth: bandwidth)
        if kind != .text, type != "video/mp2t" {
            // Fragmented MP4 cannot be read without its initialization section.
            switch addressing {
            case .template(_, _, nil), .list(_, _, nil): throw .format
            default: break
            }
        }
        let scope = [representation, set]
        let accessibility = scope.flatMap { $0.all("Accessibility") }
        // A part has one or two; the tracks are compared by them, each with every other.
        let roles = scope.flatMap { $0.all("Role") }.prefix(16).compactMap { $0.string("value")?.lowercased() }
            .filter { $0.utf8.count <= 64 }
        return Track(
            kind: kind, base: base, addressing: addressing, bandwidth: min(max(bandwidth ?? 0, 1), 10_000_000_000),
            codecs: codecs, width: pixels(inherited("width")), height: pixels(inherited("height")),
            frameRate: inherited("frameRate").flatMap(frameRate),
            channels: scope.lazy.compactMap { $0.first("AudioChannelConfiguration") }.first.flatMap(channels),
            language: set.string("lang").flatMap(Self.language),
            label: set.first("Label")?.text ?? set.string("label"), roles: Set(roles),
            describesVideo: roles.contains("description")
                || accessibility.contains {
                    // TV-Anytime's purpose 1 is audio description; 2, for the hard of hearing.
                    $0.string("schemeIdUri") == "urn:tva:metadata:cs:AudioPurposeCS:2007" && $0.string("value") == "1"
                })
    }

    /// Where the segments are: the lowest level that has segment information says its kind, and
    /// what it leaves out comes from the levels above.
    private static func addressing(
        _ levels: [DashElement], id: String?, bandwidth: Int64?
    ) throws(DashRefusal) -> DashAddressing {
        let kinds = ["SegmentTemplate", "SegmentList", "SegmentBase"]
        guard let kind = levels.reversed().lazy.compactMap({ level in kinds.first { level.first($0) != nil } }).first
        else { return .file }
        let found = levels.reversed().compactMap { $0.first(kind) }
        func integer(_ name: String) throws(DashRefusal) -> Int64? {
            for element in found where element.string(name) != nil { return try element.integer(name) }
            return nil
        }
        func string(_ name: String) -> String? { found.lazy.compactMap { $0.string(name) }.first }
        func child(_ name: String) -> DashElement? { found.lazy.compactMap { $0.first(name) }.first }

        var timing = DashAddressing.Timing()
        timing.timescale = try integer("timescale") ?? 1
        guard timing.timescale > 0 else { throw .unreadable }
        timing.offset = try integer("presentationTimeOffset") ?? 0
        timing.duration = try integer("duration")
        timing.startNumber = try integer("startNumber") ?? 1
        timing.endNumber = try integer("endNumber")
        timing.timeline = child("SegmentTimeline")?.timeline
        var initialization: DashAddressing.Initialization?
        if let element = child("Initialization") {
            initialization = .init(address: element.string("sourceURL"), range: try range(element, "range"))
        }

        switch kind {
        case "SegmentTemplate":
            guard let media = string("media") else { throw .unreadable }
            let template = try DashTemplate(media, id: id, bandwidth: bandwidth)
            guard template.isPerSegment else { throw .unreadable }
            if let text = string("initialization") {
                let named = try DashTemplate(text, id: id, bandwidth: bandwidth)
                guard !named.isPerSegment else { throw .unreadable }
                initialization = .init(address: named.address(number: 0, time: 0))
            }
            return .template(template, timing, initialization)
        case "SegmentList":
            guard let list = found.first(where: { $0.first("SegmentURL") != nil }) else { throw .unreadable }
            var listed: [DashAddressing.Listed] = []
            for element in list.all("SegmentURL") {
                listed.append(.init(address: element.string("media"), range: try range(element, "mediaRange")))
            }
            return .list(listed, timing, initialization)
        default:
            return .indexed(
                indexRange: try found.first { $0.string("indexRange") != nil }.flatMap { element throws(DashRefusal) in
                    try range(element, "indexRange")
                },
                offset: Double(timing.offset) / Double(timing.timescale), initialization)
        }
    }

    private static func range(_ element: DashElement, _ name: String) throws(DashRefusal) -> DashByteRange? {
        guard let text = element.string(name) else { return nil }
        guard let range = DashByteRange(text) else { throw .unreadable }
        return range
    }

    /// CEA-608 channels the picture carries: `CC1=eng;CC3=swe`, a bare language, or nothing.
    private mutating func addCaptions(of set: DashElement) {
        let elements = [set] + set.all("Representation")
        for element in elements.flatMap({ $0.all("Accessibility") })
        where element.string("schemeIdUri")?.lowercased() == "urn:scte:dash:cc:cea-608:2015" {
            let parts = (element.string("value") ?? "CC1").split(separator: ";")
            for (index, part) in parts.prefix(4).enumerated() {
                let halves = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                let isNamed = halves.first.map { ["CC1", "CC2", "CC3", "CC4"].contains($0.uppercased()) } ?? false
                let channel = isNamed ? halves[0].uppercased() : ["CC1", "CC3", "CC2", "CC4"][index]
                guard !captions.contains(where: { $0.channel == channel }) else { continue }
                captions.append(
                    Captions(
                        channel: channel,
                        language: halves.last.flatMap { isNamed && halves.count == 1 ? nil : Self.language($0) }))
            }
        }
    }

    // MARK: Values

    /// The first address of the element's `BaseURL`s, against `base`. Its scheme is checked where
    /// it is used, as every playlist's is (`PlaylistRewrite.address`).
    private static func resolve(_ element: DashElement, against base: URL) -> URL {
        guard let text = element.first("BaseURL")?.text.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
        else { return base }
        return URL(string: text, relativeTo: base)?.absoluteURL ?? base
    }

    private static func kind(_ set: DashElement, _ representation: DashElement?) -> Kind? {
        let codecs = representation?.string("codecs") ?? set.string("codecs") ?? ""
        let type = (representation?.string("mimeType") ?? set.string("mimeType") ?? "").lowercased()
        let content = set.string("contentType") ?? set.first("ContentComponent")?.string("contentType")
        for name in [content?.lowercased() ?? "", String(type.prefix { $0 != "/" })] {
            switch name {
            case "video": return .video
            case "audio": return .audio
            case "text": return .text
            default: continue
            }
        }
        // Subtitles in MP4 or in a TTML file name themselves only by type or codec.
        return type == "application/ttml+xml" || codecs.hasPrefix("stpp") || codecs.hasPrefix("wvtt") ? .text : nil
    }

    /// A set made for something else: trick play (scrubbing pictures), or one a player must
    /// understand to use (`EssentialProperty`), colour descriptions aside.
    private static func isSpecial(_ element: DashElement) -> Bool {
        element.all("EssentialProperty").contains {
            !($0.string("schemeIdUri") ?? "").hasPrefix("urn:mpeg:mpegB:cicp:")
        } || element.all("SupplementalProperty").contains { $0.string("schemeIdUri") == trickMode }
    }

    private static let trickMode = "http://dashif.org/guidelines/trickmode"

    /// The codec list as HLS and AVFoundation write it: letters, digits, dots and commas only, and
    /// `mp4a.40.02` as `mp4a.40.2`.
    private static func codecs(_ text: String) throws(DashRefusal) -> String {
        let names = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard !names.isEmpty, text.utf8.count <= 256,
            names.allSatisfy({ name in
                !name.isEmpty
                    && name.unicodeScalars.allSatisfy {
                        $0.isASCII && ($0.properties.isAlphabetic || "0123456789.-_+".unicodeScalars.contains($0))
                    }
            })
        else { throw .format }
        return names.map { $0.hasPrefix("mp4a.40.0") ? "mp4a.40." + $0.dropFirst("mp4a.40.0".count) : $0 }
            .joined(separator: ",")
    }

    /// Codecs that play in no segment AVFoundation takes, whatever it answers for the name:
    /// HEVC and Dolby Vision with parameter sets inside the stream (the TV says no to `hev1`), and
    /// what HLS has no place for.
    private static let refusedCodecs = ["hev1", "dvhe", "vp8", "vp08", "vp9", "vp09", "opus", "vorbis"]

    private static func canDecode(type: String, codecs: String?, isPlayable: (String) -> Bool) -> Bool {
        guard ["video/mp4", "audio/mp4", "video/mp2t"].contains(type) else { return false }
        guard let codecs else { return isPlayable(type) }
        let names = codecs.lowercased().split(separator: ",")
        guard !names.contains(where: { name in refusedCodecs.contains { name.hasPrefix($0) } }) else { return false }
        return isPlayable("\(type); codecs=\"\(codecs)\"")
    }

    private static func pixels(_ text: String?) -> Int? {
        text.flatMap { Int($0) }.flatMap { (1...16_384).contains($0) ? $0 : nil }
    }

    /// `30`, `30000/1001`.
    private static func frameRate(_ text: String) -> Double? {
        let parts = text.split(separator: "/").map { Double($0) }
        guard (1...2).contains(parts.count), let count = parts[0], let per = parts.count == 2 ? parts[1] : 1,
            per > 0, (1...300).contains(count / per)
        else { return nil }
        return count / per
    }

    /// The channel count: written as a number, or as Dolby's channel bits ("F801" is 5.1).
    private static func channels(_ element: DashElement) -> Int? {
        guard let value = element.string("value") else { return nil }
        if element.string("schemeIdUri")?.lowercased().contains("dolby") == true {
            guard let bits = UInt16(value, radix: 16) else { return nil }
            // Left, centre and right one each, then pairs and single ones by position (ETSI TS 102
            // 366, table E.5: bits 5, 6, 9, 10, 11 and 13 stand for two speakers).
            let pairs: UInt16 = 0b0000_0110_0111_0100
            return bits.nonzeroBitCount + (bits & pairs).nonzeroBitCount
        }
        guard let count = Int(value), (1...24).contains(count) else { return nil }
        // MPEG's configuration 7 is 7.1.
        return count == 7 ? 8 : count
    }

    /// A language tag as HLS takes it (BCP 47, `en` for `eng`); nil for none or an odd one.
    private static func language(_ text: String) -> String? {
        guard text.utf8.count <= 35, text.lowercased() != "und",
            text.utf8.allSatisfy({
                (0x30...0x39).contains($0) || (0x41...0x5A).contains($0) || (0x61...0x7A).contains($0) || $0 == 0x2D
            })
        else { return nil }
        let tag = Locale.canonicalLanguageIdentifier(from: text)
        return tag.isEmpty ? nil : tag
    }

    /// Seconds in an ISO 8601 duration (`PT1H2M3.5S`), at most a year.
    static func duration(_ text: String?) throws(DashRefusal) -> Double? {
        guard let text else { return nil }
        guard let match = text.wholeMatch(of: durationForm) else { throw .unreadable }
        let parts = [match.1, match.2, match.3, match.4, match.5, match.6]
        guard parts.contains(where: { $0 != nil }) else { throw .unreadable }
        let units: [Double] = [365 * 86_400, 30 * 86_400, 86_400, 3600, 60, 1]
        let seconds = zip(parts, units).reduce(0) { $0 + ($1.0.flatMap { Double($0) } ?? 0) * $1.1 }
        guard seconds.isFinite, seconds <= 366 * 86_400 else { throw .tooLarge }
        return seconds
    }

    private static var durationForm:
        Regex<(Substring, Substring?, Substring?, Substring?, Substring?, Substring?, Substring?)>
    {
        /P(?:(\d+)Y)?(?:(\d+)M)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+(?:\.\d*)?)S)?)?/
    }
}
