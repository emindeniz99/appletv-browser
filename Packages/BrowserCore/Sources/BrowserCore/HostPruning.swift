//
//  HostPruning.swift
//  BrowserCore
//
//  DNS-style lists (AdGuard DNS filter) are hundreds of thousands of `||host^` rules, past
//  WebKit's 150,000 for one compiled list, and four in ten of them are hosts the other groups
//  already block. The "hosts" group drops those before conversion, so the rest fits.
//

import Foundation

public enum HostPruning {
    /// The group DNS-style lists join, pruned against every other group.
    public static let group = "hosts"

    /// The hosts that `text` blocks outright: those of its plain `||host^` rules (no options, no
    /// wildcard, no path), lowercased, minus any host an exception names (`@@||host^` with or
    /// without options). The converter drops a rule its own input excepts, even for one
    /// resource type, so such a host may end up unblocked in that group (EasyList's
    /// `@@||ads.tiktok.com^$popup` did that to Peter Lowe's `||ads.tiktok.com^`).
    public static func coveredHosts(in text: String) -> Set<String> {
        var hosts: Set<String> = []
        var excepted: Set<String> = []
        for line in text.split(whereSeparator: \.isNewline) {
            if let host = plainHost(line) {
                hosts.insert(host)
            } else if line.hasPrefix("@@||"), let host = exceptionHost(line) {
                excepted.insert(host)
            }
        }
        return hosts.subtracting(excepted)
    }

    /// `text` without the plain `||host^` rules whose host, or a parent of it, is in `covered`.
    /// Every other line stays.
    public static func prune(_ text: String, covered: Set<String>) -> String {
        guard !covered.isEmpty else { return text }
        return text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { line in
                guard let host = plainHost(line) else { return true }
                return !isCovered(host, by: covered)
            }
            .joined(separator: "\n")
    }

    static func isCovered(_ host: String, by covered: Set<String>) -> Bool {
        var rest = Substring(host)
        while true {
            if covered.contains(String(rest)) { return true }
            guard let dot = rest.firstIndex(of: ".") else { return false }
            rest = rest[rest.index(after: dot)...]
        }
    }

    /// The host of `@@||host^…` or `@@||host/…`, whatever follows.
    static func exceptionHost(_ line: Substring) -> String? {
        let host = line.dropFirst(4).prefix { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }
        guard host.contains(".") else { return nil }
        return host.lowercased()
    }

    static func plainHost(_ line: Substring) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("||"), trimmed.hasSuffix("^"), trimmed.count > 3 else { return nil }
        let host = trimmed.dropFirst(2).dropLast()
        guard host.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }), host.contains(".") else {
            return nil
        }
        return host.lowercased()
    }
}
