//
//  SiteRules.swift
//  BrowserCore
//
//  The rules a main-frame navigation passes before its page loads (docs/engine.md, Allowed
//  websites and Third-party requests): whether a profile may open the site at all (Allowed
//  Websites Only, C36: `NavigationRules.admission`, asked by the tab before the load starts) and
//  which rule lists the page then runs with (Third-Party Requests, C26: `ThirdPartyRules
//  .pageLists`, asked by the web view for the same navigation).
//
//  Third-Party Requests is a WebKit content rule list per choice (`ThirdPartyRules`): a few rules
//  that compile in milliseconds, apart from the block lists, so a change never recompiles those.
//  The list is named after a digest of its JSON, never after a site.
//

import Foundation

// MARK: - Third-party requests (C26)

/// This Site > Third-Party Requests: what a site's pages may load from other sites. Nil (Default)
/// allows them, as every site did before.
public enum ThirdPartyMode: String, Codable, CaseIterable, Sendable {
    /// Loads from other sites are blocked, except the hosts the site's list allows.
    case block
    /// The same, and a player's media and stream files load from any host (the video sites preset).
    case video
}

/// What a page's third-party list is made from.
public struct ThirdPartyPolicy: Equatable, Hashable, Sendable {
    public var mode: ThirdPartyMode
    /// Sites the page may load from (registrable domains or hosts), sorted.
    public var allowedHosts: [String]

    public init(mode: ThirdPartyMode, allowedHosts: [String] = []) {
        self.mode = mode
        self.allowedHosts = Array(Set(allowedHosts.compactMap(ThirdPartyRules.host(from:)))).sorted()
    }
}

/// The JSON of a third-party list and its name. WebKit judges "third-party" by the page's
/// registrable domain, so news.example.com loading from cdn.example.com is first-party.
public enum ThirdPartyRules {
    public static let identifierPrefix = "wb-thirdparty-"

    /// Every resource type WebKit knows but `popup`: a link that opens a new tab is the user's,
    /// and a frame (`document` for a subframe) is blocked like a script. A top-level document is
    /// never third-party.
    public static let blockedTypes = [
        "document", "image", "style-sheet", "script", "font", "raw", "svg-document", "media", "ping", "fetch",
        "websocket", "other",
    ]

    /// What ends a host in an address: its port, if it has one, and the path's slash, which WebKit
    /// always writes. Not a bare `[/:]`: WebKit matches the address with its user name and
    /// password, and in `http://allowed.example:x@tracker.example/` the first colon belongs to a
    /// user name (docs/bugs/2026-12-22-third-party-block-passed-by-address-with-password.md).
    public static let hostEnd = "(:[0-9]+)?/"

    /// Media and stream files that the video sites preset lets through from any host, by their
    /// ending in the address's path. Never the host or the query: a tracker that is told the
    /// film's address (`/hit?u=…/film.mp4`) is not a stream. The ending may stand inside the path
    /// (`/film.mp4/init-1`), as packagers write it. WebKit's regular expressions have no
    /// alternation, so each is a rule.
    public static let videoFilePatterns = [
        "\\.m3u8", "\\.mpd", "\\.m4s", "\\.ts$", "\\.ts\\?", "\\.mp4", "\\.m4v", "\\.m4a", "\\.webm", "\\.vtt",
        "\\.aac",
    ].map { "^[a-z]+://[^/]+/[^?#]*" + $0 }

