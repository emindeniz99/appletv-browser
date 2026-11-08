//
//  SiteStyleRules.swift
//  BrowserCore
//
//  The user's own CSS for a site: whole style sheets added by hand in Settings, and elements
//  hidden with the element picker (a cosmetic `site##selector` rule). Both go into the page as one
//  style sheet in WebKit's client world at document start, where the page cannot see or remove
//  it. Kept in UserDefaults within their share of the defaults budget, newest first.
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
        // A selector must not close its block and start a rule of its own.
        if rule.kind == .hide, text.contains("{") || text.contains("}") { return .invalid }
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

    public func rules(for url: URL?) -> [SiteStyleRule] {
        rules.filter { $0.applies(to: url) }
    }

    /// The style sheet for the page at `url`, or nil when the user has none for its site. Each
    /// hidden selector is its own rule, so one the browser cannot parse leaves the others.
    public func styleSheetRules(for url: URL?) -> [String] {
        Self.styleSheetRules(rules(for: url))
    }

    public static func styleSheetRules(_ rules: [SiteStyleRule]) -> [String] {
        rules.map { rule in
            rule.kind == .hide ? "\(rule.text) { display: none !important; }" : rule.text
        }
    }

    /// The client-world script that adds the page's rules at document start, or nil.
    public func clientScript(for url: URL?) -> String? {
        Self.clientScript(rules: rules(for: url))
    }

    /// The client-world script that adds `rules` (a page's) at document start, or nil for none.
    public static func clientScript(rules: [SiteStyleRule]) -> String? {
        let sheet = styleSheetRules(rules)
        guard !sheet.isEmpty else { return nil }
        let css = sheet.joined(separator: "\n")
        return """
            (function () {
              if (window.top !== window) { return; }
              var add = function () {
                var root = document.head || document.documentElement;
                if (!root) { return false; }
                var style = document.createElement('style');
                style.setAttribute('data-wb-site-rules', '');
                style.textContent = \(JavaScript.stringLiteral(css));
                root.appendChild(style);
                return true;
              };
              if (!add()) {
                var observer = new MutationObserver(function () { if (add()) { observer.disconnect(); } });
                observer.observe(document, { childList: true, subtree: true });
              }
            })();
            """
    }
}
