//
//  PrivateWebsiteDataTypes.swift
//  BrowserCore
//
//  Clear Cookies & Website Data and Clear Site Data: four kinds of data WebKit's public list
//  (`allWebsiteDataTypes`) leaves out, although each tells which sites were visited (owner,
//  2026-11-12): the hosts that sent HSTS, the HTTP/3 hints (`Alt-Svc`), tracking prevention's
//  records (a site's last user interaction and the third parties it loaded, the
//  ResourceLoadStatistics database) and Private Click Measurement's (an ad clicked on one site
//  and the site it led to, `pcm.db` next to that database). WebKit removes them under private names
//  (WKWebsiteDataRecordPrivate.h in WebKit's open source), exported from WebKit as string
//  constants whose value is their own name (`__WKWebsiteDataTypeHSTSCache` in the iPhoneOS27.2
//  SDK's WebKit.tbd; the tvOS SDK has no WebKit stubs).
//
//  A private name may go in any tvOS release, and the owner's rule is that the clear must never
//  crash for it. So a name is used only when WebKit still exports its constant and, where WebKit
//  answers its private list of every type, that list names it; nothing is read through the
//  symbol. A name that fails is skipped, and the app writes one log line saying so.
//

import Foundation

public enum PrivateWebsiteDataTypes {
    /// WebKit's private types the clear adds, each with what it holds, for the log.
    public static let wanted: [(name: String, holds: String)] = [
        ("_WKWebsiteDataTypeHSTSCache", "HSTS hosts"),
        ("_WKWebsiteDataTypeAlternativeServices", "HTTP/3 hints"),
        ("_WKWebsiteDataTypeResourceLoadStatistics", "tracking prevention records"),
        ("_WKWebsiteDataTypePrivateClickMeasurements", "ad click measurements"),
    ]

    /// What the wanted types hold, for a log line: "HSTS hosts, HTTP/3 hints, tracking
    /// prevention records and ad click measurements".
    public static var held: String {
        let names = wanted.map(\.holds)
        guard let last = names.last, names.count > 1 else { return names.joined() }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }

    public struct Resolution: Equatable, Sendable {
        /// The names this WebKit takes, to add to `allWebsiteDataTypes`.
        public let types: Set<String>
        /// What is missing, as `wanted` names it: "HSTS hosts (_WKWebsiteDataTypeHSTSCache)".
        public let missing: [String]

        /// The one log line for a WebKit that lacks some, nil when nothing is missing. `system`
        /// names the release ("tvOS 27.2").
        public func unavailableLine(system: String) -> String? {
            guard !missing.isEmpty else { return nil }
            return "WebKit on \(system) has no \(missing.joined(separator: " or ")); "
                + "clearing website data leaves them"
        }
    }

    /// Which wanted types this WebKit has. `isExported` says whether WebKit exports the constant
    /// of that name (the app asks `dlsym`); `listed` is WebKit's private list of every type
    /// (`_allWebsiteDataTypesIncludingPrivate`), nil when WebKit does not answer it.
    public static func resolve(isExported: (String) -> Bool, listed: Set<String>?) -> Resolution {
        var types: Set<String> = []
        var missing: [String] = []
        for (name, holds) in wanted {
            if isExported(name), listed?.contains(name) ?? true {
                types.insert(name)
            } else {
                missing.append("\(holds) (\(name))")
            }
        }
        return Resolution(types: types, missing: missing)
    }
}
