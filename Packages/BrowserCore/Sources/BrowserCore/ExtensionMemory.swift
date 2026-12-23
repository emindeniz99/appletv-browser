//
//  ExtensionMemory.swift
//  BrowserCore
//
//  What extensions store that never reaches the disk: `storage.session`, and everything a private
//  tab's content script writes, kept over the stored values. It belongs to one profile and one
//  private session, so it says when each part ends. The keys are an extension's id, the same in
//  every profile, and until 2026-12-22 nothing cleared them: one person's private browsing could
//  reach another person's profile through an extension both had
//  (docs/bugs/2026-12-22-extension-memory-values-survive-profile-switch.md).
//

import Foundation

public struct ExtensionMemory: Sendable {
    /// By extension: what normal tabs, the background and the extension's pages put in `session`.
    private var session: [String: [String: String]] = [:]
    /// By extension: what private tabs wrote, by "<area>:<key>"; nil for a key they removed.
    private var privateValues: [String: [String: String?]] = [:]

    public init() {}

    /// An area's values as a tab reads them: `session` kept here or `stored`, with what private
    /// tabs wrote on top for a private tab.
    public func values(_ id: String, area: String, stored: [String: String], isPrivate: Bool) -> [String: String] {
        var values = area == "session" ? session[id] ?? [:] : stored
        guard isPrivate else { return values }
        let prefix = area + ":"
        for (key, value) in privateValues[id] ?? [:] where key.hasPrefix(prefix) {
            values[String(key.dropFirst(prefix.count))] = value
        }
        return values
    }

    /// Whether a write from here stays in memory: anything from a private tab, and `session`.
    public static func keeps(area: String, isPrivate: Bool) -> Bool { isPrivate || area == "session" }

    /// Sets `key`, or removes it with a nil `value`. False when `session` is over its budget.
    public mutating func write(_ id: String, area: String, key: String, value: String?, isPrivate: Bool) -> Bool {
        if area == "session", let value {
            let current = values(id, area: area, stored: [:], isPrivate: isPrivate)
            guard ScriptStorageBudget.allows(setting: key, to: value, in: current) else { return false }
        }
        if isPrivate {
            privateValues[id, default: [:]][area + ":" + key] = .some(value)
        } else {
            session[id, default: [:]][key] = value
        }
        return true
    }

    /// Which of the changed `keys` a listener hears of (`storage.onChanged`): a value goes only where
    /// `values` shows it. A private tab's change reaches private tabs alone; the background and normal
    /// tabs live on after the private session and may keep what they hear
    /// (docs/bugs/2026-12-23-extension-hears-what-a-private-tab-stored.md). A private tab does not hear
    /// of a key that private tabs wrote over, since it goes on reading theirs.
    public func heard(
        _ id: String, area: String, keys: some Sequence<String>, fromPrivate: Bool, isPrivate: Bool
    ) -> Set<String> {
        if fromPrivate { return isPrivate ? Set(keys) : [] }
        guard isPrivate, let own = privateValues[id] else { return Set(keys) }
        return Set(keys.filter { own[area + ":" + $0] == nil })
    }

    /// The last private tab closed.
    public mutating func endPrivateTabs() { privateValues = [:] }

    /// Another profile opens.
    public mutating func endProfile() { self = ExtensionMemory() }

    /// The extension was deleted: installed again, it starts with nothing.
    public mutating func forget(_ id: String) {
        session[id] = nil
        privateValues[id] = nil
    }
}
