//
//  PlaylistRewrite.swift
//  BrowserCore
//
//  The native player loads a page's HLS playlists through the browser (`PlaybackLoader` in the
//  app), and every playlist is rewritten before AVFoundation reads it, so that each address in it
//  comes back to the browser: variant, subtitle and I-frame playlists, keys, initialization
//  sections and segments. Left to itself AVFoundation reads `file:` and `data:` playlists, keys
//  and initialization sections a playlist names (docs/bugs/2026-12-04-playlist-file-addresses.md).
//
//  Each address is made absolute against the playlist's own address and must be http(s) with a
//  host; from an https playlist, plain http is upgraded to https, as browsers upgrade mixed audio
//  and video, and refused when its host is an IP address (`upgraded`).
//  A refused address becomes `MediaLoaderAddress.refused`, which the loader fails. Interstitials
//  (`EXT-X-DATERANGE` with `X-ASSET-URI` or `X-ASSET-LIST`) and content steering are dropped:
//  AVFoundation loads those outside the loader. So is any other tag that carries an address the
//  rewrite does not know, and `EXT-X-DEFINE`, whose variables are substituted here first.
//

import Foundation

/// The addresses the native player's loader hands AVFoundation: the original http(s) address
/// under a scheme that names what the loader does with it, `wbmedia-<kind>-<http|https>`. The
/// rest of the address is kept, so its path still names the file.
public enum MediaLoaderAddress {
    public enum Kind: String, CaseIterable, Sendable {
        /// The video's own address: a playlist or a file, the loader finds out which.
        case root
        /// A variant, subtitle, audio or I-frame playlist: read by the loader and rewritten.
        case playlist
        /// A media segment or part. AVFoundation accepts segment data only as a redirect from a
        /// loader (CoreMediaErrorDomain -12881, "custom url not redirect"), so the loader answers
        /// with the http(s) address and AVFoundation fetches it.
        case segment
        /// A key, an initialization section or session data: read by the loader.
        case resource
        /// A track of a DASH film: a playlist the browser writes from the manifest
        /// (`DashStream.playlist`), named by its number (`dashTrack`).
        case dash
    }

    /// The address of track `index` of the DASH film whose manifest came from `manifest`: on the
    /// manifest's host, so a failure names the right one; nothing asks a server for it.
    public static func dashTrack(_ index: Int, of manifest: URL) -> URL? {
        guard var components = URLComponents(url: manifest, resolvingAgainstBaseURL: true) else { return nil }
        components.percentEncodedPath = "/\(index).m3u8"
        components.percentEncodedQuery = nil
        components.user = nil
        components.password = nil
        return components.url.flatMap { loaderURL(for: $0, kind: .dash) }
    }

    /// The track number in such an address, as `original` gives it.
    public static func dashTrackIndex(of url: URL) -> Int? {
        Int(url.deletingPathExtension().lastPathComponent)
    }

    private static let prefix = "wbmedia-"

    /// The address a refused one is replaced with; the loader fails every request for it.
    public static let refused = URL(string: "wbmedia-refused://refused/")

    /// `url` for the loader, or nil when it is not an http(s) address with a host. The fragment
    /// is left out: it never reaches a server.
    public static func loaderURL(for url: URL, kind: Kind) -> URL? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            url.host()?.isEmpty == false,
            var components = URLComponents(url: url, resolvingAgainstBaseURL: true)
        else { return nil }
        components.fragment = nil
        components.scheme = prefix + kind.rawValue + "-" + scheme
        return components.url
    }

    /// The http(s) address behind a loader address, and what the loader does with it; nil for
    /// any other address, `refused` included.
    public static func original(of url: URL) -> (url: URL, kind: Kind)? {
        guard let scheme = url.scheme?.lowercased(), scheme.hasPrefix(prefix) else { return nil }
        let parts = scheme.dropFirst(prefix.count).split(separator: "-")
        guard parts.count == 2, let kind = Kind(rawValue: String(parts[0])), parts[1] == "http" || parts[1] == "https",
            var components = URLComponents(url: url, resolvingAgainstBaseURL: true)
        else { return nil }
        components.scheme = String(parts[1])
        guard let original = components.url, original.host()?.isEmpty == false else { return nil }
        return (original, kind)
    }
}

public enum PlaylistRewrite {
    public enum Failure: Error, Equatable, Sendable {
        /// The body does not open with `#EXTM3U`.
        case notAPlaylist
        /// Tags of a master playlist and of a media playlist together: AVFoundation and the
        /// rewrite could read it differently, so it is not read at all.
        case masterAndMedia
        /// Neither kind of tag: nothing tells what its addresses are.
        case noTags
        /// Longer than the app holds: a line past `maxLineBytes`, or a rewrite past
        /// `maxRewrittenBytes`.
        case tooLong
    }

