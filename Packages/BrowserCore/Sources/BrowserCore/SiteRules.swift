//
//  SiteRules.swift
//  BrowserCore
//
//  The rules a main-frame navigation passes before its page loads (docs/engine.md, Allowed
//  websites): whether a profile may open the site at all (Allowed Websites Only, C36:
//  `NavigationRules.admission`, asked by the tab before the load starts).
//

import Foundation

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
    /// The profile whose lock guards the list: the profile's own lock, else the owner's (the
    /// default profile's), else nil, when anyone may change it.
    public static func lockProfile(current: String, ownerID: String, hasLock: (String) -> Bool) -> String? {
        if hasLock(current) { return current }
        if current != ownerID, hasLock(ownerID) { return ownerID }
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
