//
//  ExtensionMenus.swift
//  BrowserCore
//
//  What an extension puts in menus (`contextMenus` and Firefox's `menus`), shown under its name
//  in This Site, as the TV has no context menu or toolbar; and `permissions`, granted within what
//  the manifest declares. Rules in docs/engine.md (Extensions).
//

import Foundation

/// One `contextMenus.create` item.
public struct ExtensionMenuItem: Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var parentId: String?
    /// `normal`, `checkbox`, `radio` or `separator`.
    public var type: String
    public var checked: Bool
    public var enabled: Bool
    public var visible: Bool
    public var contexts: [String]
    public var documentUrlPatterns: [String]

    public init(
        id: String, title: String, parentId: String? = nil, type: String = "normal", checked: Bool = false,
        enabled: Bool = true, visible: Bool = true, contexts: [String] = ["page"], documentUrlPatterns: [String] = []
    ) {
        self.id = id
        self.title = title
        self.parentId = parentId
        self.type = type
        self.checked = checked
        self.enabled = enabled
        self.visible = visible
        self.contexts = contexts
        self.documentUrlPatterns = documentUrlPatterns
    }
}

/// An extension's menu items, in the order they were made.
public struct ExtensionMenus: Codable, Equatable, Sendable {
    public typealias Failure = ExtensionScripting.Failure

    public var items: [ExtensionMenuItem] = []
    /// Ids made in this launch: making one of them again is an error, as in Chrome. Items kept from
    /// an earlier launch are replaced instead, since Chrome keeps an extension's items across
    /// restarts and an extension that makes them at each start would otherwise fail.
    public var madeThisLaunch: Set<String> = []

    public init(items: [ExtensionMenuItem] = []) { self.items = items }

    private enum CodingKeys: String, CodingKey { case items }

    /// The most items an extension may have.
    public static let maxItems = 100

    /// The contexts a TV has: the page itself, its frames, and the toolbar button that is not there
    /// (its items are shown with the page's). Items only for a selection, a link, an image, a video
    /// or a field never show.
    public static let shownContexts: Set<String> = [
        "all", "page", "frame", "action", "browser_action", "page_action",
    ]

    /// `contextMenus.create`: the item's id (`generated` when the extension gave none).
    public mutating func create(_ properties: [String: Any], generated: String) -> Result<String, Failure> {
        let id = Self.id(properties["id"]) ?? generated
        if madeThisLaunch.contains(id) { return .failure(Failure("Cannot create item with duplicate id \(id)")) }
        var item = ExtensionMenuItem(id: id, title: "")
        if let failure = apply(properties, to: &item) { return .failure(failure) }
        if item.type != "separator", item.title.isEmpty {
            return .failure(Failure("Property 'title' is required for this type of menu item."))
        }
        if let index = items.firstIndex(where: { $0.id == id }) {
            items[index] = item
        } else {
            guard items.count < Self.maxItems else { return .failure(Failure("Too many menu items.")) }
            items.append(item)
        }
        madeThisLaunch.insert(id)
        return .success(id)
    }

    /// `contextMenus.update`.
    public mutating func update(_ id: String, _ properties: [String: Any]) -> Failure? {
        guard let index = items.firstIndex(where: { $0.id == id }) else {
            return Failure("Cannot find menu item with id \(id)")
        }
        var item = items[index]
        if let failure = apply(properties, to: &item) { return failure }
        items[index] = item
        return nil
    }

    /// `contextMenus.remove`: the item and the items under it.
    public mutating func remove(_ id: String) -> Failure? {
        guard items.contains(where: { $0.id == id }) else { return Failure("Cannot find menu item with id \(id)") }
        var gone: Set<String> = [id]
        var grew = true
        while grew {
            let before = gone.count
            for item in items where item.parentId.map(gone.contains) == true { gone.insert(item.id) }
            grew = gone.count > before
        }
        items.removeAll { gone.contains($0.id) }
        madeThisLaunch.subtract(gone)
        return nil
    }

    public mutating func removeAll() {
        items = []
        madeThisLaunch = []
    }

