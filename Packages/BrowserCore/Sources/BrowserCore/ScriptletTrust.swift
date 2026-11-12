//
//  ScriptletTrust.swift
//  BrowserCore
//
//  Which lists may use AdGuard's and uBlock Origin's `trusted-` scriptlets. The converter keeps a
//  list's scriptlet rules as advanced rules, and the app runs them in pages (AdvancedRules.swift).
//

import Foundation

/// `trusted-` scriptlets can write any value into a page: an element, a cookie, a response body.
/// They run only from lists their publisher vouches for (`Blocklist.isTrusted`), and from a list
/// added by address once the TV's question about it was answered Allow (its group's
/// `trustedLists`, `GroupConversion.lists`); from any other list the rules are dropped before
/// conversion, as uBlock Origin and AdGuard do.
public enum ScriptletTrust {
    /// `text` without its `trusted-` scriptlet rules, in uBlock Origin's syntax
    /// (`##+js(trusted-…)`) and AdGuard's (`#%#//scriptlet('trusted-…')`), unless `list` is
    /// trusted.
    public static func filter(_ text: String, for list: Blocklist) -> String {
        split(text, for: list).text
    }

    /// `filter`'s text, and how many rules it dropped.
    public static func split(_ text: String, for list: Blocklist) -> (text: String, dropped: Int) {
        guard !list.isTrusted else { return (text, 0) }
        var dropped = 0
        let kept = text.split(separator: "\n", omittingEmptySubsequences: false).filter { line in
            guard callsTrustedScriptlet(line) else { return true }
            dropped += 1
            return false
        }
        return (kept.joined(separator: "\n"), dropped)
    }

    /// How many of `text`'s rules call a `trusted-` scriptlet: what the TV asks about.
    public static func count(in text: String) -> Int {
        text.split(separator: "\n").reduce(0) { $0 + (callsTrustedScriptlet($1) ? 1 : 0) }
    }

    static func callsTrustedScriptlet(_ line: Substring) -> Bool {
        let compact = line.replacingOccurrences(of: " ", with: "")
        return ["+js(trusted-", "//scriptlet('trusted-", "//scriptlet(\"trusted-"].contains {
            compact.contains($0)
        }
    }
}
