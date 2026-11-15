//
//  UpdateCheck.swift
//  BrowserCore
//
//  Whether a newer release is out (docs/engine.md, Updates; the design is
//  docs/research/2026-11-15-updates-and-versioning.md). The app asks GitHub's
//  `releases/latest` at launch and at every return to the front, no more than once every 5
//  minutes, and shows a toast the first time it sees a newer version, then at most once a local
//  calendar day for that version. Everything here is pure: the app's `UpdateChecker` sends the
//  one request and keeps `UpdateState` in the device's suite.
//

import Foundation

/// A release version as this project writes it: major.minor.patch, with an optional `v` in front
/// and a missing patch read as 0 (`0.2` is `0.2.0`). Anything else, such as `0.2.0-beta.1`, a
/// word or an empty tag, does not parse, so a fork's own tags never cause a notice.
public struct ReleaseVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init?(_ text: String) {
        var text = Substring(text.trimmingCharacters(in: .whitespaces))
        if text.first == "v" || text.first == "V" { text = text.dropFirst() }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count),
            parts.allSatisfy({ !$0.isEmpty && $0.count <= 9 && $0.allSatisfy { ("0"..."9").contains($0) } })
        else { return nil }
        let numbers = parts.compactMap { Int($0) }
        major = numbers[0]
        minor = numbers[1]
        patch = numbers.count > 2 ? numbers[2] : 0
    }

    /// Number by number: `0.10.0` is newer than `0.9.9`, which string order gets wrong.
    public static func < (a: ReleaseVersion, b: ReleaseVersion) -> Bool {
        (a.major, a.minor, a.patch) < (b.major, b.minor, b.patch)
    }

    public var description: String { "\(major).\(minor).\(patch)" }
}

/// The latest release GitHub named: its tag (`v0.3.0`), its page (`html_url`) and when it was
/// published.
public struct LatestRelease: Codable, Equatable, Sendable {
    public var tag: String
    public var page: String
    public var published: String?

    public init(tag: String, page: String, published: String? = nil) {
        self.tag = tag
        self.page = page
        self.published = published
    }

    public var version: ReleaseVersion? { ReleaseVersion(tag) }
}

/// The version a notice showed for, and the local calendar day it showed (`UpdateCheck.day`).
public struct ShownNotice: Codable, Equatable, Sendable {
    public var version: String
    public var day: String

    public init(version: String, day: String) {
        self.version = version
        self.day = day
    }
}

/// What the device keeps about the check, one JSON value of a few hundred bytes (`updates.state`
/// in the device's suite). Nothing here names a page, a tab or a profile.
public struct UpdateState: Codable, Equatable, Sendable {
    /// When the last request went out; the 5 minute floor counts from it.
    public var lastRequest: Date?
    /// When GitHub last answered with a release or a 304.
    public var lastAnswer: Date?
    /// The last request got no usable answer (no connection, 403, 404, 429, a body that is not a
    /// release).
    public var failed = false
    /// The ETag of the last 200, sent back as `If-None-Match`.
    public var etag: String?
    public var latest: LatestRelease?
    /// No request before this time, Check Now included: GitHub's rate limit said so.
    public var retryAfter: Date?
    public var noticeShown: ShownNotice?
    /// The version Skip This Version hid; a newer one shows again.
    public var skipped: String?

    public init() {}
}

/// What Settings > About > Latest Version says.
public enum LatestStatus: Equatable, Sendable {
    case notChecked
    case couldNotCheck
    case upToDate
    /// A newer version, as `ReleaseVersion` writes it.
    case newer(String)
}

public enum UpdateCheck {
    /// At most one request every 5 minutes: the unauthenticated limit is 60 an hour for the whole
    /// IP address, which every Apple TV, script and simulator behind it shares.
    public static let floor: TimeInterval = 5 * 60
    /// A 403 or 429 that names no time to wait: an hour.
    public static let fallbackWait: TimeInterval = 60 * 60
    /// A wait GitHub names is believed up to a day; beyond that the clock or the header is wrong.
    public static let longestWait: TimeInterval = 24 * 60 * 60
    /// The REST API version the app asks for (GitHub answers as 2022-11-28 without the header).
    public static let apiVersion = "2026-03-10"
    /// Sent the same on every request: the ETag differs with the media type, and a conditional
    /// request without the same `Accept` got 200 instead of 304 (measured 2026-11-15).
    public static let accept = "application/vnd.github+json"

    /// The longest tag, page, ETag and publication time the device keeps. GitHub's are far
    /// shorter (`v0.3.0`, `https://github.com/<owner>/<repo>/releases/tag/v0.3.0`, `W/"<64 hex>"`,
    /// `2026-11-15T12:00:00Z`); a feed that answers longer ones is not GitHub's, and its answer
    /// is not kept.
    public static let maxTagLength = 64
    public static let maxPageLength = 512
    public static let maxETagLength = 256
    public static let maxPublishedLength = 64

    // MARK: The feed

