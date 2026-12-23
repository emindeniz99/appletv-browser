//
//  DashStream.swift
//  BrowserCore
//
//  A DASH film written as HLS, which is what AVFoundation plays: a master playlist with one variant
//  per picture, the sound in groups (one codec and channel count each), WebVTT subtitles and
//  CEA-608 captions, and a media playlist per track, made when the player asks for it. The media
//  segments stay where they are: the playlists name their addresses and byte ranges.
//
//  The master names only the loader's own addresses (`MediaLoaderAddress.dashTrack`). A media
//  playlist holds the manifest's addresses as they are, so it goes through `PlaylistRewrite` like
//  any playlist from a server, and the same scheme and address rules apply.
//

import Foundation

public struct DashStream: Sendable {
    /// The master playlist, as AVFoundation gets it.
    public let master: String
    /// The film's length and largest picture, for Video Streams.
    public let details: StreamDetails
    /// Subtitles the manifest offers in a form the TV's player cannot show, and none it can.
    public let hasOnlyUnplayableSubtitles: Bool
    /// What the film has and what was left out, in numbers: for the log, which names no address.
    public let summary: String

    private let tracks: [DashManifest.Track]
    private let duration: Double?

    /// Reads a manifest fetched from `base` (its address after redirects). `isPlayable` answers
    /// for a type with its codecs.
    public init(manifest data: Data, base: URL, isPlayable: (String) -> Bool) throws(DashRefusal) {
        let manifest = try DashManifest(data, base: base, isPlayable: isPlayable)
        tracks = manifest.tracks
        duration = manifest.duration
        master = try DashMaster(manifest, base: base).text()
        let largest = manifest.tracks.filter { $0.kind == .video }.max {
            ($0.width ?? 0) * ($0.height ?? 0) < ($1.width ?? 0) * ($1.height ?? 0)
        }
        details = StreamDetails(duration: manifest.duration, width: largest?.width, height: largest?.height)
        func count(_ kind: DashManifest.Kind) -> Int { manifest.tracks.count { $0.kind == kind } }
        hasOnlyUnplayableSubtitles =
            manifest.droppedSubtitles > 0 && count(.text) == 0 && manifest.captions.isEmpty
        summary =
            "\(count(.video)) pictures, \(count(.audio)) sounds, \(count(.text)) subtitles; left out "
            + "\(manifest.droppedRepresentations) for their codec, \(manifest.droppedSubtitles) subtitles"
    }

    /// Track `index`'s media playlist, with the manifest's addresses. `read` fetches bytes of a
    /// file with an index (`SegmentIndex.Read`), given the address to check first.
    public func playlist(
        track index: Int, read: @escaping Read
    ) async throws -> String {
        guard tracks.indices.contains(index) else { throw DashRefusal.unreadable }
        let track = tracks[index]
        var writer = DashMediaPlaylist(base: track.base)
        switch track.addressing {
        case .template(let template, let timing, let initialization):
            try writer.initialize(initialization)
            let start = timing.startNumber
            try timing.forEach(period: duration) { index, time, length, isGap in
                let number = try DashAddressing.Timing.checked(start.addingReportingOverflow(index))
                try writer.add(
                    DashSegment(
                        address: template.address(number: number, time: time), duration: length, isGap: isGap))
            }
        case .list(let listed, let timing, let initialization):
            if misstatesLengths(listed, timing), let text = try? await indexed(track, nil, initialization, read) {
                return text
            }
            try writer.initialize(initialization)
            try timing.forEach(period: duration, count: listed.count) { index, _, length, isGap in
                let segment = listed[Int(index)]
                try writer.add(
                    DashSegment(address: segment.address ?? "", range: segment.range, duration: length, isGap: isGap))
            }
        case .file where track.kind == .text:
            // A whole subtitle file is one segment as long as the film.
            guard let duration else { throw DashRefusal.unreadable }
            try writer.add(DashSegment(address: "", duration: duration))
        case .indexed(let indexRange, _, let initialization):
            return try await indexed(track, indexRange, initialization, read)
        case .file:
            return try await indexed(track, nil, nil, read)
        }
        return try writer.text()
    }

