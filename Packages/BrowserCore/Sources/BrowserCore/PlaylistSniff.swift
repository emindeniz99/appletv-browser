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

    /// True when `prefix` opens an HLS playlist: `#EXTM3U` first, after a byte-order mark or
    /// blank space at most.
    public static func isHLSPlaylist(_ prefix: Data) -> Bool {
        var bytes = prefix[...]
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes = bytes.dropFirst(3) }
        bytes = bytes.drop { $0 == 0x20 || $0 == 0x09 || $0 == 0x0A || $0 == 0x0D }
        return bytes.starts(with: Array("#EXTM3U".utf8))
    }
}
