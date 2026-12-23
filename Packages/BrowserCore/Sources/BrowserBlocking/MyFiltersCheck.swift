//
//  MyFiltersCheck.swift
//  BrowserBlocking
//
//  Which lines of My Filters the converter cannot read, by line, before they are converted
//  (docs/engine.md, My Filters). The converter itself only counts such lines (`errorsCount`) and
//  drops them, which suits a list of thousands of rules but leaves the owner of one rule with no
//  idea why it does nothing. This reads each line the way `SafariListConverter` does
//  (`ConverterInput`, then the converter's own `RuleConverter` and `RuleFactory`), so a line it
//  names is one the conversion would drop.
//

import BrowserCore
import ContentBlockerConverter
import Foundation

public enum MyFiltersCheck {
    /// What My Filters' text converts to: the group's own JSON and advanced rules, and the
    /// exceptions the other groups get (`ExceptionTail`).
    public struct Output: Sendable {
        public var converted: ConvertedRules
        public var exceptions: (json: String, rules: Int)?
    }

    /// Checks `text` line by line, then converts it as a group is converted: one unreadable line
    /// stops it (the owner fixes it, the last good rules stay), and so does a converter failure or
    /// too many rules. The owner's rules are their own, so their `trusted-` scriptlets run, as
    /// AdGuard runs a user rule's.
    public static func convert(_ text: String, with converter: any ListConverter) async throws(MyFiltersFailure)
        -> Output
    {
        let found = problems(in: text)
        if let first = found.first { throw .badRule(first, more: found.count - 1) }
        let converted: ConvertedRules
        do {
            converted = try await converter.convert(text)
        } catch {
            throw .notConverted(.converterFailed("\(error)"))
        }
        do {
            try GroupConversion.check(converted)
        } catch {
            throw .notConverted(error)
        }
        return Output(
            converted: converted, exceptions: converted.rules > 0 ? ExceptionTail.exceptions(in: converted.json) : nil)
    }

    /// The lines of `text` that would do nothing, in order, with why.
    public static func problems(in text: String) -> [MyFiltersProblem] {
        let version = SafariVersion(SafariListConverter.safariVersion)
        var result: [MyFiltersProblem] = []
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        for (index, raw) in lines.enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            func problem(_ reason: String) {
                result.append(MyFiltersProblem(line: index + 1, text: line, reason: reason))
            }
            if line.isEmpty || line.hasPrefix("!") || line == "#" || line.hasPrefix("# ") || line.hasPrefix("[Adblock")
            {
                continue
            }
            guard ConverterInput.isSafe(line) else {
                problem("the converter cannot take a line of this shape")
                continue
            }
            guard let routed = ConverterInput.hidingRule(line) else {
                problem(
                    "it uses a filter only uBlock Origin has (HTML filtering, or an operator WebKit and Extended CSS lack)"
                )
                continue
            }
            if isRawScript(routed) {
                problem("JavaScript rules are never run; use a scriptlet")
                continue
            }
            switch Result(catching: { () throws(RemoveParamRule.Refusal) in try RemoveParamRule(line) }) {
            case .success: continue
            case .failure(.notRemoveParam): break
            case .failure(.notForPages):
                problem("$removeparam works only on the address of a page, not on the requests a page makes")
                continue
            case .failure(.unsupported(let what)):
                problem("$removeparam is not supported with \(what)")
                continue
            }
            let converted = RuleConverter.convertRule(ruleText: routed).compactMap { $0 }
            guard !converted.isEmpty else {
                problem("the converter does not support this rule")
                continue
            }
            for rule in converted {
                do {
                    _ = try RuleFactory.createRule(ruleText: rule, for: version)
                } catch {
                    problem(describe(error))
                    break
                }
            }
        }
        return result
    }

    /// The line of `text` whose rule blocks the main document at `url`, as written, for the
    /// blocked page's screen (C25). WebKit names only the compiled list that blocked, so each
    /// network rule is converted alone, as the whole text is (`SafariListConverter`), and its
    /// JSON asked (`ContentRuleMatch`). Hiding rules, scriptlets and exceptions block no page and
    /// are skipped. The first line that blocks is the one named. A few milliseconds a line: run
    /// only when My Filters blocked a page.
    public static func blockingRule(for url: URL, in text: String) async -> String? {
        let candidates = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter(isNetworkBlock)
        guard !candidates.isEmpty else { return nil }
        return try? await LargeStack.run {
            candidates.first { line in
                let converted = SafariListConverter.convertNow(line, library: nil)
                return converted.rules > 0 && ContentRuleMatch.blocksMainDocument(json: converted.json, url: url)
            }
        }
    }

    /// A line that can block a load: not a comment, not an exception, not a hiding rule or a
    /// scriptlet (`##`, `#@#`, `#?#`, `#$#`, `#%#` and their exceptions), not an HTML filter.
    static func isNetworkBlock(_ line: String) -> Bool {
        guard !line.isEmpty, !line.hasPrefix("!"), !line.hasPrefix("#"), !line.hasPrefix("["), !line.hasPrefix("@@")
        else { return false }
        return !["##", "#@#", "#?#", "#$#", "#%#", "#@%#", "#@$#", "#@?#", "$$", "$@$"].contains { line.contains($0) }
    }

    /// `#%#` followed by code rather than a scriptlet call: the app counts such rules and never
    /// runs them (docs/engine.md, Advanced rules).
    private static func isRawScript(_ line: String) -> Bool {
        for marker in ["#%#", "#@%#"] {
            if let range = line.range(of: marker) {
                return !line[range.upperBound...].hasPrefix("//scriptlet(")
            }
        }
        return false
    }

    private static func describe(_ error: any Error) -> String {
        guard let error = error as? SyntaxError else { return "\(error)" }
        switch error {
        case .invalidRule(let message), .invalidModifier(let message), .invalidPattern(let message):
            return message
        }
    }
}