    /// The list for `policy`: block every third-party load, then let through each allowed host
    /// (its own requests and everything a frame of it loads), then, for video sites, media
    /// elements and stream files.
    public static func json(for policy: ThirdPartyPolicy) -> String {
        var rules: [[String: Any]] = [
            [
                "trigger": ["url-filter": ".*", "load-type": ["third-party"], "resource-type": blockedTypes],
                "action": ["type": "block"],
            ]
        ]
        let ignore = ["type": "ignore-previous-rules"]
        for host in policy.allowedHosts {
            let pattern = hostPattern(host)
            rules.append(["trigger": ["url-filter": pattern], "action": ignore])
            rules.append(["trigger": ["url-filter": ".*", "if-frame-url": [pattern]], "action": ignore])
        }
        if policy.mode == .video {
            rules.append(["trigger": ["url-filter": ".*", "resource-type": ["media"]], "action": ignore])
            for pattern in videoFilePatterns {
                rules.append(["trigger": ["url-filter": pattern], "action": ignore])
            }
        }
        let data = (try? JSONSerialization.data(withJSONObject: rules, options: [.sortedKeys])) ?? Data("[]".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    /// `wb-thirdparty-<first 8 bytes of the JSON's SHA-256>`: the same choices on two sites share
    /// one list, and the name says nothing about either.
    public static func identifier(for policy: ThirdPartyPolicy) -> String {
        identifierPrefix + String(RuleListIdentifier.sha256(Data(json(for: policy).utf8)).prefix(16))
    }

    /// A regular expression for addresses on `host` or a subdomain of it, any scheme and port.
    public static func hostPattern(_ host: String) -> String {
        "^[a-z]+://([^/:]+\\.)?" + host.replacingOccurrences(of: ".", with: "\\.") + hostEnd
    }

    /// A host the user typed or the browser found ("https://cdn.example.net/x", "WWW.Example.com"),
    /// lowercased, without "www."; nil for anything that is not a plain host name or IPv4
    /// address (an IPv6 address, spaces, a regular expression's characters).
    public static func host(from text: String) -> String? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let range = text.range(of: "://") { text = String(text[range.upperBound...]) }
        if let end = text.firstIndex(where: { "/?#".contains($0) }) { text = String(text[..<end]) }
        if let at = text.lastIndex(of: "@") { text = String(text[text.index(after: at)...]) }
        if let colon = text.firstIndex(of: ":") { text = String(text[..<colon]) }
        while text.hasSuffix(".") { text.removeLast() }
        if text.hasPrefix("www.") { text.removeFirst(4) }
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789.-")
        guard !text.isEmpty, text.allSatisfy(allowed.contains), !text.hasPrefix("."), !text.contains("..")
        else { return nil }
        return text
    }

    /// Which rule lists apply to a page whose navigation is deciding now (WebKit's per-page
    /// enabled lists: a default and the lists that do the opposite). The block lists and My
    /// Filters follow `blocking`; extensions' lists always apply; of the third-party lists, only
    /// the page's own does.
    public static func pageLists(
        blocking: Bool, thirdParty own: String?, thirdPartyLists: [String], extensionLists: [String]
    ) -> (enabled: Bool, exceptions: Set<String>) {
        if blocking {
            return (true, Set(thirdPartyLists.filter { $0 != own }))
        }
        return (false, Set(extensionLists + (own.map { [$0] } ?? [])))
    }
}

/// The video sites preset's hosts: what a page's player loaded or tried to load from other
/// sites, read when the preset is chosen over the page.
public enum VideoHostInference {
    /// The registrable domains of `streams` (each stream's host and the frame that loaded it),
    /// of `frames` (a page's large frames: the player is usually one) and of `blocked` loads that
    /// look like stream files, leaving out the page's own site. Sorted.
    public static func hosts(page: URL, streams: [CapturedStream], frames: [URL], blocked: [URL]) -> [String] {
        guard let pageHost = page.host() else { return [] }
        let own = MediaRequest.site(of: pageHost)
        var hosts: Set<String> = []
        func add(_ host: String?) {
            guard let host, !host.isEmpty else { return }
            let site = MediaRequest.site(of: host)
            if site != own, ThirdPartyRules.host(from: site) != nil { hosts.insert(site) }
        }
        for stream in streams {
            add(stream.url.host())
            add(stream.frameHost)
        }
        for frame in frames { add(frame.host()) }
        for url in blocked where StreamCapture.requestKind(url) != nil { add(url.host()) }
        return hosts.sorted()
    }
}

// MARK: - Allowed websites only (C36)

/// A profile's Allowed Websites: the sites its tabs may open while Allowed Websites Only is on.
/// An entry covers its subdomains ("example.com" opens news.example.com); a scheme or a port
/// typed with it is kept ("https://example.com" does not open http://example.com).
public struct AllowedSites: Equatable, Sendable {
    public struct Entry: Equatable, Hashable, Sendable {
        /// "http" or "https", or nil for both.
        public var scheme: String?
        public var host: String
        public var port: Int?

        /// What the user typed, as the list shows it back: "example.com", "https://example.com:8443".
        public var text: String {
            (scheme.map { $0 + "://" } ?? "") + host + (port.map { ":\($0)" } ?? "")
        }
    }

    public private(set) var entries: [Entry]

    /// Parses each line; the ones that are not a site are left out (`entry(from:)`).
    public init(_ lines: [String]) {
        var seen: Set<Entry> = []
        entries = lines.compactMap(Self.entry(from:)).filter { seen.insert($0).inserted }
    }

    /// The list typed as one line: sites separated by commas, spaces or new lines.
    public init(text: String) {
        self.init(text.components(separatedBy: CharacterSet(charactersIn: ", \n\t;")).filter { !$0.isEmpty })
    }

    public var lines: [String] { entries.map(\.text) }