    // What one playlist may take. A page's server writes it, and a few KB of variables that named
    // each other, or millions of short addresses under a long one, grew to more memory than the app
    // has (docs/bugs/2026-12-22-playlist-variables-use-up-memory.md). AVFoundation itself read
    // 100,000 variables and an address of a million characters
    // (docs/research/2026-12-22-hls-variable-limits.md), so these are the app's own limits, far
    // above what a stream uses.

    /// `EXT-X-DEFINE` tags read; an address that names a later one is refused.
    static let maxVariables = 1000
    /// An address once its variables are in; a longer one is refused.
    static let maxAddressBytes = 64 * 1024
    /// One line, a megabyte.
    static let maxLineBytes = 1024 * 1024
    /// The whole playlist as AVFoundation gets it. A day of two-second segments with addresses
    /// of 300 characters is 13 MB.
    static let maxRewrittenBytes = 32 * 1024 * 1024

    public struct Result: Equatable, Sendable {
        /// The playlist as AVFoundation gets it, lines ending in LF.
        public var text: String
        public var isMaster: Bool
        /// Why each refused address was refused: its scheme ("file", "data", "skd", "blob", "ftp",
        /// else "other scheme"), "http from https", or "unreadable". For the log, which names no
        /// address.
        public var refused: [String]
        /// The tags left out, by name, one the specification does not have as "other tag": the
        /// log names them, from a private tab too, and a page can call a tag what it likes
        /// (docs/bugs/2026-12-22-playlist-tag-names-reach-the-log.md).
        public var dropped: [String]
        /// How many plain http addresses in an https playlist were upgraded to https (`upgraded`).
        public var upgraded = 0
        /// The origins of the segments a media playlist names, each once, in order: the hosts the
        /// loader may send a failed segment to (`SegmentMirrors`).
        public var segmentOrigins: [String] = []
        /// A key tag names FairPlay (`isFairPlay`): only WebKit's own player, with the page's key
        /// server, can play the stream.
        public var usesFairPlay = false
    }

    /// Tags only a master playlist has. `#EXT-X-MEDIA:` with its colon: `#EXT-X-MEDIA-SEQUENCE`
    /// belongs to a media playlist.
    private static let masterTags = [
        "#EXT-X-STREAM-INF", "#EXT-X-I-FRAME-STREAM-INF", "#EXT-X-MEDIA:", "#EXT-X-SESSION-DATA",
        "#EXT-X-SESSION-KEY", "#EXT-X-CONTENT-STEERING",
    ]
    /// Tags only a media playlist has.
    private static let mediaTags = [
        "#EXTINF", "#EXT-X-TARGETDURATION", "#EXT-X-MEDIA-SEQUENCE", "#EXT-X-ENDLIST", "#EXT-X-BYTERANGE",
        "#EXT-X-MAP", "#EXT-X-PART", "#EXT-X-KEY", "#EXT-X-PLAYLIST-TYPE", "#EXT-X-DISCONTINUITY",
        "#EXT-X-PROGRAM-DATE-TIME", "#EXT-X-PRELOAD-HINT", "#EXT-X-SKIP", "#EXT-X-PART-INF",
    ]

    /// The tags of RFC 8216bis (draft 18) that carry an attribute list: the only names that go into
    /// `Result.dropped`.
    private static let attributeTags: Set<String> = [
        "EXT-X-CONTENT-STEERING", "EXT-X-DATERANGE", "EXT-X-DEFINE", "EXT-X-I-FRAME-STREAM-INF", "EXT-X-KEY",
        "EXT-X-MAP", "EXT-X-MEDIA", "EXT-X-PART", "EXT-X-PART-INF", "EXT-X-PRELOAD-HINT", "EXT-X-RENDITION-REPORT",
        "EXT-X-SERVER-CONTROL", "EXT-X-SESSION-DATA", "EXT-X-SESSION-KEY", "EXT-X-SKIP", "EXT-X-START",
        "EXT-X-STREAM-INF",
    ]

