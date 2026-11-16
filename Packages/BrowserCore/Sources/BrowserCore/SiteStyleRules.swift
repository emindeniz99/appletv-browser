//
//  SiteStyleRules.swift
//  BrowserCore
//
//  The user's own CSS for a site: whole style sheets added by hand in Settings, and elements
//  hidden with the element picker (a cosmetic `site##selector` rule). WebKit applies both as user
//  style sheets (`styleSheets`, `PageStyleSheet`), which are not in the page's DOM: the page can
//  neither read nor remove them (docs/bugs/2026-11-16-page-sees-site-rules-style.md). Kept in
//  UserDefaults within their share of the defaults budget, newest first.
//

import Foundation

public struct SiteStyleRule: Codable, Equatable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// `site##selector`: the element picker's; the selector is hidden.
        case hide
        /// A style sheet written by hand.
        case css
    }

    public var id: UUID
    /// A site as the per-site switches keep it: a host without "www.", covering its subdomains.
    public var site: String
    public var kind: Kind
    /// The selector for `hide`, the style sheet for `css`.
    public var text: String

    public init(id: UUID = UUID(), site: String, kind: Kind, text: String) {
        self.id = id
        self.site = site.lowercased()
        self.kind = kind
        self.text = text
    }

    /// The rule as AdGuard and uBlock write a cosmetic rule, for `hide`.
    public var filterSyntax: String { kind == .hide ? "\(site)##\(text)" : "\(site) { \(text) }" }

    public func applies(to url: URL?) -> Bool {
        guard let host = BlockingOffSites.site(of: url) else { return false }
        return host == site || host.hasSuffix("." + site)
    }
}

public struct SiteStyleRules: Codable, Equatable, Sendable {
    public private(set) var rules: [SiteStyleRule]

    public init(rules: [SiteStyleRule] = []) {
        self.rules = DefaultsBudget.trimmed(rules, to: DefaultsBudget.siteRules)
    }

    public enum AddResult: Equatable, Sendable {
        case added
        /// The same rule was there already.
        case exists
        /// The rule alone is over the share's item size, or the share is full.
        case full
        /// The selector or style sheet is empty, or a selector that is not one.
        case invalid
    }

    /// Adds `rule` first. Nothing the user added is pushed out: past the share it is refused.
    public mutating func add(_ rule: SiteStyleRule) -> AddResult {
        let text = rule.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !rule.site.isEmpty else { return .invalid }
        // A hidden element is one selector on one line, as the picker writes it. The page chose
        // its tag, id and classes, so nothing else passes: no second selector, rule or line.
        if rule.kind == .hide, !ElementPicker.isSelector(text) { return .invalid }
        var clean = rule
        clean.text = text
        guard !rules.contains(where: { $0.site == clean.site && $0.kind == clean.kind && $0.text == clean.text })
        else { return .exists }
        guard DefaultsBudget.canAdd(clean, to: rules, in: DefaultsBudget.siteRules) else { return .full }
        rules.insert(clean, at: 0)
        return .added
    }

    public mutating func remove(id: UUID) {
        rules.removeAll { $0.id == id }
    }

    public mutating func removeAll() {
        rules.removeAll()
    }

    // MARK: Editing from the phone

    /// A site's rules as the phone lists them: its style sheet (every hand-written rule of the site,
    /// joined) and its hidden elements, newest first.
    public struct Site: Equatable, Sendable {
        public var site: String
        public var css: String
        public var hidden: [SiteStyleRule]
    }

    /// Every site with a rule of its own, the site changed most recently first. A rule belongs to
    /// the site it was made on; a parent site's rules are listed under the parent.
    public var sites: [Site] {
        var list: [Site] = []
        var index: [String: Int] = [:]
        for rule in rules {
            let at = index[rule.site] ?? list.count
            if at == list.count {
                index[rule.site] = at
                list.append(Site(site: rule.site, css: "", hidden: []))
            }
            switch rule.kind {
            case .css: list[at].css = list[at].css.isEmpty ? rule.text : list[at].css + "\n" + rule.text
            case .hide: list[at].hidden.append(rule)
            }
        }
        return list
    }

