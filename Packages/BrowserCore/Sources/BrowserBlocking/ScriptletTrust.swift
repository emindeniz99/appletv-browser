//
//  ScriptletTrust.swift
//  BrowserBlocking
//
//  Which lists may use AdGuard's and uBlock Origin's `trusted-` scriptlets. The converter keeps a
//  list's scriptlet rules as advanced rules, and the app runs them in pages (AdvancedRules.swift).
//
//  A rule is judged by the scriptlet it calls once converted, read with the converter's own code:
//  `ConverterInput`, `RuleFactory.createRules` (which turns uBO's `+js()` and Adblock Plus's
//  snippets into AdGuard's syntax) and `ScriptletParser`, the parser the engine reads the call
//  with. A test of the text missed calls the parser reads differently: it skips commas and spaces
//  before the name, so `#%#//scriptlet(,'trusted-create-element', …)` ran from any list
//  (docs/bugs/2026-11-15-trusted-scriptlet-comma.md).
//

import BrowserCore
import ContentBlockerConverter
import Foundation

/// `trusted-` scriptlets can write any value into a page: an element, a cookie, a response body.
/// They run only from lists their publisher vouches for (`Blocklist.isTrusted`), and from a list
/// added by address once the TV's question about it was answered Allow (its group's
/// `trustedLists`, `GroupConversion.lists`); from any other list the rules are dropped before
/// conversion, as uBlock Origin and AdGuard do, and their exceptions with them.
public enum ScriptletTrust {
    /// `text` without its `trusted-` scriptlet rules, in any syntax the converter reads
    /// (`##+js(trusted-…)`, `#%#//scriptlet('trusted-…')`, their exceptions), unless `list` is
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

    /// Whether `name`, as the parser reads it from a converted rule, is a trusted scriptlet. uBO's
    /// form (`ubo-trusted-…`, with or without `.js`), Adblock Plus's (`abp-…`) and any case count:
    /// the name is judged as uBO and AdGuard judge it, not by whether today's library has it.
    public static func isTrusted(name: String) -> Bool {
        var name = name.trimmingCharacters(in: .whitespaces).lowercased()
        for prefix in ["ubo-", "abp-"] where name.hasPrefix(prefix) { name.removeFirst(prefix.count) }
        return name.hasPrefix("trusted-")
    }

    /// Whether `line` calls a trusted scriptlet once the converter has read it. A line that
    /// another newline splits (`\r`, U+2028) is several lines to the converter; any of them counts.
    static func callsTrustedScriptlet(_ line: Substring) -> Bool {
        // Every trusted name is in the text as written: the parsers drop a backslash only before a
        // quote (AdGuard's) or a comma (uBO's), which cannot make one. Most lines stop here.
        guard line.range(of: "trusted", options: .caseInsensitive) != nil else { return false }
        let rules = RuleFactory.createRules(
            lines: ConverterInput.lines(from: String(line)), for: SafariVersion(SafariListConverter.safariVersion))
        return rules.contains { rule in
            // The parser traps on a bare "//scriptlet(" (audit finding 2); check first.
            guard let rule = rule as? CosmeticRule, rule.isScriptlet,
                ConverterInput.isWellFormedScriptlet(rule.content),
                let call = try? ScriptletParser.parse(cosmeticRuleContent: rule.content)
            else { return false }
            return isTrusted(name: call.name)
        }
    }
}