    /// `data`, a playlist fetched from `base` (its address after redirects), with every address
    /// rewritten for the loader.
    public static func rewrite(_ data: Data, base: URL) throws(Failure) -> Result {
        var body = data[...]
        if body.starts(with: [0xEF, 0xBB, 0xBF]) { body = body.dropFirst(3) }
        let text = String(decoding: body, as: UTF8.self)
        var lines: [String] = []
        // Swift counts "\r\n" as one Character, so this splits CRLF, LF and CR alike.
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            lines.append(line.trimmingCharacters(in: .whitespaces))
        }
        guard lines.first(where: { !$0.isEmpty }) == "#EXTM3U" else { throw .notAPlaylist }
        guard lines.allSatisfy({ $0.utf8.count <= maxLineBytes }) else { throw .tooLong }
        let upper = lines.map { $0.uppercased() }
        let isMaster = upper.contains { line in masterTags.contains { line.hasPrefix($0) } }
        let isMedia = upper.contains { line in mediaTags.contains { line.hasPrefix($0) } }
        if isMaster && isMedia { throw .masterAndMedia }
        if !isMaster && !isMedia { throw .noTags }

        var rewriter = Rewriter(base: base, isMaster: isMaster)
        rewriter.collectDefinitions(lines)
        var out: [String] = []
        out.reserveCapacity(lines.count)
        var bytes = 0
        for line in lines {
            guard let rewritten = rewriter.rewrite(line) else { continue }
            bytes += rewritten.utf8.count + 1
            guard bytes <= maxRewrittenBytes else { throw .tooLong }
            out.append(rewritten)
        }
        return Result(
            text: out.joined(separator: "\n") + "\n", isMaster: isMaster, refused: rewriter.refused,
            dropped: rewriter.dropped, upgraded: rewriter.upgraded, segmentOrigins: rewriter.segmentOrigins,
            usesFairPlay: rewriter.usesFairPlay)
    }

    /// A key that only FairPlay opens: the key format Apple's key delivery names, or an `skd:`
    /// address, which only an app's own content key session (or WebKit's, for the page) can
    /// answer. Both SAMPLE-AES and SAMPLE-AES-CTR streams name one.
    static func isFairPlay(_ attributes: AttributeList) -> Bool {
        attributes.value(of: "KEYFORMAT")?.lowercased() == "com.apple.streamingkeydelivery"
            || attributes.value(of: "URI")?.lowercased().hasPrefix("skd:") == true
    }

    /// What the browser makes of an address a playlist or a DASH manifest names.
    public enum Address: Equatable, Sendable {
        /// Absolute, http(s) with a host; `isUpgraded` from plain http (`upgraded`).
        case load(URL, isUpgraded: Bool)
        /// Not loaded, and why (`Result.refused`).
        case refused(String)
    }

    /// `raw` made absolute against `base` and checked: the one rule for every address a stranger's
    /// playlist or manifest names.
    public static func address(_ raw: String, base: URL) -> Address {
        guard let url = URL(string: raw, relativeTo: base)?.absoluteURL, let scheme = url.scheme?.lowercased() else {
            return .refused("unreadable")
        }
        guard scheme == "http" || scheme == "https" else {
            // The log names only schemes it knows: a page chooses the rest.
            return .refused(["file", "data", "skd", "blob", "ftp"].contains(scheme) ? scheme : "other scheme")
        }
        guard url.host()?.isEmpty == false else { return .refused("unreadable") }
        guard base.scheme?.lowercased() == "https", scheme == "http" else { return .load(url, isUpgraded: false) }
        guard let upgraded = upgraded(url) else { return .refused("http from https") }
        return .load(upgraded, isUpgraded: true)
    }

    /// A plain http address named by an https playlist, upgraded to https as browsers upgrade
    /// mixed audio and video (W3C Mixed Content, "upgrade a mixed content request"; Safari since
    /// 18): only the scheme changes, and port 80 becomes https's own. Nil for a host that is an IP
    /// address, which the specification leaves unupgraded and so blocked: a certificate seldom
    /// names one. Never http: that would send the stream's Referer and cookies in clear, and
    /// AVFoundation adds the Referer to every segment it fetches
    /// (docs/research/2026-12-05-mixed-content-in-streams.md).
    public static func upgraded(_ url: URL) -> URL? {
        guard url.scheme?.lowercased() == "http", let host = url.host(percentEncoded: false), !host.isEmpty,
            !isIPAddress(host),
            var components = URLComponents(url: url, resolvingAgainstBaseURL: true)
        else { return nil }
        components.scheme = "https"
        if components.port == 80 { components.port = nil }
        return components.url
    }

    /// An IPv4 address in dotted form, or any IPv6 address (bracketed in a URL).
    private static func isIPAddress(_ host: String) -> Bool {
        if host.contains(":") || host.hasPrefix("[") { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
    }

    /// One playlist's rewrite: its variables, and what it refused and dropped.
    private struct Rewriter {
        let base: URL
        let isMaster: Bool
        var variables: [String: String] = [:]
        var refused: [String] = []
        var dropped: [String] = []
        var upgraded = 0
        var segmentOrigins: [String] = []
        var usesFairPlay = false

        /// `EXT-X-DEFINE`'s NAME and VALUE, and QUERYPARAM from the playlist's own address.
        /// IMPORT needs the master's variables, which a media playlist is fetched without: its
        /// references stay, and an address holding one is refused as unreadable.
        mutating func collectDefinitions(_ lines: [String]) {
            let definitions = lines.lazy.filter { $0.uppercased().hasPrefix("#EXT-X-DEFINE:") }
            for line in definitions.prefix(PlaylistRewrite.maxVariables) {
                let attributes = AttributeList(line.dropFirst("#EXT-X-DEFINE:".count))
                if let name = attributes.value(of: "NAME"), let value = attributes.value(of: "VALUE") {
                    variables[name] = value
                } else if let name = attributes.value(of: "QUERYPARAM") {
                    let items = URLComponents(url: base, resolvingAgainstBaseURL: true)?.queryItems
                    if let value = items?.first(where: { $0.name == name })?.value { variables[name] = value }
                }
            }
        }

        /// The line as AVFoundation gets it, or nil to leave it out.
        mutating func rewrite(_ line: String) -> String? {
            if line.isEmpty { return line }
            guard line.hasPrefix("#") else {
                // A URI line: a variant playlist in a master, a segment in a media playlist.
                return address(line, kind: isMaster ? .playlist : .segment)
            }
            let upper = line.uppercased()
            // A comment: AVFoundation reads only tags.
            guard upper.hasPrefix("#EXT") else { return line }
            let colon = line.firstIndex(of: ":")
            let name = colon.map { String(upper[..<$0]) } ?? upper
            guard let colon else { return line }
            var attributes = AttributeList(line[line.index(after: colon)...])
            if name == "#EXT-X-KEY" || name == "#EXT-X-SESSION-KEY", PlaylistRewrite.isFairPlay(attributes) {
                usesFairPlay = true
            }
            switch name {
            case "#EXT-X-DEFINE", "#EXT-X-CONTENT-STEERING":
                drop(name)
                return nil
            case "#EXT-X-DATERANGE":
                let isInterstitial =
                    attributes.value(of: "CLASS") == "com.apple.hls.interstitial"
                    || attributes.contains("X-ASSET-URI") || attributes.contains("X-ASSET-LIST")
                if isInterstitial || attributes.hasAddress {
                    drop(name)
                    return nil
                }
                return line
            default:
                break
            }
            // Only tags written in capitals, as the specification has them, keep an address:
            // what AVFoundation makes of another spelling is not known.
            let known = String(line[..<colon]) == name
            guard let kind = Self.addressKind(of: name, attributes: attributes), known else {
                if attributes.hasAddress {
                    drop(name)
                    return nil
                }
                return line
            }
            guard attributes.contains("URI") else { return line }
            attributes.rewriteValues(named: "URI") { address($0, kind: kind) ?? "" }
            return String(line[...colon]) + attributes.text
        }

        /// Notes that the tag `name`, with its `#`, was left out.
        private mutating func drop(_ name: String) {
            let tag = String(name.dropFirst())
            dropped.append(PlaylistRewrite.attributeTags.contains(tag) ? tag : "other tag")
        }

        /// What the loader does with a tag's URI attribute; nil for a tag that has none.
        static func addressKind(of name: String, attributes: AttributeList) -> MediaLoaderAddress.Kind? {
            switch name {
            case "#EXT-X-MEDIA", "#EXT-X-I-FRAME-STREAM-INF", "#EXT-X-RENDITION-REPORT": .playlist
            case "#EXT-X-KEY", "#EXT-X-SESSION-KEY", "#EXT-X-MAP", "#EXT-X-SESSION-DATA": .resource
            case "#EXT-X-PART": .segment
            case "#EXT-X-PRELOAD-HINT": attributes.value(of: "TYPE")?.uppercased() == "MAP" ? .resource : .segment
            default: nil
            }
        }

        /// `raw` made absolute against the playlist and given to the loader, or the refused
        /// address with the reason kept.
        mutating func address(_ raw: String, kind: MediaLoaderAddress.Kind) -> String? {
            guard let substituted = substitute(raw), !substituted.contains("{$") else { return refuse("unreadable") }
            let target: URL
            switch PlaylistRewrite.address(substituted, base: base) {
            case .refused(let reason): return refuse(reason)
            case .load(let url, let wasUpgraded):
                target = url
                if wasUpgraded { upgraded += 1 }
            }
            guard let loader = MediaLoaderAddress.loaderURL(for: target, kind: kind) else {
                return refuse("unreadable")
            }
            if kind == .segment, let origin = SegmentMirrors.origin(of: target), !segmentOrigins.contains(origin) {
                segmentOrigins.append(origin)
            }
            return loader.absoluteString
        }

        mutating func refuse(_ reason: String) -> String? {
            refused.append(reason)
            return MediaLoaderAddress.refused?.absoluteString
        }

        /// `{$name}` replaced by the playlist's variable of that name, once and left to right: a
        /// value is put in as it is, as AVFoundation does. Nil for a name the playlist does not
        /// define and for an address past `maxAddressBytes`.
        func substitute(_ text: String) -> String? {
            var result = ""
            var rest = text[...]
            while let open = rest.range(of: "{$") {
                guard let close = rest[open.upperBound...].firstIndex(of: "}"),
                    let value = variables[String(rest[open.upperBound..<close])]
                else { return nil }
                result += rest[..<open.lowerBound]
                result += value
                guard result.utf8.count <= PlaylistRewrite.maxAddressBytes else { return nil }
                rest = rest[rest.index(after: close)...]
            }
            return result + rest
        }
    }
}

