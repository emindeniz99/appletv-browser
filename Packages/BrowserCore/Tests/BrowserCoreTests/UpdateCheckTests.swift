import BrowserCore
import Foundation
import Testing

/// The update check (docs/engine.md, Updates): which versions count as newer, when a request is
/// due, what GitHub's answers change, and when the notice shows. Each rule protects either the
/// user from nagging or the household's shared GitHub budget of 60 requests an hour.
@Suite struct UpdateCheckTests {
    static let start = Date(timeIntervalSince1970: 1_794_700_000)
    static let page = "https://github.com/example/web-browser/releases/tag/v0.3.0"

    static func release(_ tag: String) -> LatestRelease {
        LatestRelease(tag: tag, page: "https://github.com/example/web-browser/releases/tag/\(tag)")
    }

    static func state(latest: String?) -> UpdateState {
        var state = UpdateState()
        state.latest = latest.map(release)
        state.lastAnswer = start
        return state
    }

    static func body(tag: String, draft: Bool = false, prerelease: Bool = false) -> Data {
        Data(
            """
            {"url":"https://api.github.com/repos/example/web-browser/releases/1","html_url":"https://github.com/example/web-browser/releases/tag/\(tag)",
             "id":1,"tag_name":"\(tag)","name":"\(tag)","draft":\(draft),"prerelease":\(prerelease),
             "created_at":"2026-11-15T10:00:00Z","published_at":"2026-11-15T10:00:05Z","assets":[],"body":null}
            """.utf8)
    }

    // MARK: Versions

    @Test("0.10.0 is newer than 0.9.9: string order would miss every release after 0.9")
    func numericOrder() throws {
        let ten = try #require(ReleaseVersion("0.10.0"))
        let nine = try #require(ReleaseVersion("0.9.9"))
        #expect(ten > nine)
        #expect("0.10.0" < "0.9.9", "the string order this guards against")
    }

    @Test("v0.2.0, 0.2.0 and 0.2 are one version: GitHub's tags carry a v, a missing patch is 0")
    func parses() {
        #expect(ReleaseVersion("v0.2.0") == ReleaseVersion("0.2.0"))
        #expect(ReleaseVersion("0.2") == ReleaseVersion("0.2.0"))
        #expect(ReleaseVersion("V1.2.3")?.description == "1.2.3")
    }

    @Test(
        "A tag that is not major.minor.patch does not parse, so a fork's own scheme never nags",
        arguments: ["nightly", "", "v", "0.2.0-beta.1", "0.2.0+build.5", "1", "0..1", "0.2.0.1", "0.x.0", "v 0.2.0"])
    func doesNotParse(tag: String) {
        #expect(ReleaseVersion(tag) == nil)
        let state = Self.state(latest: tag)
        #expect(UpdateCheck.notice(state, running: "0.1.0", today: "2026-11-15") == nil)
    }

    @Test("A running version that does not parse gives no notice either")
    func unparseableRunningVersion() {
        let state = Self.state(latest: "v0.3.0")
        #expect(UpdateCheck.notice(state, running: "0.3.0-dev", today: "2026-11-15") == nil)
    }

    @Test("A running version above the latest gives no notice: the owner's builds from main stay quiet")
    func aheadOfTheLatest() {
        let state = Self.state(latest: "v0.3.0")
        #expect(UpdateCheck.available(state, running: "0.4.0") == nil)
        #expect(UpdateCheck.status(state, running: "0.4.0") == .upToDate)
        #expect(UpdateCheck.available(state, running: "0.3.0") == nil, "an equal version is not newer")
    }

    // MARK: When a request is due

    @Test("No request within 5 minutes of the last one: the IP address's budget is shared")
    func floor() {
        var state = UpdateState()
        #expect(UpdateCheck.isDue(state, now: Self.start), "the first request is due")
        state = UpdateCheck.requested(state, at: Self.start)
        #expect(!UpdateCheck.isDue(state, now: Self.start.addingTimeInterval(299)))
        #expect(UpdateCheck.isDue(state, now: Self.start.addingTimeInterval(300)))
    }

