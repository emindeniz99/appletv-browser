//
//  PlaybackLoading.swift
//  BrowserCore
//
//  The rules of the native player's loader (`PlaybackLoader` in the app) that need no
//  AVFoundation: the limits of what it holds, the byte ranges it asks for, and the type it tells
//  AVFoundation a file has. AVFoundation decides how to read a file from that type alone, so a
//  playlist's type is never given to a file the loader streams.
//

import Foundation
import UniformTypeIdentifiers

public enum PlaybackLoading {
    /// The most a playlist may be: a three-hour film in 2 s segments is about 500 KB, a day of a
    /// live stream's window about 5 MB. The loader holds a playlist whole to rewrite it.
    public static let maxPlaylistBytes = 8 * 1024 * 1024
    /// The most a key, an initialization section or session data may be, held whole too. A key is
    /// 16 bytes; an initialization section a few KB.
    public static let maxResourceBytes = 16 * 1024 * 1024
    /// How long a playlist or such a resource may take in all, as the subtitle fetch.
    public static let resourceTimeout: TimeInterval = 20
    /// The longest silence in a file's stream before it fails; the stream itself may last as long
    /// as the film.
    public static let streamSilenceTimeout: TimeInterval = 30

    /// The Range header for `length` bytes from `offset`, or to the end; nil for the whole file.
    public static func rangeHeader(offset: Int64, length: Int64?) -> String? {
        guard let length else { return offset > 0 ? "bytes=\(offset)-" : nil }
        guard length > 0 else { return nil }
        return "bytes=\(offset)-\(offset + length - 1)"
    }

    /// The first byte and the full length a 206 answer names: `Content-Range: bytes 0-1/12345`.
    /// The length is nil when the server writes `*`.
    public static func contentRange(_ header: String?) -> (start: Int64, total: Int64?)? {
        guard let header, header.lowercased().hasPrefix("bytes ") else { return nil }
        let parts = header.dropFirst("bytes ".count).split(separator: "/", maxSplits: 1)
        guard parts.count == 2, let start = parts[0].split(separator: "-").first.flatMap({ Int64($0) }) else {
            return nil
        }
        return (start, Int64(parts[1]))
    }

    /// A `Content-Range` for the log: as it stands when it is one, never a server's own words
    /// (docs/bugs/2026-12-22-playlist-tag-names-reach-the-log.md).
    public static func contentRangeForLog(_ header: String?) -> String {
        guard let header else { return "whole" }
        let isRange = header.count <= 80 && header.wholeMatch(of: /bytes [0-9]+-[0-9]+\/([0-9]+|\*)/) != nil
        return isRange ? header : "an unreadable range"
    }

    /// The type AVFoundation gets for a file the loader streams: from the server's Content-Type
    /// when it names audio or video, else from the address's extension, else `fallback`. Nil for a
    /// playlist, by either: the loader reads playlists only as playlists, rewritten.
    public static func mediaTypeIdentifier(
        mimeType: String?, pathExtension: String, fallback: UTType = .mpeg4Movie
    ) -> String? {
        if PlaylistSniff.isHLSMIMEType(mimeType) { return nil }
        let byExtension = UTType(filenameExtension: pathExtension.lowercased())
        if let byExtension, byExtension.conforms(to: .m3uPlaylist) { return nil }
        let mime = mimeType?.split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        if let mime, let type = UTType(mimeType: mime), type.conforms(to: .audiovisualContent) {
            return type.identifier
        }
        if let byExtension, byExtension.conforms(to: .audiovisualContent) { return byExtension.identifier }
        return fallback.identifier
    }

    /// The type of an HLS playlist for AVFoundation.
    public static let playlistTypeIdentifier = UTType.m3uPlaylist.identifier
}
