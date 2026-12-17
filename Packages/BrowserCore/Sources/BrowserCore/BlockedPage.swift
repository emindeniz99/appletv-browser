//
//  BlockedPage.swift
//  BrowserCore
//
//  A page whose main document a block list stopped (C25; docs/engine.md, A blocked page). WebKit
//  fails such a load with its error 104 and, before that, tells the browser which compiled list
//  blocked the address (the private `contentRuleListWithIdentifier:performedAction:forURL:`, the
//  blocked counter's call). A compiled list is a group of lists (`BlocklistGrouping`), so WebKit
//  names the group, never the list inside it: a group of one blocking list names that list, a
//  group of several names them all. My Filters' group is the owner's own rules, and the line that
//  blocked is found by converting each line alone (`MyFiltersCheck.blockingRule`, in
//  BrowserBlocking) and asking `ContentRuleMatch` whether it blocks the address.
//

import Foundation

/// What stopped a page's main document, for the blocked page's screen.
public struct PageBlocker: Equatable, Sendable {
    /// A compiled group that blocked the address.
    public struct Group: Equatable, Sendable {
        /// The group's name ("ads", "badware", "mine" for My Filters, "custom").
        public var name: String
        /// The titles of its lists that block, in the group's order: the exception-only lists
        /// (uBlock Unbreak) are in every group and block nothing, so they are left out. Empty for
        /// My Filters.
        public var lists: [String]

        public init(name: String, lists: [String]) {
            self.name = name
            self.lists = lists
        }

        public var isMyFilters: Bool { name == MyFilters.groupName }
    }

    /// The groups WebKit reported, in its order, each once.
    public var groups: [Group]
    /// The extensions whose network rules blocked it, by name. Their own switches decide them,
    /// not the site's blocking.
    public var extensions: [String]
    /// The line of My Filters that blocks the address, as written, when My Filters blocked it and
    /// the line was found.
    public var myFiltersRule: String?

    public init(groups: [Group] = [], extensions: [String] = [], myFiltersRule: String? = nil) {
        self.groups = groups
        self.extensions = extensions
        self.myFiltersRule = myFiltersRule
    }

    /// Nothing named it: WebKit's report did not come, or named no list of ours.
    public var isUnknown: Bool { groups.isEmpty && extensions.isEmpty }

    /// Whether My Filters blocked it.
    public var byMyFilters: Bool { groups.contains(where: \.isMyFilters) }

    /// Whether a list of malware, phishing or scam sites blocked it: the group the malware lists
    /// join (`BlocklistGrouping.group(for: .malware)`), or one it continues in. The screen then
    /// says in a plain line why such a site is blocked before it names the lists.
    public var isUnsafeSite: Bool {
        let badware = BlocklistGrouping.group(for: .malware)
        return groups.contains { $0.name == badware || $0.name.hasPrefix(badware + "-") }
    }

    /// Whether Allow This Website would let it load: the site's blocking switch takes every block
    /// list and My Filters off the site, and an unknown block was most likely ours. An extension's
    /// rules follow the extension's switch, so a page only an extension blocked is not offered it.
    public var canAllow: Bool { !groups.isEmpty || extensions.isEmpty }

    /// A compiled list attached now: WebKit's identifier, its group and the lists it was made from.
    public struct Compiled: Equatable, Sendable {
        public var identifier: String
        public var group: String
        public var listIDs: [String]

        public init(identifier: String, group: String, listIDs: [String]) {
            self.identifier = identifier
            self.group = group
            self.listIDs = listIDs
        }
    }

    /// What WebKit's reports name. `reported` are the identifiers WebKit gave for the address, in
    /// its order; `compiled` the block lists attached; `lists` every list the profile knows (the
    /// catalogs and the lists added by address), for their titles and which hold only exceptions;
    /// `extensionName` names an extension's compiled list, or nil when it is not one.
    public static func named(
        reported: [String], compiled: [Compiled], lists: [Blocklist], extensionName: (String) -> String? = { _ in nil }
    ) -> PageBlocker {
        var result = PageBlocker()
        for identifier in reported {
            if let name = extensionName(identifier) {
                if !result.extensions.contains(name) { result.extensions.append(name) }
                continue
            }
            // A list a previous run compiled is still named by its group (`RuleListIdentifier`).
            let entry = compiled.first { $0.identifier == identifier }
            guard let groupName = entry?.group ?? RuleListIdentifier.group(of: identifier) else { continue }
            guard !result.groups.contains(where: { $0.name == groupName }) else { continue }
            let titles = (entry?.listIDs ?? []).compactMap { id -> String? in
                guard let list = lists.first(where: { $0.id == id }) else { return nil }
                return list.isExceptionList ? nil : list.title
            }
            result.groups.append(Group(name: groupName, lists: groupName == MyFilters.groupName ? [] : titles))
        }
        return result
    }
}