/// A tag's attribute list (`NAME=VALUE,NAME="quoted, with commas"`), kept in order so the tag can
/// be written back with only its URI values changed. Names are matched without regard to case.
struct AttributeList {
    struct Attribute {
        var name: String
        var value: String
        var isQuoted: Bool
    }

    var attributes: [Attribute] = []

    init(_ text: Substring) {
        var rest = text[...]
        while !rest.isEmpty {
            // A piece with no `=` before the next comma is kept as a value without a name. Looked for
            // only up to that comma, so a line of commas is not read once for each of them.
            let end = rest.firstIndex(of: ",") ?? rest.endIndex
            guard let equals = rest[..<end].firstIndex(of: "=") else {
                attributes.append(Attribute(name: "", value: String(rest[..<end]), isQuoted: false))
                rest = end < rest.endIndex ? rest[rest.index(after: end)...] : ""
                continue
            }
            let name = String(rest[..<equals]).trimmingCharacters(in: .whitespaces)
            var valueStart = rest.index(after: equals)
            while valueStart < rest.endIndex, rest[valueStart] == " " { valueStart = rest.index(after: valueStart) }
            if valueStart < rest.endIndex, rest[valueStart] == "\"" {
                let open = rest.index(after: valueStart)
                // An unterminated quote runs to the end of the line.
                let close = rest[open...].firstIndex(of: "\"") ?? rest.endIndex
                attributes.append(Attribute(name: name, value: String(rest[open..<close]), isQuoted: true))
                rest = close < rest.endIndex ? rest[rest.index(after: close)...] : ""
                if let next = rest.firstIndex(of: ",") { rest = rest[rest.index(after: next)...] } else { rest = "" }
            } else {
                let end = rest[valueStart...].firstIndex(of: ",") ?? rest.endIndex
                attributes.append(Attribute(name: name, value: String(rest[valueStart..<end]), isQuoted: false))
                rest = end < rest.endIndex ? rest[rest.index(after: end)...] : ""
            }
        }
    }

    func value(of name: String) -> String? {
        attributes.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    func contains(_ name: String) -> Bool { value(of: name) != nil }

    /// Whether an attribute may hold an address: a name with URI in it (URI, X-ASSET-URI,
    /// SERVER-URI) or X-ASSET-LIST.
    var hasAddress: Bool {
        attributes.contains { attribute in
            let name = attribute.name.uppercased()
            return name.contains("URI") || name == "X-ASSET-LIST"
        }
    }

    /// Every attribute called `name` gets `transform` of its value, quoted.
    mutating func rewriteValues(named name: String, _ transform: (String) -> String) {
        for index in attributes.indices where attributes[index].name.caseInsensitiveCompare(name) == .orderedSame {
            attributes[index].value = transform(attributes[index].value)
            attributes[index].isQuoted = true
        }
    }

    /// The list written back.
    var text: String {
        attributes.map { attribute in
            let value = attribute.isQuoted ? "\"\(attribute.value)\"" : attribute.value
            return attribute.name.isEmpty ? value : "\(attribute.name)=\(value)"
        }
        .joined(separator: ",")
    }
}
