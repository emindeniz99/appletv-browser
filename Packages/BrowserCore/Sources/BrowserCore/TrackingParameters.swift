//
//  TrackingParameters.swift
//  BrowserCore
//
//  Tracking parameters (`utm_source`, `fbclid`, `gclid`…) taken out of an address before the
//  page loads, with ClearURLs' rules (LGPL-3.0, `data.min.json`, vendored in
//  Browser/Resources/ClearURLs). It follows ClearURLs' own cleaning (`removeFieldsFormURL` in
//  clearurls.js), provider by provider, with three differences that keep pages working:
//
//  - Only the query is cleaned, not the fragment: a fragment is often a page's own route
//    (`#/watch?id=1`), and rebuilding it as parameters would break it.
//  - The referral marketing rules (`ref`, `referrer`) are not applied: `ref` is too often a
//    page's own parameter (a branch, a tab), and ClearURLs offers them as a choice too.
//  - A complete provider (a tracker's own domain, which ClearURLs blocks outright) is skipped:
//    blocking is the block lists' job, and a navigation the user chose must still load.
//
//  The parameters that stay keep their exact text, encoding and order.
//

import Foundation

public final class TrackingParameters: @unchecked Sendable {
    struct Provider {
        var pattern: NSRegularExpression
        var exceptions: [NSRegularExpression]
        var redirections: [NSRegularExpression]
        var rawRules: [NSRegularExpression]
        /// Each parameter name rule, anchored at both ends.
        var rules: [NSRegularExpression]
    }

    let providers: [Provider]

    /// Reads ClearURLs' `data.min.json`. A rule ICU cannot compile is left out; nil when the file
    /// is not ClearURLs' format.
    public init?(json data: Data) {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let providers = root["providers"] as? [String: [String: Any]]
        else { return nil }
        func compile(_ pattern: String) -> NSRegularExpression? {
            try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        }
        func list(_ value: Any?) -> [String] { value as? [String] ?? [] }
        // ClearURLs walks its providers in the file's order, the global rules first.
        let names = providers.keys.sorted { lhs, rhs in
            lhs == "globalRules" ? rhs != "globalRules" : rhs == "globalRules" ? false : lhs < rhs
        }
        self.providers = names.compactMap { name in
            guard let provider = providers[name], provider["completeProvider"] as? Bool != true,
                let pattern = (provider["urlPattern"] as? String).flatMap(compile)
            else { return nil }
            return Provider(
                pattern: pattern,
                exceptions: list(provider["exceptions"]).compactMap(compile),
                redirections: list(provider["redirections"]).compactMap(compile),
                rawRules: list(provider["rawRules"]).compactMap(compile),
                rules: list(provider["rules"]).compactMap { compile("^(?:\($0))$") })
        }
    }

    /// `url` without its tracking parameters, or the address a known redirector (Google's
    /// `/url?q=`, say) would send it to, itself cleaned. Gives `url` back unchanged when nothing
    /// matched; only http and https addresses are touched.
    public func cleaned(_ url: URL) -> URL {
        cleaned(url, depth: 0)
    }

    private func cleaned(_ url: URL, depth: Int) -> URL {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return url }
        var address = url.absoluteString
        for provider in providers where Self.matches(provider.pattern, address) {
            guard !provider.exceptions.contains(where: { Self.matches($0, address) }) else { continue }
            if let target = Self.redirectTarget(of: address, provider.redirections) {
                return depth < 2 ? cleaned(target, depth: depth + 1) : target
            }
            for raw in provider.rawRules {
                address = raw.stringByReplacingMatches(
                    in: address, range: NSRange(address.startIndex..., in: address), withTemplate: "")
            }
            address = Self.removingParameters(from: address, matching: provider.rules)
        }
        guard address != url.absoluteString, let result = URL(string: address) else { return url }
        return result
    }

    /// The address a redirection rule's first group holds, percent-decoded (twice at most, for an
    /// address that was encoded twice), when it is an http or https address.
    private static func redirectTarget(of address: String, _ rules: [NSRegularExpression]) -> URL? {
        for rule in rules {
            guard
                let match = rule.firstMatch(in: address, range: NSRange(address.startIndex..., in: address)),
                match.numberOfRanges > 1, let range = Range(match.range(at: 1), in: address)
            else { continue }
            var target = String(address[range])
            for _ in 0..<2 where target.range(of: "%[0-9A-Fa-f]{2}", options: .regularExpression) != nil {
                guard let decoded = target.removingPercentEncoding else { break }
                target = decoded
                if target.lowercased().hasPrefix("http://") || target.lowercased().hasPrefix("https://") { break }
            }
            guard let url = URL(string: target), let scheme = url.scheme?.lowercased(),
                scheme == "http" || scheme == "https", url.host != nil
            else { continue }
            return url
        }
        return nil
    }

    /// `address` with every query parameter whose name matches one of `rules` taken out; the rest
    /// keep their text and order, and the fragment stays as it is.
    static func removingParameters(from address: String, matching rules: [NSRegularExpression]) -> String {
        guard !rules.isEmpty else { return address }
        return removingParameters(from: address) { item in
            let name = String(item.prefix { $0 != "=" })
            guard !name.isEmpty else { return false }
            let decoded = name.removingPercentEncoding ?? name
            return rules.contains { matches($0, name) || matches($0, decoded) }
        }
    }

    /// `address` without the query parameters (`name=value`, as written) `isRemoved` names.
    static func removingParameters(from address: String, where isRemoved: (Substring) -> Bool) -> String {
        let fragmentStart = address.firstIndex(of: "#") ?? address.endIndex
        let beforeFragment = address[..<fragmentStart]
        guard let queryStart = beforeFragment.firstIndex(of: "?") else { return address }
        let items = beforeFragment[beforeFragment.index(after: queryStart)...].split(
            separator: "&", omittingEmptySubsequences: false)
        let kept = items.filter { !isRemoved($0) }
        guard kept.count != items.count else { return address }
        let base = String(beforeFragment[..<queryStart])
        let query = kept.joined(separator: "&")
        return base + (query.isEmpty ? "" : "?" + query) + address[fragmentStart...]
    }

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}
