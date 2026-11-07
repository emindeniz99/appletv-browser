//
//  SiteBlocking.swift
//  BrowserCore
//
//  Per-site switches ("Blocking on This Site", cookie banners, tracking parameters): the sites
//  the user turned a feature off for, and the blocked-load counter in the status capsule.
//

import Foundation

/// What a per-site list is for, and its share of the defaults budget.
public protocol SiteListKind {
    static var share: DefaultsBudget.Share { get }
}

/// Sites the user switched a feature off for, newest first, kept to their share of the defaults
/// budget. A site is the address bar's host without "www."; switching it off also covers its
/// subdomains (off for example.com is off for news.example.com), as a person means "this site".
public struct SiteList<Kind: SiteListKind>: Codable, Equatable, Sendable {
    public private(set) var hosts: [String]

    public init(hosts: [String] = []) {
        self.hosts = DefaultsBudget.trimmed(hosts.map { $0.lowercased() }, to: Kind.share)
    }

    /// The site of a page: its host without "www.", lowercased. Nil for a page with no host.
    public static func site(of url: URL?) -> String? {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            url.host?.isEmpty == false
        else { return nil }
        return URLResolver.displayHost(url).lowercased()
    }

    /// Whether the feature is off for the page at `url`.
    public func isOff(for url: URL?) -> Bool {
        guard let site = Self.site(of: url) else { return false }
        return hosts.contains { site == $0 || site.hasSuffix("." + $0) }
    }

    /// Switches the feature off (`off`) or back on for the site of `url`. Switching it back on for
    /// a subdomain of a site that is off switches the whole site back on, so the switch the user
    /// sees always changes. Past the budget the site switched off longest ago goes.
    public mutating func set(_ off: Bool, for url: URL?) {
        guard let site = Self.site(of: url) else { return }
        hosts.removeAll { site == $0 || site.hasSuffix("." + $0) }
        if off { hosts.insert(site, at: 0) }
        hosts = DefaultsBudget.trimmed(hosts, to: Kind.share)
    }
}

/// "Blocking on This Site": the sites with ad blocking off.
public enum BlockingOff: SiteListKind {
    public static let share = DefaultsBudget.blockingOffSites
}

public typealias BlockingOffSites = SiteList<BlockingOff>

/// The sites whose cookie banners are left alone ("Answer Cookie Banners" off for the site).
public enum CookieBannersOff: SiteListKind {
    public static let share = DefaultsBudget.cookieBannerOffSites
}

public typealias CookieBannerOffSites = SiteList<CookieBannersOff>

/// The sites whose addresses keep their tracking parameters (`TrackingParameters`).
public enum TrackingParametersKept: SiteListKind {
    public static let share = DefaultsBudget.trackingParameterSites
}

public typealias TrackingParameterSites = SiteList<TrackingParametersKept>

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
