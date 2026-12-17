//
//  BlocklistCatalog.swift
//  BrowserCore
//
//  The filter lists the browser can block with. Two public catalogs name them: uBlock Origin's
//  `assets.json` and AdGuard's Safari `filters.json`. The owner's defaults (uBlock filters,
//  EasyList, EasyPrivacy, Peter Lowe and AdGuard Turkish) come first, with fixed addresses, so
//  they exist even when neither catalog can be read. A list both catalogs name appears once.
//

import Foundation

/// What a list blocks, for the Settings sections. `custom` is a list the owner added by its
/// address (`CustomBlocklists`), whatever it blocks.
public enum BlocklistKind: String, Codable, CaseIterable, Sendable {
    case ads, privacy, malware, annoyances, social, regional, other, custom
}

public struct Blocklist: Codable, Equatable, Hashable, Sendable, Identifiable {
    /// uBlock Origin's key for its lists ("ublock-filters", "easylist"), `adguard-<id>` for
    /// AdGuard's.
    public var id: String
    public var title: String
    public var url: URL
    public var kind: BlocklistKind
    /// The compiled content rule list it joins (`BlocklistGrouping`).
    public var group: String
    /// Only exceptions, which fix what other lists break (uBlock's "Unbreak"). WebKit applies
    /// a list's exceptions only to the rules in the same compiled list, so it joins every group.
    public var isExceptionList: Bool
    /// On until the user turns it off.
    public var isDefault: Bool
    /// Its publisher vouches for it, so its `trusted-` scriptlets run: uBlock Origin's own
    /// lists, as uBlock Origin trusts them, and AdGuard's lists of "full" trust. Those scriptlets
    /// can write any value into a page (an element, a response body), so another list's are
    /// dropped (`ScriptletTrust`).
    public var isTrusted: Bool
    /// How often the catalog says to refresh it; the list's own `! Expires:` line wins.
    public var updateInterval: TimeInterval?
    public var homepage: URL?
    public var languages: [String]

    public init(
        id: String, title: String, url: URL, kind: BlocklistKind, group: String? = nil, isExceptionList: Bool = false,
        isDefault: Bool = false, isTrusted: Bool = false, updateInterval: TimeInterval? = nil, homepage: URL? = nil,
        languages: [String] = []
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.kind = kind
        self.group = group ?? BlocklistGrouping.group(for: kind)
        self.isExceptionList = isExceptionList
        self.isDefault = isDefault
        self.isTrusted = isTrusted
        self.updateInterval = updateInterval
        self.homepage = homepage
        self.languages = languages
    }
}

public enum BlocklistCatalog {
    public static let uBlockCatalogURL = URL(
        string: "https://raw.githubusercontent.com/gorhill/uBlock/master/assets/assets.json")!
    public static let adGuardCatalogURL = URL(string: "https://filters.adtidy.org/extension/safari/filters.json")!