    private func apply(_ properties: [String: Any], to item: inout ExtensionMenuItem) -> Failure? {
        if let title = properties["title"] as? String { item.title = title }
        if let type = properties["type"] as? String {
            guard ["normal", "checkbox", "radio", "separator"].contains(type) else {
                return Failure("Invalid value for 'type'.")
            }
            item.type = type
        }
        if let checked = properties["checked"] as? Bool { item.checked = checked }
        if let enabled = properties["enabled"] as? Bool { item.enabled = enabled }
        if let visible = properties["visible"] as? Bool { item.visible = visible }
        if let contexts = (properties["contexts"] as? [Any])?.compactMap({ $0 as? String }) { item.contexts = contexts }
        if let patterns = (properties["documentUrlPatterns"] as? [Any])?.compactMap({ $0 as? String }) {
            item.documentUrlPatterns = patterns
        }
        if properties.keys.contains("parentId") {
            let parent = Self.id(properties["parentId"])
            if let parent {
                guard parent != item.id, items.contains(where: { $0.id == parent }) else {
                    return Failure("Cannot find menu item with id \(parent)")
                }
            }
            item.parentId = parent
        }
        return nil
    }

    /// An id is a string or a number.
    public static func id(_ value: Any?) -> String? {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    /// One row This Site shows.
    public struct Entry: Equatable, Sendable {
        public var id: String
        /// The item's title after its parents', "Parent › Item".
        public var title: String
        public var type: String
        public var checked: Bool
        public var enabled: Bool
    }

    /// The items to show on `page`: visible, in a context the TV has, allowed on the page, not a
    /// separator, and not a parent (its children show with its title before theirs).
    public func entries(for page: URL?) -> [Entry] {
        let byId = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let parents = Set(items.compactMap(\.parentId))
        func shown(_ item: ExtensionMenuItem) -> Bool {
            guard item.visible, !Set(item.contexts).isDisjoint(with: Self.shownContexts) else { return false }
            if !item.documentUrlPatterns.isEmpty {
                guard let page,
                    ScriptMatcher(
                        matches: item.documentUrlPatterns, excludeMatches: [], includeGlobs: [], excludeGlobs: []
                    ).matches(page)
                else { return false }
            }
            return item.parentId.flatMap { byId[$0] }.map(shown) ?? true
        }
        return items.compactMap { item in
            guard item.type != "separator", !parents.contains(item.id), shown(item) else { return nil }
            var titles = [item.title]
            var enabled = item.enabled
            var parent = item.parentId.flatMap { byId[$0] }
            var depth = 0
            while let current = parent, depth < 10 {
                titles.insert(current.title, at: 0)
                enabled = enabled && current.enabled
                parent = current.parentId.flatMap { byId[$0] }
                depth += 1
            }
            return Entry(
                id: item.id, title: titles.joined(separator: " › ").replacingOccurrences(of: "%s", with: ""),
                type: item.type, checked: item.checked, enabled: enabled)
        }
    }

    /// A press on item `id`: a checkbox turns over, a radio item is chosen in its group (the radio
    /// items next to it under the same parent). Answers `contextMenus.onClicked`'s info, or nil
    /// when there is no such item or it is disabled.
    public mutating func click(_ id: String, page: URL?, frameId: Int = 0) -> [String: Any]? {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].enabled else { return nil }
        let item = items[index]
        let wasChecked = item.checked
        switch item.type {
        case "checkbox":
            items[index].checked.toggle()
        case "radio":
            var start = index
            while start > 0, items[start - 1].type == "radio", items[start - 1].parentId == item.parentId { start -= 1 }
            var end = index
            while end + 1 < items.count, items[end + 1].type == "radio", items[end + 1].parentId == item.parentId {
                end += 1
            }
            for other in start...end { items[other].checked = other == index }
        default:
            break
        }
        var info: [String: Any] = [
            "menuItemId": Self.number(id), "editable": false, "frameId": frameId,
            "pageUrl": page?.absoluteString ?? "",
        ]
        if frameId == 0 { info["frameUrl"] = page?.absoluteString ?? "" }
        if let parent = item.parentId { info["parentMenuItemId"] = Self.number(parent) }
        if item.type == "checkbox" || item.type == "radio" {
            info["checked"] = items[index].checked
            info["wasChecked"] = wasChecked
        }
        return info
    }

