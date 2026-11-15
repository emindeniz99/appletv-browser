//
//  MyFilters.swift
//  BrowserCore
//
//  The owner's own rules (docs/engine.md, My Filters), as uBlock Origin's "My filters" and
//  AdGuard's "User rules" keep them: one text in the lists' syntax, comments and blank lines
//  kept, per profile (`blocking.myFilters` in the profile's suite, `DefaultsBudget.myFilters`).
//  It converts with the same converter and advanced-rule engine as the lists, into a small group
//  of its own ("mine") that sits after the lists.
//
//  WebKit applies an `ignore-previous-rules` rule only to the rules before it in the same
//  compiled list (measured, scripts/blocklists/exception-scope.swift), so a group of its own
//  cannot unblock what a list blocks. The exceptions it converts to (`@@` rules, which become
//  `ignore-previous-rules`) are also appended to the end of every other group's JSON
//  (`ExceptionTail`); the compiled list's name then carries both digests, so a change of the
//  exceptions compiles every group again while a change of the other rules compiles only "mine".
//

import Foundation

/// One profile's My Filters.
public struct MyFilters: Codable, Equatable, Sendable {
    /// The rules as the owner wrote them, comments and blank lines included.
    public var text: String
    /// The switch of Settings > Ad Blocking > My Filters: off, none of the rules apply.
    public var isEnabled: Bool
    /// The SHA-256 of the text whose conversion is in use. A save sets it only once the new text
    /// converted, so a text that does not convert leaves the last good rules working.
    public var applied: String?
    /// Rules with `trusted-` scriptlets that came from the phone and wait for the TV's "Allow
    /// Trusted Rules?" (`received`), as written but trimmed. They stay in `text` and are left out
    /// of what converts (`textInUse`) until Allow. Nil when every rule is the owner's own.
    public var waiting: [String]?

    public init(text: String = "", isEnabled: Bool = true, applied: String? = nil, waiting: [String]? = nil) {
        self.text = text
        self.isEnabled = isEnabled
        self.applied = applied
        self.waiting = waiting
    }

    /// The key in the profile's suite.
    public static let key = "blocking.myFilters"
    /// The compiled group's name. One word: Settings names a group by its parts.
    public static let groupName = "mine"
    /// The most UTF-8 bytes the text may take. The stored record (the text escaped as JSON, the
    /// switch and a digest) must also fit `DefaultsBudget.myFilters`, which a text full of quotes
    /// and backslashes may not; `fits` decides.
    public static let maxTextBytes = 30 * 1024

    private enum CodingKeys: String, CodingKey {
        case text = "t"
        case isEnabled = "on"
        case applied = "a"
        case waiting = "w"
    }

    /// The digest of the text that converts (`textInUse`), which `applied` names once it did.
    public var digest: String { Self.digest(textInUse) }

    /// The text that converts: `text` without the rules that wait for the TV.
    public var textInUse: String {
        guard let waiting, !waiting.isEmpty else { return text }
        let held = Set(waiting)
        return text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .filter { !held.contains($0.trimmingCharacters(in: .whitespaces)) }
            .joined(separator: "\n")
    }

    /// The record after `text` came from the phone
    /// (docs/bugs/2026-11-15-phone-approves-own-addons.md: a paired phone is not the TV's owner).
    /// Its rules with `trusted-` scriptlets (`trustedRule`, the block lists' own reading of a
    /// line, `ScriptletTrust`) that the TV does not run already wait for the TV's question; the rest
    /// are saved as the owner's would be. A rule still waiting stays waiting.
    public func received(_ text: String, trustedRule: (Substring) -> Bool) -> MyFilters {
        var next = self
        next.text = Self.normalized(text)
        let running = Set(Self.rules(in: self.text, where: trustedRule)).subtracting(waiting ?? [])
        var held: [String] = []
        for rule in Self.rules(in: next.text, where: trustedRule) where !running.contains(rule) && !held.contains(rule)
        {
            held.append(rule)
        }
        next.waiting = held.isEmpty ? nil : held
        return next
    }