    /// The lists on by default (owner, 2026-11-07), with the addresses chosen for them. uBlock's
    /// catalog points EasyList and EasyPrivacy at its own mirror and Peter Lowe at a hosts file;
    /// these are the publishers' own Adblock Plus versions. AdGuard's DNS filter and Mobile Ads
    /// filter joined them the same day: the hosts they list (OEM telemetry, app ad networks)
    /// are what the browser lists miss and AdGuard's DNS protection blocks on an iPhone. AdGuard
    /// Base, Tracking Protection and Social Media followed, to come close to AdGuard on the
    /// owner's iPhone, and the EasyList Cookie List, which hides cookie notices that offer no
    /// "reject" for autoconsent to press (NTV's "OKUDUM"); it only hides and blocks, it accepts
    /// nothing. AdGuard's Cookie Notices filter was not taken: 2,781 of its rules are scriptlets,
    /// most of them clicking banner buttons or writing consent cookies. malware-filter's URLhaus and
    /// phishing lists joined on 2026-12-17 behind Block Malware & Phishing Sites (`UnsafeSites`),
    /// under uBlock's ids for them but at the addresses of the builds with `||host^` rules: uBlock
    /// points at a 25 MB URLhaus build, past the 10 MB cap, and at a phishing build whose bare host
    /// names the converter reads as text matched anywhere in an address
    /// (docs/research/2026-12-17-malware-phishing-lists.md).
    public static let defaults: [Blocklist] = {
        func list(
            _ id: String, _ title: String, _ url: String, _ kind: BlocklistKind, group: String? = nil,
            exceptions: Bool = false, homepage: String
        ) -> Blocklist {
            Blocklist(
                id: id, title: title, url: URL(string: url)!, kind: kind, group: group, isExceptionList: exceptions,
                isDefault: true, isTrusted: id.hasPrefix("ublock-") || id.hasPrefix("adguard-"),
                updateInterval: UnsafeSites.listIDs.contains(id) ? UnsafeSites.refreshInterval : nil,
                homepage: URL(string: homepage))
        }
        let uAssets = "https://ublockorigin.github.io/uAssets/filters/"
        let uBlockHome = "https://github.com/uBlockOrigin/uAssets"
        return [
            list("ublock-filters", "uBlock filters – Ads", uAssets + "filters.txt", .ads, homepage: uBlockHome),
            list(
                "ublock-quick-fixes", "uBlock filters – Quick fixes", uAssets + "quick-fixes.txt", .ads,
                homepage: uBlockHome),
            list(
                "ublock-unbreak", "uBlock filters – Unbreak", uAssets + "unbreak.txt", .ads, exceptions: true,
                homepage: uBlockHome),
            list(
                "easylist", "EasyList", "https://easylist.to/easylist/easylist.txt", .ads,
                homepage: "https://easylist.to/"),
            list(
                "adguard-13", "AdGuard Turkish filter",
                "https://filters.adtidy.org/extension/safari/filters/13_optimized.txt", .regional,
                homepage: "https://adguard.com/kb/general/ad-filtering/adguard-filters/"),
            list(
                "easyprivacy", "EasyPrivacy", "https://easylist.to/easylist/easyprivacy.txt", .privacy,
                homepage: "https://easylist.to/"),
            list("ublock-privacy", "uBlock filters – Privacy", uAssets + "privacy.txt", .privacy, homepage: uBlockHome),
            list(
                "plowe-0", "Peter Lowe’s Ad and tracking server list",
                "https://pgl.yoyo.org/adservers/serverlist.php?hostformat=adblockplus&showintro=1&mimetype=plaintext",
                .privacy, homepage: "https://pgl.yoyo.org/adservers/"),
            list(
                "ublock-badware", "uBlock filters – Badware risks", uAssets + "badware.txt", .malware,
                homepage: uBlockHome),
            list(
                "urlhaus-1", "Online Malicious URL Blocklist",
                "https://malware-filter.gitlab.io/malware-filter/urlhaus-filter-agh-online.txt", .malware,
                homepage: "https://gitlab.com/malware-filter/urlhaus-filter"),
            list(
                "curben-phishing", "Phishing URL Blocklist",
                "https://malware-filter.gitlab.io/malware-filter/phishing-filter-ag.txt", .malware,
                homepage: "https://gitlab.com/malware-filter/phishing-filter"),
            list(
                "adguard-11", "AdGuard Mobile Ads filter",
                "https://filters.adtidy.org/extension/safari/filters/11_optimized.txt", .ads,
                homepage: "https://adguard.com/kb/general/ad-filtering/adguard-filters/"),
            list(
                "adguard-2", "AdGuard Base filter",
                "https://filters.adtidy.org/extension/safari/filters/2_optimized.txt", .ads,
                homepage: "https://adguard.com/kb/general/ad-filtering/adguard-filters/"),
            list(
                "adguard-3", "AdGuard Tracking Protection filter",
                "https://filters.adtidy.org/extension/safari/filters/3_optimized.txt", .privacy,
                homepage: "https://adguard.com/kb/general/ad-filtering/adguard-filters/"),
            list(
                "adguard-4", "AdGuard Social Media filter",
                "https://filters.adtidy.org/extension/safari/filters/4_optimized.txt", .social,
                homepage: "https://adguard.com/kb/general/ad-filtering/adguard-filters/"),
            list(
                "fanboy-cookiemonster", "EasyList Cookie List", "https://secure.fanboy.co.nz/fanboy-cookiemonster.txt",
                .annoyances, homepage: "https://easylist.to/"),
            list(
                "adguard-15", "AdGuard DNS filter",
                "https://filters.adtidy.org/extension/safari/filters/15_optimized.txt",
                .other, group: HostPruning.group, homepage: "https://adguard-dns.io/kb/general/dns-filtering/"),
        ]
    }()

    /// AdGuard catalog entries that are lists uBlock's catalog already names, under another
    /// address: EasyList, EasyPrivacy, Peter Lowe, uBlock badware, LAN block, URLhaus, phishing,
    /// EasyList Cookie.
    static let adGuardDuplicates: [Int: String] = [
        101: "easylist", 118: "easyprivacy", 204: "plowe-0", 257: "ublock-badware", 258: "block-lan",
        208: "urlhaus-1", 255: "curben-phishing", 241: "fanboy-cookiemonster",
    ]