    /// An id the extension gave as a number goes back to it as one.
    static func number(_ id: String) -> Any { Int(id).map { $0 as Any } ?? id }
}

/// `permissions.request`, `contains`, `getAll` and `remove`, and what an extension holds. It holds
/// what its manifest requires, and an optional permission or host only once the person turned it on
/// in Settings (`granted`, kept in `InstalledExtension.grantedPermissions`): before 2026-11-15 every
/// optional one counted as held, unseen (docs/bugs/2026-11-15-extension-optional-permissions-granted.md).
/// What the manifest never declared is refused as Chrome refuses it.
public enum ExtensionPermissions {
    /// What `request`, `contains` and `remove` are asked about.
    public struct Request: Equatable, Sendable {
        public var permissions: [String]
        public var origins: [String]

        public init(_ object: [String: Any]) {
            permissions = (object["permissions"] as? [Any])?.compactMap { $0 as? String } ?? []
            origins = (object["origins"] as? [Any])?.compactMap { $0 as? String } ?? []
        }
    }

    /// Whether the manifest declares everything `request` names, required or optional.
    public static func declares(_ request: Request, in manifest: ExtensionManifest) -> Bool {
        let declared = Set(manifest.permissions + manifest.optionalPermissions)
        let hosts = manifest.hostPermissions + manifest.optionalHostPermissions
        return request.permissions.allSatisfy(declared.contains) && request.origins.allSatisfy { covers(hosts, $0) }
    }

    /// `permissions.contains`: whether the extension holds everything `request` names.
    public static func grants(_ request: Request, in manifest: ExtensionManifest, granted: Set<String>) -> Bool {
        let held = Set(permissions(in: manifest, granted: granted))
        let hosts = hosts(in: manifest, granted: granted)
        return request.permissions.allSatisfy(held.contains) && request.origins.allSatisfy { covers(hosts, $0) }
    }

    /// `permissions.request`: true when it holds them all, false when the manifest declares them but
    /// an optional one is not turned on, Chrome's error for what the manifest does not name.
    public static func request(_ request: Request, in manifest: ExtensionManifest, granted: Set<String>) -> Result<
        Bool, ExtensionScripting.Failure
    > {
        guard declares(request, in: manifest) else {
            return .failure(.init("Only permissions specified in the manifest may be requested."))
        }
        return .success(grants(request, in: manifest, granted: granted))
    }

    /// `permissions.remove`: the grants left once those `request` names are taken back, or Chrome's
    /// error for a required one.
    public static func remove(_ request: Request, in manifest: ExtensionManifest, granted: Set<String>) -> Result<
        Set<String>, ExtensionScripting.Failure
    > {
        guard declares(request, in: manifest) else {
            return .failure(.init("Only permissions specified in the manifest may be removed."))
        }
        let required =
            request.permissions.contains(where: manifest.permissions.contains)
            || request.origins.contains { covers(manifest.hostPermissions, $0) }
        guard !required else { return .failure(.init("You cannot remove required permissions.")) }
        return .success(
            granted.filter { grant in
                !request.permissions.contains(grant) && !request.origins.contains { covers([$0], grant) }
            })
    }

    /// `permissions.getAll`: what it holds.
    public static func all(in manifest: ExtensionManifest, granted: Set<String>) -> [String: Any] {
        ["permissions": permissions(in: manifest, granted: granted), "origins": hosts(in: manifest, granted: granted)]
    }

    /// The optional permissions, then the optional hosts, as Settings lists them.
    public static func optional(in manifest: ExtensionManifest) -> [String] {
        manifest.optionalPermissions + manifest.optionalHostPermissions
    }

    /// The API permissions it holds.
    public static func permissions(in manifest: ExtensionManifest, granted: Set<String>) -> [String] {
        manifest.permissions
            + manifest.optionalPermissions.filter { granted.contains($0) && !manifest.permissions.contains($0) }
    }

    /// The host patterns it holds.
    public static func hosts(in manifest: ExtensionManifest, granted: Set<String>) -> [String] {
        manifest.hostPermissions + manifest.optionalHostPermissions.filter(granted.contains)
    }