    /// The feed the check may ask, from the build's `UPDATE_FEED_URL` or a launch's
    /// `-WBUpdateFeedURL`: an https address, or an http one too when `allowsHTTP` (Debug builds,
    /// which ask the test server's mock on this Mac). Nil turns the check off: no request.
    /// Plain http to the device's own loopback is asked in every build: no one on the network can
    /// read or change it, which is what https protects, and it lets the milestone check run the
    /// update tests against the mock in a Release build (2026-11-16; before, all of them failed).
    public static func feed(_ value: String, allowsHTTP: Bool) -> URL? {
        guard let url = URL(string: value.trimmingCharacters(in: .whitespaces)), url.host() != nil else { return nil }
        switch url.scheme?.lowercased() {
        case "https": return url
        case "http": return allowsHTTP || isLoopback(url) ? url : nil
        default: return nil
        }
    }

    /// `127.0.0.0/8`, `::1` or `localhost`: an address that never leaves the device.
    static func isLoopback(_ url: URL) -> Bool {
        guard let host = url.host(percentEncoded: false)?.lowercased() else { return false }
        if host == "localhost" || host == "::1" || host == "[::1]" { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts[0] == "127" && parts.allSatisfy { UInt8($0) != nil }
    }

    /// The repository a feed is about: the two path parts after `repos` in GitHub's
    /// `/repos/{owner}/{repo}/releases/latest`, which the test server's mock serves too. Nil for
    /// a feed of another shape, whose answer then names no page the app will show.
    public static func repository(of feed: URL) -> (owner: String, repo: String)? {
        let parts = feed.pathComponents
        guard let index = parts.firstIndex(of: "repos"), index + 3 < parts.count, parts[index + 3] == "releases"
        else { return nil }
        let owner = parts[index + 1]
        let repo = parts[index + 2]
        guard ![owner, repo].contains(where: { [".", ".."].contains($0) || $0.isEmpty }) else { return nil }
        return (owner, repo)
    }

    /// Whether `page` (the answer's `html_url`) is one of the feed's repository's release pages,
    /// `https://github.com/<owner>/<repo>/releases/…`. The page becomes the QR code and the Send to
    /// Phone link, so a feed that names any other address, another repository's included, is not
    /// believed. Owner and repository match without regard to case, as GitHub's do; dot segments,
    /// percent escapes, a port, credentials, a query and a fragment are refused.
    public static func isReleasePage(_ page: String, feed: URL) -> Bool {
        guard page.count <= maxPageLength, let (owner, repo) = repository(of: feed),
            let components = URLComponents(string: page), components.scheme == "https",
            components.host?.lowercased() == "github.com", components.port == nil, components.user == nil,
            components.password == nil, components.query == nil, components.fragment == nil
        else { return false }
        let path = components.percentEncodedPath
        guard !path.contains("%"), !path.contains("\\") else { return false }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 5, parts[0].isEmpty, parts[1].lowercased() == owner.lowercased(),
            parts[2].lowercased() == repo.lowercased(), parts[3] == "releases",
            !parts.dropFirst(4).contains(where: { $0 == "." || $0 == ".." })
        else { return false }
        return true
    }

    // MARK: When

    /// Whether to ask now. Check Now (`manual`) skips the 5 minute floor but never a retry time
    /// GitHub gave. A last request in the future (the clock went back) does not block.
    public static func isDue(_ state: UpdateState, now: Date, manual: Bool = false) -> Bool {
        if let retry = state.retryAfter, now < retry { return false }
        if manual { return true }
        guard let last = state.lastRequest, last <= now else { return true }
        return now.timeIntervalSince(last) >= floor
    }

    /// The request for `feed`: GitHub's headers and the stored ETag; no cookies.
    public static func request(for feed: URL, state: UpdateState) -> URLRequest {
        var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 20)
        request.httpShouldHandleCookies = false
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue(apiVersion, forHTTPHeaderField: "X-GitHub-Api-Version")
        if let etag = state.etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        return request
    }

    /// The state once a request goes out.
    public static func requested(_ state: UpdateState, at now: Date) -> UpdateState {
        var state = state
        state.lastRequest = now
        return state
    }

    // MARK: The answer

    /// The state after the answer of `feed`. `headers` may come in any case. A 200 counts only
    /// with a tag of at most `maxTagLength` characters and a page of the feed's repository
    /// (`isReleasePage`); an ETag or publication time over its cap is not kept.
    public static func answered(
        _ state: UpdateState, status: Int, headers: [String: String], body: Data, at now: Date, feed: URL
    ) -> UpdateState {
        var state = state
        let headers = Dictionary(headers.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { a, _ in a })
        switch status {
        case 200:
            guard let release = try? JSONDecoder().decode(GitHubRelease.self, from: body),
                release.tagName.count <= maxTagLength, isReleasePage(release.htmlURL, feed: feed)
            else {
                state.failed = true
                return state
            }
            state.failed = false
            state.lastAnswer = now
            // `releases/latest` never names a draft or a prerelease; another feed might.
            guard release.draft != true, release.prerelease != true else { return state }
            let published = release.publishedAt.flatMap { $0.count <= maxPublishedLength ? $0 : nil }
            state.latest = LatestRelease(tag: release.tagName, page: release.htmlURL, published: published)
            state.etag = headers["etag"].flatMap { $0.count <= maxETagLength ? $0 : nil }
        case 304:
            state.failed = false
            state.lastAnswer = now
        case 403, 429:
            state.failed = true
            state.retryAfter = retryTime(headers: headers, now: now)
        default:
            // 404: the repository is private, or has no release yet. Nothing changes, nothing shows.
            state.failed = true
        }
        return state
    }