    /// Every list: the defaults, then uBlock's catalog, then AdGuard's. Unreadable catalog data
    /// adds nothing. uBlock's copy of an AdGuard list (from AdGuard's uBlock folder) gives way to
    /// AdGuard's Safari build of it, and a list both catalogs name by the same address appears once.
    public static func lists(uBlock: Data?, adGuard: Data?) -> [Blocklist] {
        var result = defaults
        var ids = Set(result.map(\.id))
        var addresses = Set(result.map { normalized($0.url) })
        let adGuardLists = adGuard.map(parseAdGuard) ?? []
        let adGuardIDs = Set((defaults + adGuardLists).compactMap { adGuardNumber($0.id) })

        func add(_ list: Blocklist) {
            guard !ids.contains(list.id), !addresses.contains(normalized(list.url)) else { return }
            result.append(list)
            ids.insert(list.id)
            addresses.insert(normalized(list.url))
        }

        for list in uBlock.map(parseUBlock) ?? [] {
            if let filterID = adGuardUBlockFilterID(list.url), adGuardIDs.contains(filterID) { continue }
            add(list)
        }
        for list in adGuardLists {
            if let number = adGuardNumber(list.id), let twin = adGuardDuplicates[number], ids.contains(twin) {
                continue
            }
            add(list)
        }
        return result
    }

    /// The lists in uBlock Origin's `assets.json`: every entry whose content is "filters".
    public static func parseUBlock(_ data: Data) -> [Blocklist] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        return root.keys.sorted().compactMap { id -> Blocklist? in
            guard let entry = root[id] as? [String: Any], entry["content"] as? String == "filters",
                let title = entry["title"] as? String, let url = firstWebURL(entry["contentURL"])
            else { return nil }
            let group = entry["group"] as? String ?? ""
            let kind: BlocklistKind
            switch group {
            case "ads": kind = .ads
            case "privacy", "multipurpose": kind = .privacy
            case "malware": kind = .malware
            case "annoyances": kind = .annoyances
            case "regions": kind = .regional
            case "default":
                kind = id.contains("privacy") ? .privacy : id.contains("badware") ? .malware : .ads
            default: kind = .other
            }
            let days = (entry["updateAfter"] as? NSNumber)?.doubleValue
            let languages = (entry["lang"] as? String)?.split(separator: " ").map(String.init) ?? []
            return Blocklist(
                id: id, title: title, url: url, kind: kind, isExceptionList: id == "ublock-unbreak",
                isTrusted: id.hasPrefix("ublock-"), updateInterval: days.map { $0 * 86_400 },
                homepage: firstWebURL(entry["supportURL"]),
                languages: languages)
        }
    }

    /// The lists in AdGuard's Safari `filters.json`, without the deprecated ones.
    public static func parseAdGuard(_ data: Data) -> [Blocklist] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let filters = root["filters"] as? [[String: Any]]
        else { return [] }
        return filters.compactMap { filter -> Blocklist? in
            guard let number = (filter["filterId"] as? NSNumber)?.intValue, let name = filter["name"] as? String,
                filter["deprecated"] as? Bool != true,
                let url = firstWebURL(filter["subscriptionUrl"]) ?? firstWebURL(filter["downloadUrl"])
            else { return nil }
            let kind: BlocklistKind
            switch (filter["groupId"] as? NSNumber)?.intValue {
            case 1: kind = .ads
            case 2: kind = .privacy
            case 3: kind = .social
            case 4: kind = .annoyances
            case 5: kind = .malware
            case 7: kind = .regional
            default: kind = .other
            }
            return Blocklist(
                id: "adguard-\(number)", title: name, url: url, kind: kind,
                isTrusted: filter["trustLevel"] as? String == "full",
                updateInterval: (filter["expires"] as? NSNumber)?.doubleValue,
                homepage: firstWebURL(filter["homepage"]), languages: filter["languages"] as? [String] ?? [])
        }
    }

    /// 13 for "adguard-13"; nil for any other id, uBlock's "adguard-generic" included.
    static func adGuardNumber(_ id: String) -> Int? {
        id.hasPrefix("adguard-") ? Int(id.dropFirst("adguard-".count)) : nil
    }

    /// The AdGuard filter number of a list in AdGuard's uBlock folder
    /// (`filters.adtidy.org/extension/ublock/filters/13.txt` is 13).
    static func adGuardUBlockFilterID(_ url: URL) -> Int? {
        guard url.host == "filters.adtidy.org", url.path.hasPrefix("/extension/ublock/filters/") else { return nil }
        return Int(url.deletingPathExtension().lastPathComponent)
    }

    /// The first http(s) address in a catalog field that holds a string or an array of them;
    /// uBlock lists its bundled copies ("assets/...") next to the real address.
    static func firstWebURL(_ value: Any?) -> URL? {
        let candidates = (value as? [String]) ?? (value as? String).map { [$0] } ?? []
        return candidates.lazy.compactMap { URL(string: $0) }.first { ["http", "https"].contains($0.scheme ?? "") }
    }

    /// An address without its scheme or a trailing slash, for spotting the same list twice.
    static func normalized(_ url: URL) -> String {
        url.normalizedForComparison
    }
}