    /// Whether it holds the API permission `name`.
    public static func has(_ name: String, in manifest: ExtensionManifest, granted: Set<String>) -> Bool {
        permissions(in: manifest, granted: granted).contains(name)
    }

    /// What each namespace of the background's and the extension pages' calls needs before any of
    /// them is answered: an API permission, or nil when the call needs none or checks for itself.
    /// A namespace not listed is refused, so a new one must be given its line here:
    /// `webNavigation.getFrame` once gave every tab's address to an extension that had asked for
    /// nothing (docs/bugs/2026-12-22-extension-reads-tab-addresses-through-webnavigation.md).
    static let namespaces: [String: String?] = [
        "webNavigation": "webNavigation",
        // Checked against the hosts it holds, page by page; MV2's `tabs.executeScript` comes this
        // way too and needs no `scripting`.
        "scripting": nil,
        // Which tab it may reach is `ExtensionTabs`, what it sees there `seesTab`.
        "tabs": nil,
        "permissions": nil,
        // Its own menu items and a toast with its name. Chrome asks for a permission of the same
        // name; nothing of a page or a tab goes to the extension here.
        "contextMenus": nil,
        "notifications": nil,
    ]

    /// Why a call in `namespace` is refused before it is looked at, or nil when it may go on.
    public static func refusal(ofCallTo namespace: String, in manifest: ExtensionManifest, granted: Set<String>)
        -> ExtensionScripting.Failure?
    {
        guard let needed = namespaces[namespace] else {
            return .init("\(namespace) is not supported by this browser")
        }
        guard let needed, !has(needed, in: manifest, granted: granted) else { return nil }
        return .init("\(namespace) needs the \"\(needed)\" permission.")
    }

    /// Whether the hosts it holds cover `url`: where it may inject, fetch, and run registered scripts.
    public static func reaches(_ url: URL, in manifest: ExtensionManifest, granted: Set<String>) -> Bool {
        ScriptMatcher(
            matches: hosts(in: manifest, granted: granted), excludeMatches: [], includeGlobs: [], excludeGlobs: []
        )
        .matches(url)
    }

    /// Whether a tab's address and title go to the extension, as in Chrome: with `tabs`, a host it
    /// holds or a manifest content script for the page, or `activeTab` there.
    public static func seesTab(_ url: URL?, in manifest: ExtensionManifest, granted: Set<String>, activeTab: Bool)
        -> Bool
    {
        if activeTab || has("tabs", in: manifest, granted: granted) { return true }
        guard let url else { return false }
        return reaches(url, in: manifest, granted: granted)
            || manifest.contentScripts.contains { $0.matcher.matches(url) }
    }

    /// `base` (a tab object without its addresses) with them as Chrome gives them while a load may
    /// wait: `url` and `title` are the page the tab shows, the last committed one, and need access
    /// to it; `pendingUrl` is the address being loaded, given only with access to that address
    /// and only while it differs. WebKit's own `URL` is already the next address, with the old
    /// page and its title still on screen, and WebKit's extension tabs report that pair checked
    /// against the next address (docs/bugs/2026-12-04-pending-load-reaches-old-page.md).
    public static func tab(
        _ base: [String: Any], committed: URL?, loading: URL?, title: String?, sees: (URL?) -> Bool
    ) -> [String: Any] {
        var tab = base
        tab["url"] = committed?.absoluteString ?? ""
        tab["title"] = title ?? ""
        tab = scrub(tab, sees: sees(committed))
        if let loading, loading != committed, sees(loading) { tab["pendingUrl"] = loading.absoluteString }
        return tab
    }

    /// `tab` (a tab object) without its address, title and icon when the extension may not see them.
    public static func scrub(_ tab: [String: Any], sees: Bool) -> [String: Any] {
        guard !sees else { return tab }
        var tab = tab
        for key in ["url", "pendingUrl", "title", "favIconUrl"] { tab[key] = nil }
        return tab
    }

    /// The part of match patterns `matches` within `hosts`, part by part: the narrower scheme, the
    /// narrower host and port, and the pattern's own path (Chrome ignores a host permission's
    /// path). A pair that does not overlap gives nothing, so the result never reaches past either.
    public static func intersect(_ matches: [String], hosts: [String]) -> [String] {
        var result: [String] = []
        for match in matches {
            guard let m = Pattern(match) else { continue }
            for host in hosts {
                guard let h = Pattern(host), let both = m.intersection(h), !result.contains(both) else { continue }
                result.append(both)
            }
        }
        return result
    }

