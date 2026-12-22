import BrowserCore
import Foundation
import Testing

/// The native player's loader tells AVFoundation what a file is, and AVFoundation reads the bytes by
/// that type alone. A playlist must never be passed off as a file the loader streams unrewritten
/// (docs/bugs/2026-12-04-playlist-file-addresses.md), and a real video must keep a type
/// AVFoundation plays.
@Suite struct PlaybackLoadingTests {
    @Test(
        "A playlist's type, by the server or by the address, is never a streamed file's",
        arguments: [
            ("application/vnd.apple.mpegurl", "mp4"), ("audio/mpegurl", "bin"),
            ("application/x-mpegURL; charset=utf-8", "ts"), ("video/mp4", "m3u8"), (nil, "M3U"),
        ] as [(String?, String)])
    func playlists(mimeType: String?, pathExtension: String) {
        #expect(PlaybackLoading.mediaTypeIdentifier(mimeType: mimeType, pathExtension: pathExtension) == nil)
    }

    @Test(
        "A video keeps a type AVFoundation plays: the server's, else the address's, else MPEG-4",
        arguments: [
            ("video/mp4", "php", "public.mpeg-4"), ("video/quicktime", "", "com.apple.quicktime-movie"),
            ("application/octet-stream", "mov", "com.apple.quicktime-movie"), ("text/plain", "txt", "public.mpeg-4"),
            (nil, "m4v", "com.apple.m4v-video"), ("audio/mp4", "", "public.mpeg-4-audio"),
        ] as [(String?, String, String)])
    func videos(mimeType: String?, pathExtension: String, expected: String) {
        #expect(PlaybackLoading.mediaTypeIdentifier(mimeType: mimeType, pathExtension: pathExtension) == expected)
    }

    @Test("The range asked for becomes a Range header; the whole file needs none")
    func ranges() {
        #expect(PlaybackLoading.rangeHeader(offset: 0, length: nil) == nil)
        #expect(PlaybackLoading.rangeHeader(offset: 0, length: 2) == "bytes=0-1")
        #expect(PlaybackLoading.rangeHeader(offset: 2_000_000, length: nil) == "bytes=2000000-")
        #expect(PlaybackLoading.rangeHeader(offset: 100, length: 50) == "bytes=100-149")
    }

    @Test("A 206 answer's Content-Range gives the first byte and the length, when the server knows it")
    func contentRange() {
        #expect(PlaybackLoading.contentRange("bytes 0-1/4254323")?.start == 0)
        #expect(PlaybackLoading.contentRange("bytes 0-1/4254323")?.total == 4_254_323)
        #expect(PlaybackLoading.contentRange("bytes 1000-1999/*")?.total == nil)
        #expect(PlaybackLoading.contentRange("bytes 1000-1999/*")?.start == 1000)
    }

    // A header is the server's own text, and these go into the log from a private tab too
    // (docs/bugs/2026-12-22-playlist-tag-names-reach-the-log.md).
    @Test("The log gets a range or a wait, never the words a server put there")
    func headersInTheLog() {
        #expect(PlaybackLoading.contentRangeForLog(nil) == "whole")
        #expect(PlaybackLoading.contentRangeForLog("bytes 0-1/4254323") == "bytes 0-1/4254323")
        #expect(PlaybackLoading.contentRangeForLog("bytes 1000-1999/*") == "bytes 1000-1999/*")
        #expect(PlaybackLoading.contentRangeForLog("bytes 0-1/film.example") == "an unreadable range")
        #expect(SegmentRetry.forLog(retryAfter: " 120 ") == "120 s")
        #expect(SegmentRetry.forLog(retryAfter: "Tue, 22 Dec 2026 20:00:00 GMT") == "a date")
        #expect(SegmentRetry.forLog(retryAfter: "film.example") == "unreadable")
        #expect(PlaybackLoading.contentRange("items 0-1/2") == nil)
        #expect(PlaybackLoading.contentRange(nil) == nil)
    }
}