    /// Allow on the TV for `rules`, the waiting rules its question named: they are the owner's
    /// now and convert with the rest. A rule the phone added while the question was up still
    /// waits, for the next question.
    public func allowing(_ rules: [String]) -> MyFilters {
        var next = self
        next.waiting = Self.remaining(waiting, without: rules)
        return next
    }

    /// Don't Allow on the TV for `rules`: they leave My Filters. Other waiting rules still wait.
    public func refusing(_ rules: [String]) -> MyFilters {
        var next = self
        let refused = Set(rules)
        next.text = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .filter { !refused.contains($0.trimmingCharacters(in: .whitespaces)) }
            .joined(separator: "\n")
        next.waiting = Self.remaining(waiting, without: rules)
        return next
    }

    private static func remaining(_ waiting: [String]?, without rules: [String]) -> [String]? {
        let left = (waiting ?? []).filter { !rules.contains($0) }
        return left.isEmpty ? nil : left
    }

    /// The trimmed lines of `text` that `test` holds for.
    private static func rules(in text: String, where test: (Substring) -> Bool) -> [String] {
        text.split(whereSeparator: \.isNewline).filter(test).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    public static func digest(_ text: String) -> String { RuleListIdentifier.sha256(Data(text.utf8)) }

    /// The lines that are rules (not blank, not a comment).
    public var ruleCount: Int { FilterListText.ruleCount(in: text) }

    /// The lines of the text, as the phone's editor counts them.
    public static func lineCount(_ text: String) -> Int {
        text.isEmpty ? 0 : text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count
    }

    /// Whether the record fits its share as the app writes it.
    public func fits(_ share: DefaultsBudget.Share = DefaultsBudget.myFilters) -> Bool {
        guard text.utf8.count <= Self.maxTextBytes, let size = try? JSONEncoder().encode(self).count else {
            return false
        }
        return size <= share.maxBytes
    }

    /// The text's line breaks as `\n`, without trailing spaces at the end of each line (a phone's
    /// textarea sends `\r\n`, and a paste may carry other line breaks).
    public static func normalized(_ text: String) -> String {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map { line in String(line.reversed().drop { $0 == " " || $0 == "\t" }.reversed()) }
            .joined(separator: "\n")
    }

    /// The group's list id: `mine-` and 16 hex digits of the applied text's digest. Two profiles
    /// with the same rules want the same group and share its compiled list.
    public static func listID(_ digest: String) -> String { "mine-" + digest.prefix(16) }

    /// The group the rules make, or nil when they are off or nothing has converted yet.
    public func group(estimatedRules: Int) -> BlocklistGroup? {
        guard isEnabled, let applied else { return nil }
        return BlocklistGroup(name: Self.groupName, listIDs: [Self.listID(applied)], estimatedRules: estimatedRules)
    }
}

/// A rule of My Filters the converter could not read, by its line (1-based) as the owner wrote it.
public struct MyFiltersProblem: Equatable, Sendable {
    public var line: Int
    public var text: String
    public var reason: String

    public init(line: Int, text: String, reason: String) {
        self.line = line
        self.text = text
        self.reason = reason
    }
}

/// Why a save of My Filters did not take effect. The rules in use stay as they were.
public enum MyFiltersFailure: Error, Equatable, Sendable {
    /// The text is past `MyFilters.maxTextBytes`, or the record past its share.
    case tooLarge(bytes: Int)
    /// A rule the converter could not read; `more` other lines could not be read either.
    case badRule(MyFiltersProblem, more: Int)
    /// The conversion stopped (the converter threw, too many rules, saving to Caches failed).
    case notConverted(ConversionFailure)

    /// The phone's notice code (`PanelStringsTests` holds the panel to them).
    public var code: String {
        switch self {
        case .tooLarge: "filters-too-large"
        case .badRule: "filters-bad-rule"
        case .notConverted: "filters-not-converted"
        }
    }