    /// An entry from what was typed: a host, an address or a host with a port. Nil for an empty
    /// line, a scheme other than http and https, or a host with characters a host cannot have.
    public static func entry(from text: String) -> Entry? {
        var rest = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var scheme: String?
        if let range = rest.range(of: "://") {
            scheme = String(rest[..<range.lowerBound])
            guard scheme == "http" || scheme == "https" else { return nil }
            rest = String(rest[range.upperBound...])
        }
        if let end = rest.firstIndex(where: { "/?#".contains($0) }) { rest = String(rest[..<end]) }
        var port: Int?
        if let colon = rest.lastIndex(of: ":"), !rest.contains("[") {
            guard let number = Int(rest[rest.index(after: colon)...]), (1...65535).contains(number) else {
                return nil
            }
            port = number
            rest = String(rest[..<colon])
        }
        guard let host = normalizedHost(rest) else { return nil }
        return Entry(scheme: scheme, host: host, port: port)
    }

    /// Whether a page at `url` may open. Only web addresses are judged; the caller decides the rest.
    public func admits(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = url.host().flatMap(Self.normalizedHost)
        else { return false }
        let port = url.port ?? (scheme == "https" ? 443 : 80)
        return entries.contains { entry in
            (entry.scheme == nil || entry.scheme == scheme) && (entry.port == nil || entry.port == port)
                && (host == entry.host || host.hasSuffix("." + entry.host))
        }
    }

    /// Lowercased, without "www." and a final dot, and in the form `URL` gives a host (Punycode
    /// for a name typed in Unicode), so a typed entry and an address compare alike.
    static func normalizedHost(_ text: String) -> String? {
        var host = text.lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        guard !host.isEmpty, !host.contains(" "), !host.contains("@"),
            let parsed = URL(string: "http://" + host)?.host(percentEncoded: false)
        else { return nil }
        host = parsed.lowercased()
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host.isEmpty ? nil : host
    }
}

/// Who may change Allowed Websites while it is on (docs/design/profiles.md, Allowed websites).
public enum AllowedSitesGate {
    /// The profile whose lock guards the list: the owner's (the default profile's) whenever it
    /// has one, so a child who knows their own profile's PIN cannot take the fence down; the
    /// profile's own lock only while the owner has none; else nil, when anyone may change it.
    public static func lockProfile(current: String, ownerID: String, hasLock: (String) -> Bool) -> String? {
        if hasLock(ownerID) { return ownerID }
        if hasLock(current) { return current }
        return nil
    }

    /// Whether a change needs that lock: turning the setting off or changing the list while it
    /// is on. Turning it on, or editing the list while it is off, restricts nothing that is in
    /// force, so no lock is asked.
    public static func needsLock(isOn: Bool, turningOff: Bool, changingList: Bool) -> Bool {
        isOn && (turningOff || changingList)
    }
}

/// Whether a main-frame navigation may open its page under the profile's Allowed Websites Only.
public struct NavigationRules: Sendable {
    /// The profile's list while Allowed Websites Only is on; nil while it is off.
    public var allowed: AllowedSites?

    public init(allowed: AllowedSites?) {
        self.allowed = allowed
    }

    public enum Admission: Equatable, Sendable {
        case allowed
        /// Allowed Websites Only refuses the page: the error screen names the host.
        case notAllowed(host: String)
    }

    /// A main-frame load of `url`. Web addresses outside the list are refused, and so are data:
    /// and file: pages.
    public func admission(of url: URL?) -> Admission {
        guard let allowed, let url, let scheme = url.scheme?.lowercased() else { return .allowed }
        switch scheme {
        case "http", "https":
            return allowed.admits(url) ? .allowed : .notAllowed(host: url.host() ?? "")
        case "data", "file":
            // A page made of its own address carries no site to check against the list.
            return .notAllowed(host: "")
        default:
            // about:blank, blob: and other apps' schemes (`AppLinks`) open no website.
            return .allowed
        }
    }

    /// Whether search by `engine` stays on: only when its results' host is on the list.
    public func allowsSearch(with searchURL: URL) -> Bool {
        guard let allowed else { return true }
        return allowed.admits(searchURL)
    }
}

/// What a page's third-party list blocked, for This Site's host list: each site and how many of
/// its loads, and the last addresses (the video preset reads stream files among them). Memory
/// only, and emptied at each new page.
public struct ThirdPartyBlockedLoads: Equatable, Sendable {
    public static let keptAddresses = 50
    public private(set) var counts: [String: Int] = [:]
    public private(set) var addresses: [URL] = []

    public init() {}

    public mutating func record(_ url: URL) {
        guard let host = url.host(), !host.isEmpty else { return }
        counts[MediaRequest.site(of: host), default: 0] += 1
        addresses.append(url)
        if addresses.count > Self.keptAddresses { addresses.removeFirst(addresses.count - Self.keptAddresses) }
    }

    /// The sites, most blocked first, then by name.
    public var sites: [String] {
        counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
    }
}
