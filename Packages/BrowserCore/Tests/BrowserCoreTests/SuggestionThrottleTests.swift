import BrowserCore
import Foundation
import Testing

/// With suggestions on by default, an engine that starts refusing must be left alone rather than asked on
/// every key, or it may block the TV's address for searches too; and no burst of typing may send more
/// than 30 requests a minute. The clock is a plain number of seconds, so each test sets the time itself.
@Suite struct SuggestionThrottleTests {
    private let google = URL(string: "https://suggestqueries.google.com/complete/search?client=firefox&q=apple")!
    private let bing = URL(string: "https://www.bing.com/osjson.aspx?query=apple")!

    @Test("An engine that answers 429 or 403 is not asked for 10 minutes, then is asked again", arguments: [429, 403])
    func refusalBacksOffForTenMinutes(status: Int) {
        let throttle = Throttle()
        #expect(throttle.mayAsk(google, at: 0))
        #expect(throttle.answered(google, status: status, at: 1))
        #expect(!throttle.mayAsk(google, at: 2))
        #expect(!throttle.mayAsk(google, at: 1 + SuggestionThrottle.backOff - 1))
        #expect(throttle.mayAsk(google, at: 1 + SuggestionThrottle.backOff))
        #expect(SuggestionThrottle.backOff == 600)
    }

    @Test("Other answers start no back-off", arguments: [200, 204, 404, 500, 503])
    func otherStatusesKeepAsking(status: Int) {
        let throttle = Throttle()
        #expect(throttle.mayAsk(google, at: 0))
        #expect(!throttle.answered(google, status: status, at: 1))
        #expect(throttle.mayAsk(google, at: 2))
    }

    @Test("A back-off is reported once: a refusal to a request already in flight extends it without a second report")
    func backOffIsReportedOnce() {
        let throttle = Throttle()
        #expect(throttle.mayAsk(google, at: 0))
        #expect(throttle.mayAsk(google, at: 0.3))
        #expect(throttle.answered(google, status: 429, at: 1))
        #expect(!throttle.answered(google, status: 429, at: 2))
        #expect(!throttle.mayAsk(google, at: 1 + SuggestionThrottle.backOff))
        #expect(throttle.mayAsk(google, at: 2 + SuggestionThrottle.backOff))
        // A refusal after the back-off ended starts, and reports, a new one.
        #expect(throttle.answered(google, status: 403, at: 3 + SuggestionThrottle.backOff))
    }

    @Test("A refusal from one engine leaves another engine the user switches to free to answer")
    func backOffIsPerHost() {
        let throttle = Throttle()
        #expect(throttle.mayAsk(google, at: 0))
        #expect(throttle.answered(google, status: 429, at: 1))
        #expect(throttle.mayAsk(bing, at: 2))
    }

    @Test("At most 30 requests go in any 60 seconds; the 31st waits until the first is a minute old")
    func thirtyAMinute() {
        let throttle = Throttle()
        for second in 0..<30 { #expect(throttle.mayAsk(google, at: Double(second))) }
        #expect(!throttle.mayAsk(google, at: 30))
        #expect(!throttle.mayAsk(bing, at: 59.9), "the cap is for all engines together")
        #expect(throttle.mayAsk(google, at: 60))
        #expect(!throttle.mayAsk(google, at: 60.5), "the second request, at 1 s, is still inside the minute")
        #expect(SuggestionThrottle.perMinute == 30)
    }

    @Test("A request refused by the cap or a back-off does not count toward the minute")
    func refusedRequestsDoNotCount() {
        let throttle = Throttle()
        #expect(throttle.mayAsk(google, at: 0))
        #expect(throttle.answered(google, status: 429, at: 0))
        for second in 1...100 { #expect(!throttle.mayAsk(google, at: Double(second))) }
        // A hundred refused asks in the last minute and a half used none of the 30.
        for second in 0..<30 { #expect(throttle.mayAsk(bing, at: 100 + Double(second) / 10)) }
        #expect(!throttle.mayAsk(bing, at: 103))
    }

    @Test("The log line names the host and status, never what was typed")
    func logLineHasNoQuery() {
        let typed = URL(string: "https://duckduckgo.com/ac/?q=wbtypedsecret&type=list")!
        let line = SuggestionThrottle.logLine(typed, status: 429)
        #expect(line.contains("duckduckgo.com"))
        #expect(line.contains("429"))
        #expect(!line.contains("wbtypedsecret"))
        #expect(!line.contains("q="))
    }
}

/// The throttle behind a reference, so `#expect` can call its mutating methods.
private final class Throttle {
    private var throttle = SuggestionThrottle()

    func mayAsk(_ url: URL, at now: Double) -> Bool { throttle.mayAsk(url, at: now) }

    func answered(_ url: URL, status: Int, at now: Double) -> Bool { throttle.answered(url, status: status, at: now) }
}
