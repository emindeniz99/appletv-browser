import BrowserCore
import Foundation
import Testing

/// A film site's player frame served a stream whose media playlists spread the segments over nine
/// hosts that hold the same files; one of them answered 429 (rate limited) to every request. The
/// site's own player moves to another host; AVFoundation ends playback at the first failed segment
/// (`NSURLErrorDomain -1008` on a seek, docs/bugs/2026-12-13-segment-mirror-rate-limited.md). The
/// loader now sends a segment on a host that failed to the same path on another host the same
/// playlist named, and only to one: it never invents a host the stream did not name.
@Suite struct SegmentMirrorsTests {
    private func url(_ text: String) throws -> URL { try #require(URL(string: text)) }

    private func mirrors(_ origins: [String]) -> SegmentMirrors {
        var mirrors = SegmentMirrors()
        mirrors.learn(segmentOrigins: origins)
        return mirrors
    }

    @Test("An origin is the scheme, the host and a port other than the scheme's own")
    func origins() throws {
        #expect(SegmentMirrors.origin(of: try url("https://A.example/f/1.jpg?v=1")) == "https://a.example")
        #expect(SegmentMirrors.origin(of: try url("https://a.example:443/f/1.jpg")) == "https://a.example")
        #expect(SegmentMirrors.origin(of: try url("http://127.0.0.1:8000/s/1.ts")) == "http://127.0.0.1:8000")
        #expect(SegmentMirrors.origin(of: try url("file:///tmp/1.ts")) == nil)
    }

    @Test("A stream on one host has no mirrors: its segments go straight to AVFoundation, unchecked")
    func oneHost() throws {
        let mirrors = mirrors(["https://cdn.example"])
        let segment = try url("https://cdn.example/f/1.ts")
        #expect(!mirrors.hasMirrors(segment))
        #expect(mirrors.candidates(for: segment) == [segment])
    }

    @Test("A host the playlists never named has no mirrors")
    func unnamedHost() throws {
        let mirrors = mirrors(["https://a.example", "https://b.example"])
        let segment = try url("https://c.example/f/1.ts")
        #expect(!mirrors.hasMirrors(segment))
        #expect(mirrors.candidates(for: segment) == [segment])
    }

    @Test("Before anything failed, the segment's own address comes first, then the other hosts in order")
    func unknown() throws {
        let mirrors = mirrors(["https://a.example", "https://b.example", "https://c.example"])
        let segment = try url("https://b.example/f/26/x/7.jpg?v=1")
        #expect(mirrors.hasMirrors(segment))
        #expect(
            mirrors.candidates(for: segment) == [
                segment, try url("https://a.example/f/26/x/7.jpg?v=1"), try url("https://c.example/f/26/x/7.jpg?v=1"),
            ])
    }

    @Test("A host that answered 429, 404 or nothing is skipped; one that answered comes before unchecked ones")
    func failedHostIsSkipped() throws {
        var mirrors = mirrors(["https://a.example", "https://b.example", "https://c.example"])
        mirrors.record("https://b.example", status: 429)
        mirrors.record("https://c.example", status: 206)
        let segment = try url("https://b.example/f/7.jpg?v=1")
        #expect(mirrors.health(of: "https://b.example") == .failed(429))
        #expect(
            mirrors.candidates(for: segment) == [
                try url("https://c.example/f/7.jpg?v=1"), try url("https://a.example/f/7.jpg?v=1"),
            ])
        mirrors.record("https://a.example", status: nil)
        #expect(mirrors.candidates(for: segment) == [try url("https://c.example/f/7.jpg?v=1")])
    }

    @Test("When every host failed, the segment keeps its own address, so AVFoundation reports the server's answer")
    func allFailed() throws {
        var mirrors = mirrors(["https://a.example", "https://b.example"])
        mirrors.record("https://a.example", status: 404)
        mirrors.record("https://b.example", status: 503)
        let segment = try url("https://a.example/f/1.ts")
        #expect(mirrors.candidates(for: segment) == [segment])
    }

    @Test("Which answers count as failures: no answer, 4xx and 5xx; a 2xx answer counts as working")
    func statuses() {
        for status in [200, 206] { #expect(!SegmentMirrors.isFailure(status: status)) }
        for status in [nil, 403, 404, 410, 416, 429, 500, 502, 503] {
            #expect(SegmentMirrors.isFailure(status: status))
        }
    }

    @Test("Playlists that share a host join their hosts: two renditions on overlapping mirrors")
    func groupsJoin() throws {
        var mirrors = SegmentMirrors()
        mirrors.learn(segmentOrigins: ["https://a.example", "https://b.example"])
        mirrors.learn(segmentOrigins: ["https://b.example", "https://c.example"])
        mirrors.learn(segmentOrigins: ["https://x.example", "https://y.example"])
        let segment = try url("https://c.example/1.ts")
        #expect(
            Set(mirrors.candidates(for: segment)) == [
                segment, try url("https://a.example/1.ts"), try url("https://b.example/1.ts"),
            ])
        #expect(mirrors.candidates(for: try url("https://y.example/1.ts")).count == 2)
    }

    @Test("A mirror never turns https into http: only hosts with the segment's scheme count")
    func sameScheme() throws {
        let mirrors = mirrors(["https://a.example", "http://b.example", "https://c.example"])
        let segment = try url("https://a.example/1.ts")
        #expect(mirrors.candidates(for: segment) == [segment, try url("https://c.example/1.ts")])
    }

    @Test("A host that failed once is newly failed only once: a failure the player reports twice replays once")
    func newlyFailed() throws {
        var mirrors = mirrors(["https://a.example", "https://b.example"])
        #expect(mirrors.recordFailure(of: try url("https://a.example/1.ts"), status: 429))
        #expect(!mirrors.recordFailure(of: try url("https://a.example/2.ts"), status: 429))
        // A host outside the mirrors has nowhere else to go.
        #expect(!mirrors.recordFailure(of: try url("https://z.example/1.ts"), status: 429))
        // The last working host failing leaves nothing to replay with.
        #expect(!mirrors.recordFailure(of: try url("https://b.example/1.ts"), status: 429))
    }
}
