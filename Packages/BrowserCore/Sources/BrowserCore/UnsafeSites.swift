//
//  UnsafeSites.swift
//  BrowserCore
//
//  Block Malware & Phishing Sites, in Settings > General > Ad Blocking: one switch for the lists
//  of malware and phishing sites (docs/research/2026-12-17-malware-phishing-lists.md). It keeps
//  no value of its own. It reads and writes the profile's choices of its lists, so each list keeps
//  its own switch below it, a list turned on or off by hand stays as it was until the switch is
//  pressed, and nothing else in the choices changes.
//

import Foundation

public enum UnsafeSites {
    /// uBlock's badware list, malware-filter's online URLhaus list and its phishing list, all
    /// defaults (`BlocklistCatalog.defaults`).
    public static let listIDs = ["ublock-badware", "urlhaus-1", "curben-phishing"]

    /// How often its lists are fetched when they carry no `! Expires:` line: phishing sites come
    /// and go within days, where the default interval is 4 (`BlocklistRefresh.defaultInterval`).
    /// A list's own `Expires` still wins (`BlocklistRefresh.decide`).
    public static let refreshInterval: TimeInterval = 86_400

    /// Its lists among `lists`, in the order `listIDs` names them.
    public static func lists(among lists: [Blocklist]) -> [Blocklist] {
        listIDs.compactMap { id in lists.first { $0.id == id } }
    }
}

extension BlocklistChoices {
    /// Whether Block Malware & Phishing Sites shows on: every one of its lists is on. With one
    /// turned off by hand it shows off, and pressing it turns them all on.
    public func blocksUnsafeSites(among lists: [Blocklist]) -> Bool {
        let own = UnsafeSites.lists(among: lists)
        return !own.isEmpty && own.allSatisfy(isEnabled)
    }

    /// Turns every list of Block Malware & Phishing Sites on or off, and nothing else.
    public mutating func setBlocksUnsafeSites(_ enabled: Bool, among lists: [Blocklist]) {
        for list in UnsafeSites.lists(among: lists) { set(enabled, for: list) }
    }
}
