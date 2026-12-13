import BrowserCore
import Foundation
import Testing

/// A playlist or key that fails once must not end the video: the loader asks again, a little
/// later, twice at most. An answer that will not change (not found, forbidden) fails at once, so
/// the player's ladder can reload or ask the page without waiting for nothing.
@Suite struct LoadRetryTests {
    private let now = Date(timeIntervalSinceReferenceDate: 1_000)

    @Test("A busy server is asked again after 1 s, then 2 s, then the request fails")
    func backoff() {
        #expect(LoadRetry.delay(attempt: 0, status: 503, error: nil, retryAfter: nil, now: now) == 1)
        #expect(LoadRetry.delay(attempt: 1, status: 502, error: nil, retryAfter: nil, now: now) == 2)
        #expect(LoadRetry.delay(attempt: 2, status: 503, error: nil, retryAfter: nil, now: now) == nil)
    }

    @Test("Answers that will not change fail at once", arguments: [401, 403, 404, 410, 400])
    func finalAnswers(status: Int) {
        #expect(LoadRetry.delay(attempt: 0, status: status, error: nil, retryAfter: nil, now: now) == nil)
    }

    @Test("Retry-After is waited for when short, and fails the request when long")
    func retryAfter() {
        #expect(LoadRetry.delay(attempt: 0, status: 429, error: nil, retryAfter: "3", now: now) == 3)
        #expect(LoadRetry.delay(attempt: 0, status: 503, error: nil, retryAfter: "120", now: now) == nil)
    }

    @Test("A dropped or refused connection is asked again; a refused certificate is not")
    func connectionFailures() {
        #expect(LoadRetry.delay(attempt: 0, status: nil, error: .networkConnectionLost, retryAfter: nil, now: now) == 1)
        #expect(LoadRetry.delay(attempt: 1, status: nil, error: .timedOut, retryAfter: nil, now: now) == 2)
        #expect(
            LoadRetry.delay(attempt: 0, status: nil, error: .serverCertificateUntrusted, retryAfter: nil, now: now)
                == nil)
        #expect(LoadRetry.delay(attempt: 0, status: nil, error: nil, retryAfter: nil, now: now) == nil)
    }
}