    public typealias Read = (_ address: String, _ offset: Int64, _ count: Int) async throws -> Data

    /// The playlist of one file whose segments are in its index.
    private func indexed(
        _ track: DashManifest.Track, _ indexRange: DashByteRange?, _ initialization: DashAddressing.Initialization?,
        _ read: @escaping Read
    ) async throws -> String {
        var writer = DashMediaPlaylist(base: track.base)
        let address = track.base.absoluteString
        // An initialization section in a file of its own has no place in the segments' file.
        let isApart = initialization?.address != nil
        let found = try await SegmentIndex.read(
            indexRange: indexRange, initialization: isApart ? nil : initialization?.range,
            maxEntries: DashAddressing.Timing.maxSegments
        ) { try await read(address, $0, $1) }
        try writer.initialize(isApart ? initialization : .init(range: found.initialization))
        for entry in found.entries {
            try writer.add(DashSegment(address: "", range: entry.range, duration: entry.duration))
        }
        return try writer.text()
    }

    /// ffmpeg writes a single file's `SegmentList` with the length it was asked for, not the one the
    /// segments have when the picture's key frames are further apart: 4 segments of "4 s" for 30 s.
    /// HLS would end the film early, so the file's own index is read instead.
    private func misstatesLengths(_ listed: [DashAddressing.Listed], _ timing: DashAddressing.Timing) -> Bool {
        guard let duration, let length = timing.duration, timing.timeline == nil,
            listed.allSatisfy({ $0.address == nil && $0.range != nil })
        else { return false }
        let seconds = Double(length) / Double(timing.timescale)
        return abs(Double(listed.count) * seconds - duration) > seconds
    }
}

/// Writes one media playlist, bounded in bytes as every playlist the loader holds is.
struct DashMediaPlaylist {
    private let base: URL
    private var body = ""
    private var longest = 0.0
    private var count = 0

    init(base: URL) { self.base = base }

    /// `text` against the representation's base; empty is the base itself, its one file.
    private func address(_ text: String) throws(DashRefusal) -> String {
        guard !text.isEmpty else { return base.absoluteString }
        guard text.utf8.count <= DashTemplate.maxAddressBytes,
            let url = URL(string: text, relativeTo: base)?.absoluteURL
        else { throw .unreadable }
        return url.absoluteString
    }

    /// A line or a quoted value holds an address only as URL characters: `URL` escapes the rest,
    /// and this makes sure, since a quote or a line break would end it early.
    private func checked(_ address: String) throws(DashRefusal) -> String {
        guard address.utf8.allSatisfy({ $0 > 0x20 && $0 < 0x7F && $0 != 0x22 }) else { throw .unreadable }
        return address
    }

    mutating func initialize(_ section: DashAddressing.Initialization?) throws(DashRefusal) {
        guard let section else { return }
        let range = section.range.map { ",BYTERANGE=\"\($0.length)@\($0.first)\"" } ?? ""
        body += "#EXT-X-MAP:URI=\"\(try checked(address(section.address ?? "")))\"\(range)\n"
    }

    mutating func add(_ segment: DashSegment) throws(DashRefusal) {
        guard segment.duration.isFinite, segment.duration >= 0 else { throw .unreadable }
        longest = max(longest, segment.duration)
        count += 1
        body += "#EXTINF:\(String(format: "%.5f", segment.duration)),\n"
        if let range = segment.range { body += "#EXT-X-BYTERANGE:\(range.length)@\(range.first)\n" }
        if segment.isGap { body += "#EXT-X-GAP\n" }
        body += try checked(address(segment.address)) + "\n"
        guard body.utf8.count <= PlaybackLoading.maxPlaylistBytes else { throw .tooLarge }
    }

