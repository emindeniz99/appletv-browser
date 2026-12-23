//
//  RemoveParamRules.swift
//  BrowserCore
//
//  The `$removeparam` rules of the lists in use, applied to the address of a page before it loads,
//  after ClearURLs' rules (`TrackingParameters`). The rules travel with the groups' advanced rules,
//  as one more thing WebKit's content rule lists cannot do (docs/engine.md, Tracking parameters).
//

import Foundation

public struct RemoveParamRules: Sendable {
    /// Rules that name one parameter, by its name; a list made for this has thousands.
    private var named: [String: [RemoveParamRule]] = [:]
    private var others: [RemoveParamRule] = []
    private var exceptions: [RemoveParamRule] = []

    /// The rules that can change an address; exceptions and `$badfilter` rules are not counted.
    public private(set) var count = 0

    /// Processor time all the rules may take on one address; past it the address loads as it is.
    static let limit: Duration = .milliseconds(50)
    /// A longer address loads as it is.
    static let maxAddressBytes = 16 * 1024

    /// Reads `lines`; one that is no `$removeparam` rule for pages is skipped.
    public init(lines: some Sequence<some StringProtocol>) {
        var rules: [RemoveParamRule] = []
        var cancelled: Set<String> = []
        for line in lines {
            guard let rule = try? RemoveParamRule(String(line)) else { continue }
            if rule.isBadfilter { cancelled.insert(rule.identity) } else { rules.append(rule) }
        }
        var seen = cancelled
        for rule in rules where seen.insert(rule.identity).inserted {
            if rule.isException {
                exceptions.append(rule)
                continue
            }
            count += 1
            if case .name(let name) = rule.value, !rule.isInverted {
                named[name, default: []].append(rule)
            } else {
                others.append(rule)
            }
        }
    }

    /// `text` in two: the `$removeparam` rules for pages, and every other line. The cheap test
    /// first: a group has 150,000 lines.
    public static func separate(_ lines: [String]) -> (rules: [String], rest: [String]) {
        var rules: [String] = []
        let rest = lines.filter { line in
            guard isRule(line) else { return true }
            rules.append(line)
            return false
        }
        return (rules, rest)
    }

    /// Whether `line` is a `$removeparam` rule that can apply to a page.
    public static func isRule(_ line: some StringProtocol) -> Bool {
        RemoveParamRule.names.contains(where: { line.contains($0) }) && (try? RemoveParamRule(String(line))) != nil
    }

    /// `url` without the parameters the rules remove; unchanged when none does, and for anything
    /// but an http or https address. The parameters that stay keep their exact text and order.
    public func cleaned(_ url: URL) -> URL {
        guard count > 0, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            url.query(percentEncoded: true) != nil, let host = url.host()?.lowercased()
        else { return url }
        let address = url.absoluteString
        guard address.utf8.count <= Self.maxAddressBytes else { return url }
        let bytes = Array(address.lowercased().utf8)
        let deadline = BoundedRegex.threadTime() + Self.limit
        func applies(_ rule: RemoveParamRule) -> Bool {
            BoundedRegex.threadTime() < deadline && rule.sites.allSatisfy { $0.matches(host: host) }
                && rule.address.matches(bytes)
        }
        // Read only once a rule wants a parameter gone; most pages have none.
        lazy var excepted = Set(exceptions.filter(applies).map(\.valueText))
        // The others, sorted out once and not per parameter.
        lazy var general = others.filter(applies)
        let result = TrackingParameters.removingParameters(from: address) { item in
            let name = String(item.prefix { $0 != "=" })
            let value = item.dropFirst(name.count + 1)
            let decoded = name.removingPercentEncoding ?? name
            let candidates = (named[name] ?? []) + (decoded == name ? [] : named[decoded] ?? [])
            func isExcepted(_ rule: RemoveParamRule) -> Bool {
                excepted.contains("") || excepted.contains(rule.valueText)
            }
            if candidates.contains(where: { applies($0) && !isExcepted($0) }) { return true }
            return general.contains { rule in
                guard !isExcepted(rule) else { return false }
                // Nil: the regular expression was stopped, so the parameter stays, `~` or not.
                let matches: Bool? =
                    switch rule.value {
                    case .all: true
                    case .name(let wanted): wanted == name || wanted == decoded
                    case .pattern(let regex):
                        regex.matches(
                            "\(name)=\(value.removingPercentEncoding ?? String(value))", deadline: deadline)
                    }
                return matches.map { $0 != rule.isInverted } ?? false
            }
        }
        // Out of time, an exception may not have been read.
        guard result != address, BoundedRegex.threadTime() < deadline, let cleaned = URL(string: result) else {
            return url
        }
        return cleaned
    }

    /// The regular expressions that ran past their limit and were stopped, for the log.
    public var stopped: [String] {
        others.compactMap { rule in
            guard case .pattern(let regex) = rule.value, regex.isStopped else { return nil }
            return rule.valueText
        }
    }
}
