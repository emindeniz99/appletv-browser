//
//  RuleListIdentifier.swift
//  BrowserCore
//
//  A compiled content rule list is named after its group and a digest of the JSON it came from:
//  `wb-blocklist-ads-0123456789abcdef`. A launch looks that name up and compiles only on a miss,
//  so unchanged lists cost no compile, and an updated list gets a new name instead of
//  overwriting the one live web views use. Old names of ours are removed once the new one is in.
//  After Eugene Zimin's AppleTVBrowser fork (`browser-content-blocker-<name>-<8 bytes>`).
//

import CryptoKit
import Foundation

public enum RuleListIdentifier {
    public static let prefix = "wb-blocklist-"
    /// The single list builds before this one compiled at every launch.
    public static let legacy = "wb-block-list"

    /// The SHA-256 of `data`, in lowercase hex.
    public static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// `wb-blocklist-<group>-<first 8 bytes of the digest>`. `digest` is hex, as from `sha256`.
    public static func make(group: String, digest: String) -> String {
        prefix + group + "-" + String(digest.lowercased().prefix(16))
    }

    /// The group an identifier of ours names, or nil for anyone else's.
    public static func group(of identifier: String) -> String? {
        guard identifier.hasPrefix(prefix) else { return nil }
        let rest = identifier.dropFirst(prefix.count)
        guard rest.count > 17, rest[rest.index(rest.endIndex, offsetBy: -17)] == "-" else { return nil }
        let digest = rest.suffix(16)
        guard digest.allSatisfy(\.isHexDigit) else { return nil }
        return String(rest.dropLast(17))
    }

    /// The identifiers in a store to remove: ours (and the legacy one) that are not in `keeping`.
    /// Anything else in the store is not ours to touch.
    public static func stale(_ identifiers: [String], keeping: Set<String>) -> [String] {
        identifiers.filter { ($0 == legacy || group(of: $0) != nil) && !keeping.contains($0) }.sorted()
    }

    /// The store's file name for a compiled list is this plus the identifier. WebKit compiles
    /// into a temporary file first (named from "ContentRuleList" too) and moves it into place,
    /// so a compile cut short by the app's end leaves that file behind.
    public static let compiledFilePrefix = "ContentRuleList-"

    /// The files in the store's folder to delete at launch, before anything compiles: all but
    /// compiled lists.
    public static func orphanFiles(inStore names: [String]) -> [String] {
        names.filter { !$0.hasPrefix(compiledFilePrefix) && !$0.hasPrefix(".") }.sorted()
    }

    /// The same for the app's temporary folder, where nothing but WebKit's compiles uses the name.
    public static func orphanFiles(inTemporary names: [String]) -> [String] {
        names.filter { $0.hasPrefix("ContentRuleList") }.sorted()
    }
}