    /// The diagnostics line. The rule's text is the owner's own and may name a site, so only its
    /// line number goes in.
    public var message: String {
        switch self {
        case .tooLarge(let bytes): "My Filters were not saved: \(bytes) bytes, over the share"
        case .badRule(let problem, let more):
            "My Filters were not converted: line \(problem.line) could not be read (\(problem.reason))"
                + (more > 0 ? ", and \(more) more" : "") + "; the last good rules stay in use"
        case .notConverted(let failure):
            "My Filters were not converted (\(failure.step)): \(failure.reason); the last good rules stay in use"
        }
    }
}

/// The exception rules of My Filters' JSON, appended to every other group's JSON so they reach
/// the rules of the lists (WebKit applies an exception only within its own compiled list).
public struct ExceptionTail: Codable, Equatable, Sendable {
    /// SHA-256 of the tail's JSON (an array).
    public var sha256: String
    /// WebKit rules in it.
    public var rules: Int

    public init(sha256: String, rules: Int) {
        self.sha256 = sha256
        self.rules = rules
    }

    /// The tail's file name next to the converted groups.
    public var fileName: String { "exceptions-\(sha256.prefix(16)).json" }

    /// What the converter writes for a text with no WebKit rules: one exception that does
    /// nothing (WebKit refuses an empty list). It never goes into a tail.
    static let placeholderDomain = "domain.com"

    /// The `ignore-previous-rules` rules of converted `json`, in order, as a JSON array; nil when
    /// there are none or the JSON does not read.
    public static func exceptions(in json: String) -> (json: String, rules: Int)? {
        guard let rules = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]] else {
            return nil
        }
        let exceptions = rules.filter { rule in
            guard (rule["action"] as? [String: Any])?["type"] as? String == "ignore-previous-rules" else {
                return false
            }
            let trigger = rule["trigger"] as? [String: Any]
            let placeholder =
                trigger?["url-filter"] as? String == ".*" && trigger?["if-domain"] as? [String] == [placeholderDomain]
                && trigger?.count == 2
            return !placeholder
        }
        guard !exceptions.isEmpty,
            let data = try? JSONSerialization.data(withJSONObject: exceptions, options: [.sortedKeys])
        else { return nil }
        return (String(decoding: data, as: UTF8.self), exceptions.count)
    }

    /// `tail` (a JSON array) after the rules of `json` (another), as one array.
    public static func append(_ tail: String, to json: String) -> String {
        let base = json.trimmingCharacters(in: .whitespacesAndNewlines)
        let extra = tail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard base.hasSuffix("]"), extra.hasPrefix("["), extra.hasSuffix("]") else { return json }
        let inner = extra.dropFirst().dropLast().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !inner.isEmpty else { return json }
        let head = base.dropLast().trimmingCharacters(in: .whitespacesAndNewlines)
        return head == "[" ? "[" + inner + "]" : head + "," + inner + "]"
    }

    /// `entries` with `tail` after every group's JSON but My Filters' own: each candidate becomes
    /// the same JSON with the tail, under its own compiled name. A group the tail would push past
    /// `limit` keeps its candidates as they are (`skipped` names it, for the log).
    public static func apply(
        _ tail: ExceptionTail?, to entries: [BlocklistPlan.Entry], limit: Int = BlocklistGrouping.ruleLimit
    ) -> (entries: [BlocklistPlan.Entry], skipped: [String]) {
        guard let tail else { return (entries, []) }
        var skipped: [String] = []
        let result = entries.map { entry in
            guard entry.group.name != MyFilters.groupName else { return entry }
            var entry = entry
            entry.candidates = entry.candidates.compactMap { candidate in
                guard candidate.rules + tail.rules <= limit else {
                    if !skipped.contains(entry.group.name) { skipped.append(entry.group.name) }
                    return candidate
                }
                var tailed = candidate
                tailed.tail = tail
                return tailed
            }
            return entry
        }
        return (result, skipped)
    }
}
