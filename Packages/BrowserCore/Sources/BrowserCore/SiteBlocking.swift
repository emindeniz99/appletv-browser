//
//  SiteBlocking.swift
//  BrowserCore
//
//  "Blocking on This Site": the sites the user turned blocking off for, and the blocked-load
//  counter in the status capsule.
//

import Foundation

/// The sites with blocking off, newest first, kept to their share of the defaults budget.
/// A site is the address bar's host without "www."; turning it off also covers its subdomains
/// (off for example.com is off for news.example.com), as a person means "this site".
public struct BlockingOffSites: Codable, Equatable, Sendable {
    public private(set) var hosts: [String]

    public init(hosts: [String] = []) {
        self.hosts = DefaultsBudget.trimmed(hosts.map { $0.lowercased() }, to: DefaultsBudget.blockingOffSites)
    }

    /// The site of a page: its host without "www.", lowercased. Nil for a page with no host.
    public static func site(of url: URL?) -> String? {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            url.host?.isEmpty == false
        else { return nil }
        return URLResolver.displayHost(url).lowercased()
    }

    /// Whether blocking is off for the page at `url`.
    public func isOff(for url: URL?) -> Bool {
        guard let site = Self.site(of: url) else { return false }
        return hosts.contains { site == $0 || site.hasSuffix("." + $0) }
    }

    /// Turns blocking off (`off`) or back on for the site of `url`. Turning it back on for a
    /// subdomain of a site that is off turns the whole site back on, so the switch the user
    /// sees always changes. Past the budget the site turned off longest ago goes.
    public mutating func set(_ off: Bool, for url: URL?) {
        guard let site = Self.site(of: url) else { return }
        hosts.removeAll { site == $0 || site.hasSuffix("." + $0) }
        if off { hosts.insert(site, at: 0) }
        hosts = DefaultsBudget.trimmed(hosts, to: DefaultsBudget.blockingOffSites)
    }
}

/// Counts blocked loads for one page. WebKit reports a blocked load once for every compiled list
/// that blocked it, and the same tracker is often in two lists (EasyPrivacy and Peter Lowe), so
/// a report for the URL just counted, from a list that has not reported it yet, is the same load.
/// A second report from the same list is a new load of the same URL, and counts.
public struct BlockedLoadCounter: Equatable, Sendable {
    public private(set) var count = 0
    private var lastURL: String?
    private var listsForLastURL: Set<String> = []

    public init() {}

    public mutating func record(url: String, list: String) {
        if url == lastURL, !listsForLastURL.contains(list) {
            listsForLastURL.insert(list)
            return
        }
        lastURL = url
        listsForLastURL = [list]
        count += 1
    }

    public mutating func reset() {
        self = BlockedLoadCounter()
    }
}
