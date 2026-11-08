//
//  Badfilter.swift
//  BrowserBlocking
//
//  `$badfilter` applied before the converter sees a group's lines. The converter's own matching
//  (`NetworkRule.negatesBadfilter`, v4.3.1 and upstream master on 2026-11-07) ignores the party
//  options, `$important`, `$match-case` and `$method`. So uBlock Unbreak's
//  `||ads.pinterest.com^$badfilter`, written to cancel Peter Lowe's `||ads.pinterest.com^`, also
//  cancelled the `||ads.pinterest.com^$3p` Unbreak adds on the next line, and the host went
//  unblocked in every group. Here a `$badfilter` rule cancels only the rules the converter would
//  match that also agree on those options, as uBlock Origin and AdGuard's own engine read it; the
//  `$badfilter` lines then go, so the converter's matching never runs.
//

import ContentBlockerConverter

public enum Badfilter {
    /// `lines` without their `$badfilter` rules and the rules those cancel. Lines the converter
    /// cannot parse stay, for it to count as errors.
    public static func apply(_ lines: [String], version: SafariVersion) -> [String] {
        var negating: [String: [NetworkRule]] = [:]
        var dropped = Set<Int>()
        for (index, line) in lines.enumerated() where line.contains("badfilter") {
            guard let rule = try? NetworkRule(ruleText: line, for: version), rule.isBadfilter else { continue }
            dropped.insert(index)
            negating[rule.urlRuleText, default: []].append(rule)
            // The pattern as written, for a rule whose pattern the converter punycode-encodes.
            if let pattern = try? NetworkRuleParser.parseRuleText(ruleText: line).pattern, pattern != rule.urlRuleText {
                negating[pattern, default: []].append(rule)
            }
        }
        guard !negating.isEmpty else { return lines }
        for (index, line) in lines.enumerated() where !dropped.contains(index) && mayMatch(line, negating) {
            guard let rule = try? NetworkRule(ruleText: line, for: version), !rule.isBadfilter,
                negating[rule.urlRuleText]?.contains(where: { cancels($0, rule) }) == true
            else { continue }
            dropped.insert(index)
        }
        return lines.indices.filter { !dropped.contains($0) }.map { lines[$0] }
    }

    /// True when `badfilter` cancels `rule`: the converter's test, and the options it leaves out.
    static func cancels(_ badfilter: NetworkRule, _ rule: NetworkRule) -> Bool {
        badfilter.negatesBadfilter(specifiedRule: rule) && badfilter.isCheckThirdParty == rule.isCheckThirdParty
            && badfilter.isThirdParty == rule.isThirdParty && badfilter.isImportant == rule.isImportant
            && badfilter.isMatchCase == rule.isMatchCase
            && Set(badfilter.requestMethods) == Set(rule.requestMethods)
    }

    /// A cheap test before parsing: the line, without `@@`, is a negated pattern on its own or
    /// followed by a `$`. Parsing every line of a group would take seconds.
    static func mayMatch(_ line: String, _ negating: [String: [NetworkRule]]) -> Bool {
        let body = line.hasPrefix("@@") ? line.dropFirst(2) : Substring(line)
        if negating[String(body)] != nil { return true }
        for index in body.indices where body[index] == "$" {
            if negating[String(body[..<index])] != nil { return true }
        }
        return false
    }
}
