import BrowserCore
import Foundation
import Testing

/// AVPlayer refuses an HLS playlist served as text/plain from a `.txt` address (-11850), which is how JW Player's
/// source on the film site serves it. The browser reads the first bytes of an address whose path names no media type
/// and plays a playlist as one; everything else keeps AVFoundation's own judgement, so a real file is never mistyped.
@Suite struct PlaylistSniffTests {
    @Test(
        "Only an address whose path names no media type is read first",
        arguments: [
            ("https://srv1.cdn.test/hls/movie.mp4/txt/master.txt?s=token", true),
            ("https://cdn.test/play.php?id=1", true), ("https://cdn.test/stream", true),
            ("https://cdn.test/hls/master.m3u8?e=14400", false), ("https://cdn.test/a.MP4", false),
            ("https://cdn.test/a.mov", false), ("https://cdn.test/seg.ts", false),
        ])
    func needsSniff(address: String, expected: Bool) throws {
        #expect(PlaylistSniff.needsSniff(try #require(URL(string: address))) == expected)
    }

    @Test("A playlist opens with #EXTM3U, after a byte-order mark or blank space at most")
    func playlists() {
        #expect(PlaylistSniff.isHLSPlaylist(Data("#EXTM3U\n#EXT-X-VERSION:3\n".utf8)))
        #expect(PlaylistSniff.isHLSPlaylist(Data([0xEF, 0xBB, 0xBF]) + Data("#EXTM3U\r\n".utf8)))
        #expect(PlaylistSniff.isHLSPlaylist(Data("\r\n  #EXTM3U".utf8)))
    }

    @Test("Anything else is left alone: an MP4, an error page, a playlist named only further down, nothing")
    func notPlaylists() {
        #expect(!PlaylistSniff.isHLSPlaylist(Data([0, 0, 0, 0x20]) + Data("ftypisom".utf8)))
        #expect(!PlaylistSniff.isHLSPlaylist(Data("<!doctype html><title>#EXTM3U</title>".utf8)))
        #expect(!PlaylistSniff.isHLSPlaylist(Data("# comment\n#EXTM3U".utf8)))
        #expect(!PlaylistSniff.isHLSPlaylist(Data("#EXTM".utf8)))
        #expect(!PlaylistSniff.isHLSPlaylist(Data()))
    }
}