    /// A match pattern's parts; `<all_urls>` reads as every http(s) address.
    private struct Pattern {
        var scheme: String
        var host: String
        var port: String?
        var path: String

        init?(_ text: String) {
            if text == "<all_urls>" {
                (scheme, host, port, path) = ("*", "*", nil, "/*")
                return
            }
            guard let schemeEnd = text.range(of: "://") else { return nil }
            scheme = String(text[..<schemeEnd.lowerBound]).lowercased()
            guard ["*", "http", "https"].contains(scheme) else { return nil }
            let rest = text[schemeEnd.upperBound...]
            let slash = rest.firstIndex(of: "/") ?? rest.endIndex
            var authority = String(rest[..<slash]).lowercased()
            path = slash == rest.endIndex ? "/*" : String(rest[slash...])
            port = nil
            if let colon = authority.lastIndex(of: ":"), !authority.hasSuffix("]") {
                port = String(authority[authority.index(after: colon)...])
                authority = String(authority[..<colon])
            }
            host = authority
        }

        func intersection(_ other: Pattern) -> String? {
            let scheme: String
            if self.scheme == other.scheme || other.scheme == "*" {
                scheme = self.scheme
            } else if self.scheme == "*" {
                scheme = other.scheme
            } else {
                return nil
            }
            guard let host = Self.host(self.host, other.host) else { return nil }
            let port: String?
            switch (self.port, other.port) {
            case (let a?, let b?):
                guard a == b else { return nil }
                port = a
            case (let a, let b): port = a ?? b
            }
            return "\(scheme)://\(host)\(port.map { ":" + $0 } ?? "")\(path)"
        }

        /// The narrower of two hosts (`*`, `*.domain` or a name), nil when they share none.
        private static func host(_ a: String, _ b: String) -> String? {
            if a == "*" { return b }
            if b == "*" { return a }
            let aWild = a.hasPrefix("*.")
            let bWild = b.hasPrefix("*.")
            let aBase = aWild ? String(a.dropFirst(2)) : a
            let bBase = bWild ? String(b.dropFirst(2)) : b
            func within(_ name: String, _ base: String) -> Bool { name == base || name.hasSuffix("." + base) }
            switch (aWild, bWild) {
            case (false, false): return a == b ? a : nil
            case (true, false): return within(bBase, aBase) ? b : nil
            case (false, true): return within(aBase, bBase) ? a : nil
            case (true, true): return within(aBase, bBase) ? a : within(bBase, aBase) ? b : nil
            }
        }
    }

    /// Whether one of `hosts` (match patterns) covers `origin`, itself a match pattern.
    static func covers(_ hosts: [String], _ origin: String) -> Bool {
        if hosts.contains(origin) { return true }
        if hosts.contains(where: { $0 == "<all_urls>" || $0 == "*://*/*" }) { return true }
        guard let sample = sampleAddress(origin) else { return false }
        return ScriptMatcher(matches: hosts, excludeMatches: [], includeGlobs: [], excludeGlobs: []).matches(sample)
    }

    /// An address the pattern matches, to test it against broader ones: `*` scheme as https, a
    /// `*.` host as a subdomain of it, a path `*` as one.
    static func sampleAddress(_ pattern: String) -> URL? {
        guard pattern != "<all_urls>", let schemeEnd = pattern.range(of: "://") else { return nil }
        var scheme = String(pattern[..<schemeEnd.lowerBound])
        if scheme == "*" { scheme = "https" }
        let rest = pattern[schemeEnd.upperBound...]
        let slash = rest.firstIndex(of: "/") ?? rest.endIndex
        var host = String(rest[..<slash])
        if host == "*" { return nil }
        if host.hasPrefix("*.") { host = "wbsample." + host.dropFirst(2) }
        let path = String(rest[slash...]).replacingOccurrences(of: "*", with: "wbsample")
        return URL(string: "\(scheme)://\(host)\(path.isEmpty ? "/" : path)")
    }
}