    /// The stored state as the app may use it: a release whose tag or page `answered` would not
    /// have kept (another feed's, or one written into the suite by hand) is dropped, and so is an
    /// ETag over its cap. With no feed nothing stored is shown.
    public static func sanitized(_ state: UpdateState, feed: URL?) -> UpdateState {
        var state = state
        if let latest = state.latest,
            feed.map({ latest.tag.count <= maxTagLength && isReleasePage(latest.page, feed: $0) }) != true
        {
            state.latest = nil
        }
        if let published = state.latest?.published, published.count > maxPublishedLength {
            state.latest?.published = nil
        }
        if let etag = state.etag, etag.count > maxETagLength { state.etag = nil }
        return state
    }

    /// The state after a request that got no answer at all.
    public static func unanswered(_ state: UpdateState) -> UpdateState {
        var state = state
        state.failed = true
        return state
    }

    /// The later of the primary limit's reset (when `x-ratelimit-remaining` is 0) and a secondary
    /// limit's `retry-after`; an hour when GitHub names neither; never more than a day away.
    static func retryTime(headers: [String: String], now: Date) -> Date {
        var times: [Date] = []
        if headers["x-ratelimit-remaining"]?.trimmingCharacters(in: .whitespaces) == "0",
            let reset = headers["x-ratelimit-reset"].flatMap({ Double($0.trimmingCharacters(in: .whitespaces)) })
        {
            times.append(Date(timeIntervalSince1970: reset))
        }
        if let seconds = headers["retry-after"].flatMap({ Double($0.trimmingCharacters(in: .whitespaces)) }) {
            times.append(now.addingTimeInterval(seconds))
        }
        let wanted = times.max() ?? now.addingTimeInterval(fallbackWait)
        return min(wanted, now.addingTimeInterval(longestWait))
    }

    /// The fields of GitHub's release object the app reads.
    private struct GitHubRelease: Decodable {
        let tagName: String
        let htmlURL: String
        let publishedAt: String?
        let draft: Bool?
        let prerelease: Bool?

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case htmlURL = "html_url"
            case publishedAt = "published_at"
            case draft, prerelease
        }
    }

    // MARK: What shows

    /// The newer release, unless the user skipped it (or a newer one): what About's Update
    /// Available row and the notice are about. Nil when either version does not parse.
    public static func available(_ state: UpdateState, running: String) -> LatestRelease? {
        guard let latest = state.latest, let version = latest.version, let current = ReleaseVersion(running),
            version > current
        else { return nil }
        if let skipped = state.skipped.flatMap(ReleaseVersion.init), skipped >= version { return nil }
        return latest
    }

    /// The release to show a notice for now: an available one that has not shown today. A newer
    /// version than the one shown last shows at once, even on a day something already showed.
    public static func notice(_ state: UpdateState, running: String, today: String) -> LatestRelease? {
        guard let latest = available(state, running: running) else { return nil }
        if let shown = state.noticeShown, ReleaseVersion(shown.version) == latest.version, shown.day == today {
            return nil
        }
        return latest
    }

    /// The state once the notice for `release` showed on `today`.
    public static func shown(_ state: UpdateState, release: LatestRelease, today: String) -> UpdateState {
        var state = state
        state.noticeShown = ShownNotice(version: release.version?.description ?? release.tag, day: today)
        return state
    }

    /// Skip This Version: `release` shows no more; a newer one does.
    public static func skipping(_ state: UpdateState, release: LatestRelease) -> UpdateState {
        var state = state
        state.skipped = release.version?.description ?? release.tag
        return state
    }

    /// Once the running version reaches what was shown or skipped, those are forgotten, so the
    /// next release starts clean.
    public static func reconciled(_ state: UpdateState, running: String) -> UpdateState {
        guard let current = ReleaseVersion(running) else { return state }
        var state = state
        if let shown = state.noticeShown.flatMap({ ReleaseVersion($0.version) }), shown <= current {
            state.noticeShown = nil
        }
        if let skipped = state.skipped.flatMap(ReleaseVersion.init), skipped <= current { state.skipped = nil }
        return state
    }

    /// Latest Version's value. A newer version known from an earlier answer still shows when the
    /// last request failed.
    public static func status(_ state: UpdateState, running: String) -> LatestStatus {
        if let latest = state.latest?.version, let current = ReleaseVersion(running), latest > current {
            return .newer(latest.description)
        }
        if state.failed { return .couldNotCheck }
        return state.lastAnswer == nil ? .notChecked : .upToDate
    }

    /// The local calendar day of `date`, such as `2026-11-15`: "once a day" means once per date on
    /// the TV's calendar, not per 24 hours, so a TV used at 20:00 every evening sees it each day.
    public static func day(of date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
