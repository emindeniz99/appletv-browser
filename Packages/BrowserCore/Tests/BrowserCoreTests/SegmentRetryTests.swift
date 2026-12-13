import BrowserCore
import Foundation
import Testing

/// A stream on one host has no other host to move to when that host answers 429 (rate limited) or
/// 503 (busy, often during a deploy): AVFoundation ends playback at the refused segment. Both
/// answers say "later", and `Retry-After` says when. The player waits that long, within a bound the
/// viewer will sit through, and plays on from where it stopped. Every other answer still fails, so
/// a 404 or a 403 does not keep a broken film retrying.
@Suite struct SegmentRetryTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("A 429 or a 503 waits as long as Retry-After says, in seconds")
    func seconds() {
        #expect(SegmentRetry.delay(status: 429, retryAfter: "2", now: now) == 2)
        #expect(SegmentRetry.delay(status: 503, retryAfter: " 0 ", now: now) == 0)
        #expect(SegmentRetry.delay(status: 429, retryAfter: "10", now: now) == 10)
    }

    @Test("Retry-After as a date waits until then; a date already past waits nothing")
    func date() {
        #expect(SegmentRetry.delay(status: 503, retryAfter: "Fri, 15 Jan 2027 08:00:03 GMT", now: now) == 3)
        #expect(SegmentRetry.delay(status: 503, retryAfter: "Fri, 15 Jan 2027 07:59:00 GMT", now: now) == 0)
    }

    @Test("No Retry-After, or one that cannot be read, waits a second")
    func noHeader() {
        #expect(SegmentRetry.delay(status: 429, retryAfter: nil, now: now) == SegmentRetry.defaultWait)
        #expect(SegmentRetry.delay(status: 429, retryAfter: "soon", now: now) == SegmentRetry.defaultWait)
    }

    @Test("A wait longer than a viewer sits through is a failure: the alert says what the server answered")
    func tooLong() {
        // The film site's rate limit asked for 115 s, which is a failure here, not a frozen picture.
        #expect(SegmentRetry.delay(status: 429, retryAfter: "115", now: now) == nil)
        #expect(SegmentRetry.delay(status: 429, retryAfter: "11", now: now) == nil)
    }

    @Test("Only 429 and 503 say later; anything else fails at once")
    func otherStatuses() {
        for status in [nil, 200, 206, 403, 404, 410, 416, 500, 502] {
            #expect(
                SegmentRetry.delay(status: status, retryAfter: "1", now: now) == nil, "\(String(describing: status))")
        }
    }

    @Test("A wait counts for a refusal only: a 2xx needs no wait")
    func isRefusal() {
        #expect(SegmentRetry.isLater(status: 429))
        #expect(SegmentRetry.isLater(status: 503))
        #expect(!SegmentRetry.isLater(status: 404))
        #expect(!SegmentRetry.isLater(status: nil))
    }
}
