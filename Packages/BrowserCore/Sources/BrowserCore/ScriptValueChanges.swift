//
//  ScriptValueChanges.swift
//  BrowserCore
//
//  The values userscripts set, waiting to be told to the same script in other tabs
//  (`UserscriptHost.broadcast`): sent together on the next turn of the main queue. Each tab's changes
//  stay apart. Until 2026-12-23 they were kept by script alone, so a normal and a private tab that
//  both set a value in one turn went out as one change of whichever came first, and a private tab's
//  value reached normal tabs (docs/bugs/2026-12-23-extension-hears-what-a-private-tab-stored.md).
//

public struct ScriptValueChanges<Tab: Hashable> {
    /// What one tab's run of a script set, by key; nil for a value it deleted.
    public struct Change {
        public let script: String
        public let source: Tab
        public let isPrivate: Bool
        public fileprivate(set) var values: [String: String?]

        /// Whether the script in tab `tab` hears of it: not where it came from, and a private tab's
        /// change only in private tabs, since nothing of it was stored; a normal one's only in normal
        /// tabs.
        public func reaches(_ tab: Tab, isPrivate: Bool) -> Bool { tab != source && isPrivate == self.isPrivate }
    }

    private var changes: [Change] = []

    public init() {}

    public var isEmpty: Bool { changes.isEmpty }

    public mutating func add(_ script: String, key: String, value: String?, from source: Tab, isPrivate: Bool) {
        if let index = changes.firstIndex(where: { $0.script == script && $0.source == source }) {
            changes[index].values[key] = .some(value)
        } else {
            changes.append(
                Change(script: script, source: source, isPrivate: isPrivate, values: [key: value]))
        }
    }

    /// What waits, in the order each tab began, and nothing waits any more.
    public mutating func take() -> [Change] {
        defer { changes = [] }
        return changes
    }
}