    public enum CSSResult: Equatable, Sendable {
        case saved
        /// The text was empty: the site has no style sheet of its own now.
        case removed
        /// The style sheet alone is over the share's item size, or the share has no room for it.
        /// Nothing changed.
        case full
        /// Not a site.
        case invalid
    }

    /// Sets `site`'s style sheet to `css`: its hand-written rules become this one, first (an empty
    /// text removes them). Its hidden elements stay. Past the share nothing changes.
    public mutating func setCSS(_ css: String, for site: String) -> CSSResult {
        let site = site.lowercased()
        guard Self.isSite(site) else { return .invalid }
        let text = css.trimmingCharacters(in: .whitespacesAndNewlines)
        var kept = rules.filter { !($0.site == site && $0.kind == .css) }
        guard !text.isEmpty else {
            rules = kept
            return .removed
        }
        let rule = SiteStyleRule(site: site, kind: .css, text: text)
        guard DefaultsBudget.canAdd(rule, to: kept, in: DefaultsBudget.siteRules) else { return .full }
        kept.insert(rule, at: 0)
        rules = kept
        return .saved
    }

    /// Unhide on the phone: shows the hidden elements `ids` of `site` again (all of them when
    /// `ids` is nil). Returns how many went.
    @discardableResult
    public mutating func unhide(_ ids: Set<UUID>?, on site: String) -> Int {
        let before = rules.count
        rules.removeAll { $0.site == site.lowercased() && $0.kind == .hide && (ids?.contains($0.id) ?? true) }
        return before - rules.count
    }

    /// A host as the per-site lists keep it: lowercase letters, digits, dots and hyphens.
    public static func isSite(_ text: String) -> Bool {
        (1...253).contains(text.count) && !text.hasPrefix(".") && !text.hasSuffix(".")
            && text.unicodeScalars.allSatisfy {
                ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "." || $0 == "-" || $0 == "_"
            }
    }

    public func rules(for url: URL?) -> [SiteStyleRule] {
        rules.filter { $0.applies(to: url) }
    }

    /// The style sheet for the page at `url`, or nil when the user has none for its site. Each
    /// hidden selector is its own rule, so one the browser cannot parse leaves the others.
    public func styleSheetRules(for url: URL?) -> [String] {
        Self.styleSheetRules(rules(for: url))
    }

    /// A hidden element that is not one plain selector (kept before 2026-11-16, or from a backup
    /// file written by hand) is left out: its text would be read as CSS of its own.
    public static func styleSheetRules(_ rules: [SiteStyleRule]) -> [String] {
        rules.compactMap { rule in
            guard rule.kind == .hide else { return rule.text }
            return ElementPicker.isSelector(rule.text) ? "\(rule.text) { display: none !important; }" : nil
        }
    }

    /// The style sheets for `rules` (every site's, as `PrivateSiteChoices.allRules` gives them),
    /// for WebKit to apply out of the page's reach (`PageStyleSheet`). Per site, the site changed
    /// most recently first: its hidden elements at the user level, so nothing the page does shows
    /// them again, and its own CSS at the author level, where it cascades as it did when it was a
    /// style element of the page. A site that is not one gets none.
    public static func styleSheets(_ rules: [SiteStyleRule]) -> [PageStyleSheet] {
        var sites: [String] = []
        var bySite: [String: [SiteStyleRule]] = [:]
        for rule in rules {
            if bySite[rule.site] == nil { sites.append(rule.site) }
            bySite[rule.site, default: []].append(rule)
        }
        return sites.flatMap { site -> [PageStyleSheet] in
            let patterns = PageStyleSheet.patterns(forSite: site)
            guard !patterns.isEmpty, let own = bySite[site] else { return [] }
            let hidden = styleSheetRules(own.filter { $0.kind == .hide })
            let css = own.filter { $0.kind == .css }.map(\.text)
            var sheets: [PageStyleSheet] = []
            if !hidden.isEmpty {
                sheets.append(PageStyleSheet(source: hidden.joined(separator: "\n"), level: .user, patterns: patterns))
            }
            if !css.isEmpty {
                sheets.append(PageStyleSheet(source: css.joined(separator: "\n"), level: .author, patterns: patterns))
            }
            return sheets
        }
    }
}