    func text() throws(DashRefusal) -> String {
        guard count > 0 else { throw .unreadable }
        // No segment may round to more than the target.
        let target = max(1, Int(saturating: min(longest, 400 * 86_400).rounded(.up)))
        return "#EXTM3U\n#EXT-X-VERSION:8\n#EXT-X-TARGETDURATION:\(target)\n#EXT-X-PLAYLIST-TYPE:VOD\n"
            + "#EXT-X-MEDIA-SEQUENCE:0\n" + body + "#EXT-X-ENDLIST\n"
    }
}

/// Writes the master playlist. Everything in it from the manifest is a number, a codec list or a
/// language checked by `DashManifest`, or a label stripped to one quoted value here.
private struct DashMaster {
    private let manifest: DashManifest
    private let base: URL

    init(_ manifest: DashManifest, base: URL) {
        self.manifest = manifest
        self.base = base
    }

    private typealias Numbered = (index: Int, track: DashManifest.Track)

    /// The sound of one codec and channel count, a track per language and part.
    private struct AudioGroup {
        var id: String
        var codecs: [String]
        var bandwidth: Int64
        var lines: [String]
    }

    func text() throws(DashRefusal) -> String {
        let numbered = Array(manifest.tracks.enumerated()).map { Numbered($0.offset, $0.element) }
        let videos = numbered.filter { $0.track.kind == .video }
        let audios = numbered.filter { $0.track.kind == .audio }
        let texts = numbered.filter { $0.track.kind == .text }
        var lines = ["#EXTM3U", "#EXT-X-VERSION:8"]
        var shared = ""
        if !texts.isEmpty {
            lines += try subtitles(texts)
            shared += ",SUBTITLES=\"subtitles\""
        }
        if !videos.isEmpty {
            shared += manifest.captions.isEmpty ? ",CLOSED-CAPTIONS=NONE" : ",CLOSED-CAPTIONS=\"captions\""
        }
        for (index, captions) in manifest.captions.enumerated() {
            lines.append(
                "#EXT-X-MEDIA:TYPE=CLOSED-CAPTIONS,GROUP-ID=\"captions\",NAME=\"\(name(nil, captions.language, captions.channel))\""
                    + language(captions.language)
                    + ",DEFAULT=NO,AUTOSELECT=\(index == 0 ? "YES" : "NO"),INSTREAM-ID=\"\(captions.channel)\"")
        }
        let groups = videos.isEmpty ? [] : try audioGroups(audios)
        lines += groups.flatMap(\.lines)
        // Sound alone: each of the first track's bitrates is a variant.
        for (index, track) in videos.isEmpty ? soundAlone(audios) : videos {
            for group in groups.isEmpty ? [nil] : groups.map(Optional.some) {
                var line = "#EXT-X-STREAM-INF:BANDWIDTH=\(track.bandwidth + (group?.bandwidth ?? 0))"
                let codecs = (track.codecs.map { [$0] } ?? []) + (group?.codecs ?? [])
                // A list with one codec missing would be wrong; none at all is allowed.
                if track.codecs != nil, !codecs.contains("") { line += ",CODECS=\"\(codecs.joined(separator: ","))\"" }
                if let width = track.width, let height = track.height { line += ",RESOLUTION=\(width)x\(height)" }
                if let rate = track.frameRate { line += ",FRAME-RATE=\(String(format: "%.3f", rate))" }
                if let group { line += ",AUDIO=\"\(group.id)\"" }
                lines += [line + shared, try address(index)]
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private func address(_ index: Int) throws(DashRefusal) -> String {
        guard let url = MediaLoaderAddress.dashTrack(index, of: base) else { throw .unreadable }
        return url.absoluteString
    }

    /// The tracks that are one choice for the viewer: the same language, label and part.
    private func part(_ track: DashManifest.Track) -> String {
        [track.language ?? "", track.label ?? "", track.roles.sorted().joined(separator: " ")].joined(separator: "\n")
    }

    private func soundAlone(_ audios: [Numbered]) -> [Numbered] {
        guard let first = audios.first(where: { $0.track.roles.contains("main") }) ?? audios.first else { return [] }
        return audios.filter { part($0.track) == part(first.track) }
    }

    /// HLS wants one codec to a group, so AVFoundation can choose surround sound or stereo by the
    /// group. Each group has every part: one the manifest lacks in that codec comes in another.
    private func audioGroups(_ audios: [Numbered]) throws(DashRefusal) -> [AudioGroup] {
        func family(_ track: DashManifest.Track) -> String {
            "\(track.codecs?.prefix { $0 != "." } ?? "") \(track.channels ?? 0)"
        }
        var families: [String] = []
        var parts: [String] = []
        for (_, track) in audios {
            if !families.contains(family(track)) { families.append(family(track)) }
            if !parts.contains(part(track)) { parts.append(part(track)) }
        }
        let main = audios.first { $0.track.roles.contains("main") } ?? audios.first
        var groups: [AudioGroup] = []
        for (number, wanted) in families.prefix(4).enumerated() {
            var group = AudioGroup(id: "audio\(number)", codecs: [], bandwidth: 0, lines: [])
            var names = Set<String>()
            for part in parts {
                let same = audios.filter { self.part($0.track) == part }
                let inFamily = same.filter { family($0.track) == wanted }
                // HLS has one track per part and group: the best of its bitrates.
                guard
                    let (index, track) = (inFamily.isEmpty ? same : inFamily).max(by: {
                        $0.track.bandwidth < $1.track.bandwidth
                    })
                else { continue }
                let isMain = main.map { self.part($0.track) == part } ?? false
                var line =
                    "#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"\(group.id)\",NAME=\"\(unique(name(track.label, track.language, "Audio"), &names))\""
                    + language(track.language) + ",DEFAULT=\(isMain ? "YES" : "NO")"
                // The TV may choose any track by the viewer's language but a commentary.
                line += ",AUTOSELECT=\(track.roles.contains("commentary") ? "NO" : "YES")"
                if track.describesVideo { line += ",CHARACTERISTICS=\"public.accessibility.describes-video\"" }
                if let channels = track.channels { line += ",CHANNELS=\"\(channels)\"" }
                group.lines.append(line + ",URI=\"\(try address(index))\"")
                group.bandwidth = max(group.bandwidth, track.bandwidth)
                if !group.codecs.contains(track.codecs ?? "") { group.codecs.append(track.codecs ?? "") }
            }
            groups.append(group)
        }
        return groups
    }

    private func subtitles(_ texts: [Numbered]) throws(DashRefusal) -> [String] {
        var names = Set<String>()
        var lines: [String] = []
        for (index, track) in texts {
            var line =
                "#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID=\"subtitles\",NAME=\"\(unique(name(track.label, track.language, "Subtitles"), &names))\""
                + language(track.language) + ",DEFAULT=NO,AUTOSELECT=YES"
            if track.roles.contains("forced-subtitle") || track.roles.contains("forced_subtitle") {
                line += ",FORCED=YES"
            }
            if track.roles.contains("caption") {
                line +=
                    ",CHARACTERISTICS=\"public.accessibility.transcribes-spoken-dialog,public.accessibility.describes-music-and-sound\""
            }
            lines.append(line + ",URI=\"\(try address(index))\"")
        }
        return lines
    }

    private func language(_ tag: String?) -> String { tag.map { ",LANGUAGE=\"\($0)\"" } ?? "" }

    /// The track's label, else its language's name, else `fallback`: one line, no quotes.
    private func name(_ label: String?, _ language: String?, _ fallback: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in (label ?? "").unicodeScalars.prefix(200)
        where scalar != "\"" && !CharacterSet.controlCharacters.contains(scalar)
            && !CharacterSet.newlines.contains(scalar)
        {
            scalars.append(scalar)
        }
        let clean = String(String(scalars).trimmingCharacters(in: .whitespaces).prefix(64))
        if !clean.isEmpty { return clean }
        return language.flatMap { Locale.current.localizedString(forIdentifier: $0) } ?? fallback
    }

    /// Two tracks of a group may not share a name.
    private func unique(_ name: String, _ taken: inout Set<String>) -> String {
        var candidate = name
        var number = 2
        while !taken.insert(candidate).inserted {
            candidate = "\(name) \(number)"
            number += 1
        }
        return candidate
    }
}
