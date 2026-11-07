//
//  ScriptletTrust.swift
//  BrowserCore
//
//  Which lists may use AdGuard's and uBlock Origin's `trusted-` scriptlets. The converter keeps a
//  list's scriptlet rules as advanced rules, and the app runs them in pages (AdvancedRules.swift).
//

import Foundation

/// `trusted-` scriptlets can write any value into a page: an element, a cookie, a response body.
/// They run only from lists their publisher vouches for (`Blocklist.isTrusted`); from any other
/// list the rules are dropped before conversion, as uBlock Origin and AdGuard do.
public enum ScriptletTrust {
    /// `text` without its `trusted-` scriptlet rules, in uBlock Origin's syntax
    /// (`##+js(trusted-…)`) and AdGuard's (`#%#//scriptlet('trusted-…')`), unless `list` is
    /// trusted.
    public static func filter(_ text: String, for list: Blocklist) -> String {
        guard !list.isTrusted else { return text }
        return text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !callsTrustedScriptlet($0) }
            .joined(separator: "\n")
    }

    static func callsTrustedScriptlet(_ line: Substring) -> Bool {
        let compact = line.replacingOccurrences(of: " ", with: "")
        return ["+js(trusted-", "//scriptlet('trusted-", "//scriptlet(\"trusted-"].contains {
            compact.contains($0)
        }
    }
}
