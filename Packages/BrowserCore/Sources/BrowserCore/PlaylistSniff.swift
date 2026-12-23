//
//  PlaylistSniff.swift
//  BrowserCore
//
//  An HLS playlist under an address that does not say so. Some players load their master
//  playlist from a `.txt` address served as text/plain (JW Player on a film site's source A);
//  AVPlayer then refuses it (AVFoundationErrorDomain -11850) although its lines are
//  HLS. The browser reads the first bytes of such an address and, when they open a playlist,
//  tells AVFoundation the type (`AVURLAssetOverrideMIMETypeKey`).
//

import Foundation

public enum PlaylistSniff {
    /// The type AVFoundation gets for a playlist found this way.
    public static let hlsMIMEType = "application/vnd.apple.mpegurl"
    /// How many bytes the browser reads to decide.
    public static let prefixLength = 1024

    /// Path extensions that already tell AVFoundation what the file is; an address with one
    /// of these is never read first.
    static let knownExtensions: Set<String> = ["m3u8", "m3u", "mp4", "m4v", "mov", "m4a", "mp3", "aac", "ts"]

    /// True when the address's path does not name a media type AVFoundation knows (`.txt`,
    /// `.php`, none), so a playlist behind it would be refused unless its type is given.
    public static func needsSniff(_ url: URL) -> Bool {
        !knownExtensions.contains(url.pathExtension.lowercased())
    }

    /// The types servers give HLS playlists (RFC 8216 names the first two; the rest are older
    /// names still served).
    static let hlsMIMETypes: Set<String> = [
        "application/vnd.apple.mpegurl", "audio/mpegurl", "application/x-mpegurl", "audio/x-mpegurl",
        "application/mpegurl", "video/x-mpegurl", "video/mpegurl",
    ]

    /// True when a response's Content-Type names an HLS playlist, parameters ignored.
    public static func isHLSMIMEType(_ contentType: String?) -> Bool {
        guard let type = contentType?.split(separator: ";").first else { return false }
        return hlsMIMETypes.contains(type.trimmingCharacters(in: .whitespaces).lowercased())
    }

    /// True when an address or its answer names a DASH manifest: the `.mpd` ending, or its type.
    public static func isDASH(_ url: URL, mimeType: String? = nil) -> Bool {
        url.pathExtension.lowercased() == "mpd"
            || mimeType?.split(separator: ";").first?.trimmingCharacters(in: .whitespaces).lowercased()
                == "application/dash+xml"
    }

    /// True when the page on screen is a DASH manifest itself, opened by its address. WebKit gives an
    /// HLS playlist or a video file a page with a player, and draws a manifest as the text between
    /// its tags, so the browser offers the film (`BrowserTab`). An error's page, or a web page
    /// under an address that ends in `.mpd`, is none.
    public static func isDASHDocument(_ url: URL, mimeType: String?, status: Int?) -> Bool {
        let type = mimeType?.split(separator: ";").first?.trimmingCharacters(in: .whitespaces).lowercased()
        return (200..<300).contains(status ?? 200) && type != "text/html" && isDASH(url, mimeType: mimeType)
    }

    /// True when `prefix` opens a DASH manifest: XML whose first element is `MPD`, as far as the
    /// prefix goes (a long comment before it can push it out; the type or the ending says so then).
    public static func isDASHManifest(_ prefix: Data) -> Bool {
        let text = String(decoding: prefix, as: UTF8.self).drop { $0.isWhitespace || $0 == "\u{FEFF}" }
        guard text.hasPrefix("<"), let root = text.firstRange(of: /<(?:[\w.-]+:)?MPD[\s>]/) else { return false }
        // Only a declaration and comments before it.
        return text[..<root.lowerBound].firstRange(of: /<[^?!]/) == nil
    }

    /// True when `prefix` opens an HLS playlist: `#EXTM3U` first, after a byte-order mark or
    /// blank space at most.
    public static func isHLSPlaylist(_ prefix: Data) -> Bool {
        var bytes = prefix[...]
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes = bytes.dropFirst(3) }
        bytes = bytes.drop { $0 == 0x20 || $0 == 0x09 || $0 == 0x0A || $0 == 0x0D }
        return bytes.starts(with: Array("#EXTM3U".utf8))
    }
}