/// The compiled lists WebKit said blocked each recent load, so the main document's failure,
/// which comes after the report, can say which list stopped it. Only the last few loads are kept;
/// nothing is written.
public struct BlockReports: Sendable {
    private var entries: [(url: String, lists: [String])] = []
    /// A page blocks many loads; the main document's report is among the last few before its
    /// failure.
    public static let kept = 16

    public init() {}

    public mutating func record(url: URL, list: String) {
        let key = Self.key(url)
        if let index = entries.lastIndex(where: { $0.url == key }) {
            if !entries[index].lists.contains(list) { entries[index].lists.append(list) }
            return
        }
        entries.append((key, [list]))
        if entries.count > Self.kept { entries.removeFirst(entries.count - Self.kept) }
    }

    /// The identifiers that reported `url`, in WebKit's order; empty when none did.
    public func lists(for url: URL?) -> [String] {
        guard let url else { return [] }
        let key = Self.key(url)
        return entries.last(where: { $0.url == key })?.lists ?? []
    }

    public mutating func reset() { entries = [] }

    /// The address without its fragment, which never reaches a request.
    private static func key(_ url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url.absoluteString
        }
        components.fragment = nil
        return components.string ?? url.absoluteString
    }
}

/// Whether WebKit content rules block a main-document load, read from their JSON the way WebKit
/// runs them: in order, each `ignore-previous-rules` that applies undoing every block before it.
/// Used to find which of a few rules (My Filters' lines) stopped a page, not to block anything.
/// A trigger with a field this does not know is taken not to apply, so a rule is named only when
/// it surely blocks.
public enum ContentRuleMatch {
    public static func blocksMainDocument(json: String, url: URL) -> Bool {
        guard let rules = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]] else {
            return false
        }
        var blocked = false
        for rule in rules {
            guard let trigger = rule["trigger"] as? [String: Any],
                let type = (rule["action"] as? [String: Any])?["type"] as? String,
                type == "block" || type == "ignore-previous-rules",
                appliesToMainDocument(trigger, url: url)
            else { continue }
            blocked = type == "block"
        }
        return blocked
    }

    static let knownFields: Set<String> = [
        "url-filter", "url-filter-is-case-sensitive", "if-domain", "unless-domain", "resource-type", "load-type",
        "if-top-url", "unless-top-url", "top-url-filter-is-case-sensitive", "if-frame-url", "unless-frame-url",
        "frame-url-filter-is-case-sensitive", "load-context", "request-method",
    ]

    /// A main-frame load: its own address is the top URL and the frame's, it is first-party, its
    /// resource type is `document`, its context the top frame and its method GET.
    static func appliesToMainDocument(_ trigger: [String: Any], url: URL) -> Bool {
        guard Set(trigger.keys).isSubset(of: knownFields), let filter = trigger["url-filter"] as? String else {
            return false
        }
        let address = url.absoluteString
        let host = (url.host() ?? "").lowercased()
        guard matches(filter, address, caseSensitive: trigger["url-filter-is-case-sensitive"] as? Bool ?? false) else {
            return false
        }
        if let types = trigger["resource-type"] as? [String], !types.contains("document") { return false }
        if let loads = trigger["load-type"] as? [String], !loads.contains("first-party") { return false }
        if let contexts = trigger["load-context"] as? [String], !contexts.contains("top-frame") { return false }
        if let method = trigger["request-method"] as? String, method.lowercased() != "get" { return false }
        if let domains = trigger["if-domain"] as? [String], !domains.contains(where: { domain($0, matches: host) }) {
            return false
        }
        if let domains = trigger["unless-domain"] as? [String], domains.contains(where: { domain($0, matches: host) }) {
            return false
        }
        let topCase = trigger["top-url-filter-is-case-sensitive"] as? Bool ?? false
        let frameCase = trigger["frame-url-filter-is-case-sensitive"] as? Bool ?? false
        for (key, wanted, caseSensitive) in [
            ("if-top-url", true, topCase), ("unless-top-url", false, topCase), ("if-frame-url", true, frameCase),
            ("unless-frame-url", false, frameCase),
        ] {
            guard let patterns = trigger[key] as? [String] else { continue }
            let any = patterns.contains { matches($0, address, caseSensitive: caseSensitive) }
            if any != wanted { return false }
        }
        return true
    }

    /// `*example.com` is the host and its subdomains, `example.com` the host alone.
    static func domain(_ entry: String, matches host: String) -> Bool {
        let entry = entry.lowercased()
        if entry.hasPrefix("*") {
            let base = String(entry.dropFirst())
            return host == base || host.hasSuffix("." + base)
        }
        return host == entry
    }

    static func matches(_ pattern: String, _ text: String, caseSensitive: Bool) -> Bool {
        guard
            let regex = try? NSRegularExpression(
                pattern: pattern, options: caseSensitive ? [] : [.caseInsensitive])
        else { return false }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}