    @Test("The floor counts from the request, answered or not: a failing network still waits")
    func floorCountsFailures() {
        let state = UpdateCheck.unanswered(UpdateCheck.requested(UpdateState(), at: Self.start))
        #expect(!UpdateCheck.isDue(state, now: Self.start.addingTimeInterval(60)))
    }

    @Test("A clock set back does not block the check until it catches up")
    func clockBack() {
        let state = UpdateCheck.requested(UpdateState(), at: Self.start)
        #expect(UpdateCheck.isDue(state, now: Self.start.addingTimeInterval(-3600)))
    }

    @Test("Check Now skips the 5 minutes but never a retry time GitHub gave")
    func checkNow() {
        var state = UpdateCheck.requested(UpdateState(), at: Self.start)
        #expect(UpdateCheck.isDue(state, now: Self.start.addingTimeInterval(10), manual: true))
        state.retryAfter = Self.start.addingTimeInterval(600)
        #expect(!UpdateCheck.isDue(state, now: Self.start.addingTimeInterval(10), manual: true))
        #expect(!UpdateCheck.isDue(state, now: Self.start.addingTimeInterval(599)))
        #expect(UpdateCheck.isDue(state, now: Self.start.addingTimeInterval(600), manual: true))
    }

    // MARK: The request

    @Test("The request carries GitHub's Accept and API version, and the stored ETag")
    func requestHeaders() throws {
        var state = UpdateState()
        let feed = try #require(URL(string: "https://api.github.com/repos/example/web-browser/releases/latest"))
        let first = UpdateCheck.request(for: feed, state: state)
        #expect(first.value(forHTTPHeaderField: "Accept") == "application/vnd.github+json")
        #expect(first.value(forHTTPHeaderField: "X-GitHub-Api-Version") == "2026-03-10")
        #expect(first.value(forHTTPHeaderField: "If-None-Match") == nil)
        #expect(!first.httpShouldHandleCookies)
        state.etag = "W/\"abc\""
        let second = UpdateCheck.request(for: feed, state: state)
        #expect(second.value(forHTTPHeaderField: "If-None-Match") == "W/\"abc\"")
        #expect(
            second.value(forHTTPHeaderField: "Accept") == first.value(forHTTPHeaderField: "Accept"),
            "without the same Accept GitHub answers 200, not 304 (measured)")
    }

    // MARK: Answers

    @Test("A 200 stores the release and its ETag, whatever the header's case")
    func ok() {
        let state = UpdateCheck.answered(
            UpdateState(), status: 200, headers: ["ETag": "W/\"one\""], body: Self.body(tag: "v0.3.0"), at: Self.start)
        #expect(state.latest?.tag == "v0.3.0")
        #expect(state.latest?.page == Self.page)
        #expect(state.latest?.published == "2026-11-15T10:00:05Z")
        #expect(state.etag == "W/\"one\"")
        #expect(state.lastAnswer == Self.start)
        #expect(!state.failed)
    }

    @Test("A 304 keeps the stored release: nothing changed on GitHub")
    func notModified() {
        var state = Self.state(latest: "v0.3.0")
        state.etag = "W/\"one\""
        state.failed = true
        let later = Self.start.addingTimeInterval(600)
        let after = UpdateCheck.answered(state, status: 304, headers: [:], body: Data(), at: later)
        #expect(after.latest == state.latest)
        #expect(after.etag == "W/\"one\"")
        #expect(after.lastAnswer == later)
        #expect(!after.failed)
    }

    @Test("A 404 changes nothing and shows nothing: the repository before it goes public")
    func notFound() {
        let before = UpdateState()
        let after = UpdateCheck.answered(
            before, status: 404, headers: [:], body: Data(#"{"message":"Not Found","status":"404"}"#.utf8),
            at: Self.start)
        #expect(after.latest == nil)
        #expect(after.retryAfter == nil, "a 404 is no reason to wait longer than the floor")
        #expect(UpdateCheck.notice(after, running: "0.1.0", today: "2026-11-15") == nil)
        #expect(UpdateCheck.status(after, running: "0.1.0") == .couldNotCheck)
    }

    @Test("A body that is not a release, a draft or a prerelease leaves the stored release alone")
    func ignoredBodies() {
        let state = Self.state(latest: "v0.3.0")
        let garbage = UpdateCheck.answered(state, status: 200, headers: [:], body: Data("<html>".utf8), at: Self.start)
        #expect(garbage.latest == state.latest)
        #expect(garbage.failed)
        let draft = UpdateCheck.answered(
            state, status: 200, headers: [:], body: Self.body(tag: "v0.4.0", draft: true), at: Self.start)
        #expect(draft.latest == state.latest)
        let pre = UpdateCheck.answered(
            state, status: 200, headers: [:], body: Self.body(tag: "v0.4.0", prerelease: true), at: Self.start)
        #expect(pre.latest == state.latest)
    }

    @Test("A 403 at the primary limit waits until x-ratelimit-reset, Check Now included")
    func primaryLimit() {
        let reset = Self.start.addingTimeInterval(1800)
        let headers = [
            "x-ratelimit-limit": "60", "x-ratelimit-remaining": "0",
            "x-ratelimit-reset": String(Int(reset.timeIntervalSince1970)),
        ]
        let state = UpdateCheck.answered(UpdateState(), status: 403, headers: headers, body: Data(), at: Self.start)
        #expect(state.retryAfter == reset)
        #expect(!UpdateCheck.isDue(state, now: reset.addingTimeInterval(-1), manual: true))
        #expect(UpdateCheck.isDue(state, now: reset))
    }

    @Test("A 429 with retry-after waits that long; with both headers, the later time wins")
    func secondaryLimit() {
        let state = UpdateCheck.answered(
            UpdateState(), status: 429, headers: ["Retry-After": "120"], body: Data(), at: Self.start)
        #expect(state.retryAfter == Self.start.addingTimeInterval(120))
        let both = UpdateCheck.answered(
            UpdateState(), status: 403,
            headers: [
                "retry-after": "120", "x-ratelimit-remaining": "0",
                "x-ratelimit-reset": String(Int(Self.start.timeIntervalSince1970) + 900),
            ], body: Data(), at: Self.start)
        #expect(both.retryAfter == Self.start.addingTimeInterval(900))
    }

    @Test("The reset counts only when nothing remains: every answer carries one")
    func resetWithRemaining() {
        let state = UpdateCheck.answered(
            UpdateState(), status: 403,
            headers: [
                "x-ratelimit-remaining": "12", "x-ratelimit-reset": String(Int(Self.start.timeIntervalSince1970) + 60),
            ],
            body: Data(), at: Self.start)
        #expect(state.retryAfter == Self.start.addingTimeInterval(UpdateCheck.fallbackWait))
    }

    @Test("A 403 or 429 that names no time waits an hour, and no wait is believed past a day")
    func waitBounds() {
        let none = UpdateCheck.answered(UpdateState(), status: 403, headers: [:], body: Data(), at: Self.start)
        #expect(none.retryAfter == Self.start.addingTimeInterval(3600))
        let absurd = UpdateCheck.answered(
            UpdateState(), status: 429, headers: ["retry-after": "99999999"], body: Data(), at: Self.start)
        #expect(absurd.retryAfter == Self.start.addingTimeInterval(24 * 3600))
    }

    // MARK: The notice

    @Test("A newer version shows the first time it is seen")
    func firstSight() {
        let state = Self.state(latest: "v0.3.0")
        #expect(UpdateCheck.notice(state, running: "0.1.0", today: "2026-11-15")?.tag == "v0.3.0")
    }

    @Test("The same version the same local day does not show again; the next local day it does, even 23 hours later")
    func onceADay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Istanbul"))
        // 20:00 one evening and 19:00 the next: 23 hours apart, two calendar days.
        let evening = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 15, hour: 20)))
        let next = evening.addingTimeInterval(23 * 3600)
        let today = UpdateCheck.day(of: evening, calendar: calendar)
        let tomorrow = UpdateCheck.day(of: next, calendar: calendar)
        #expect(today == "2026-11-15")
        #expect(tomorrow == "2026-11-16")

        var state = Self.state(latest: "v0.3.0")
        let release = try #require(UpdateCheck.notice(state, running: "0.1.0", today: today))
        state = UpdateCheck.shown(state, release: release, today: today)
        #expect(UpdateCheck.notice(state, running: "0.1.0", today: today) == nil)
        #expect(UpdateCheck.notice(state, running: "0.1.0", today: tomorrow)?.tag == "v0.3.0")
    }

    @Test("A newer version than the one shown shows at once, on a day something already showed")
    func newerAtOnce() throws {
        var state = Self.state(latest: "v0.3.0")
        let first = try #require(UpdateCheck.notice(state, running: "0.1.0", today: "2026-11-15"))
        state = UpdateCheck.shown(state, release: first, today: "2026-11-15")
        state.latest = Self.release("v0.4.0")
        #expect(UpdateCheck.notice(state, running: "0.1.0", today: "2026-11-15")?.tag == "v0.4.0")
    }

    @Test("A skipped version never shows, in the notice or as Update Available; a newer one does")
    func skip() throws {
        var state = Self.state(latest: "v0.3.0")
        state = UpdateCheck.skipping(state, release: try #require(state.latest))
        #expect(UpdateCheck.notice(state, running: "0.1.0", today: "2026-11-15") == nil)
        #expect(UpdateCheck.notice(state, running: "0.1.0", today: "2026-11-20") == nil)
        #expect(UpdateCheck.available(state, running: "0.1.0") == nil)
        #expect(UpdateCheck.status(state, running: "0.1.0") == .newer("0.3.0"), "Latest Version still names it")
        state.latest = Self.release("v0.3.1")
        #expect(UpdateCheck.notice(state, running: "0.1.0", today: "2026-11-20")?.tag == "v0.3.1")
    }

    @Test("Reaching the latest clears what was shown and skipped, so the next release starts clean")
    func reachingTheLatest() throws {
        var state = Self.state(latest: "v0.3.0")
        let release = try #require(state.latest)
        state = UpdateCheck.shown(state, release: release, today: "2026-11-15")
        state = UpdateCheck.skipping(state, release: release)
        let older = UpdateCheck.reconciled(state, running: "0.2.0")
        #expect(older.noticeShown != nil)
        #expect(older.skipped == "0.3.0")
        let updated = UpdateCheck.reconciled(state, running: "0.3.0")
        #expect(updated.noticeShown == nil)
        #expect(updated.skipped == nil)
        #expect(UpdateCheck.notice(updated, running: "0.3.0", today: "2026-11-15") == nil)
    }

    // MARK: Latest Version's value

    @Test("Latest Version: not checked, couldn't check, up to date, or the newer version")
    func status() {
        #expect(UpdateCheck.status(UpdateState(), running: "0.1.0") == .notChecked)
        #expect(UpdateCheck.status(UpdateCheck.unanswered(UpdateState()), running: "0.1.0") == .couldNotCheck)
        #expect(UpdateCheck.status(Self.state(latest: "v0.1.0"), running: "0.1.0") == .upToDate)
        var known = Self.state(latest: "v0.3.0")
        known.failed = true
        #expect(
            UpdateCheck.status(known, running: "0.1.0") == .newer("0.3.0"),
            "a newer version already known still shows when the last request failed")
    }

    @Test("The state survives its JSON round trip in the device's suite")
    func codable() throws {
        var state = Self.state(latest: "v0.3.0")
        state.etag = "W/\"x\""
        state.retryAfter = Self.start
        state.noticeShown = ShownNotice(version: "0.3.0", day: "2026-11-15")
        state.skipped = "0.2.0"
        let data = try JSONEncoder().encode(state)
        #expect(try JSONDecoder().decode(UpdateState.self, from: data) == state)
        #expect(data.count < 600, "a few hundred bytes in the device's settings room")
    }
}
