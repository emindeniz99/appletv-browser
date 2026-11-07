//
//  BlocklistChoices.swift
//  BrowserCore
//
//  What the app keeps about the block lists in UserDefaults: which lists the user switched away
//  from their default, the HTTP validators of lists fetched on the device, and how long each
//  group took to compile here. All of it fits `DefaultsBudget.blocklistState`.
//

import Foundation

public struct BlocklistChoices: Codable, Equatable, Sendable {
    /// Lists switched away from their default: id to on or off.
    public private(set) var overrides: [String: Bool]
    /// Lists fetched on the device.
    public var fetchStates: [String: ListFetchState]
    /// The last compile time of each group on this device, in seconds.
    public var compileSeconds: [String: Double]
    /// Lists fetched with new text that no group converted on this device has taken in yet.
    /// Optional only so choices saved before it existed still decode.
    private var pending: Set<String>?

    public var unconvertedLists: Set<String> {
        get { pending ?? [] }
        set { pending = newValue.isEmpty ? nil : newValue }
    }

    public init(
        overrides: [String: Bool] = [:], fetchStates: [String: ListFetchState] = [:],
        compileSeconds: [String: Double] = [:]
    ) {
        self.overrides = overrides
        self.fetchStates = fetchStates
        self.compileSeconds = compileSeconds
    }

    public func isEnabled(_ list: Blocklist) -> Bool {
        overrides[list.id] ?? list.isDefault
    }

    public mutating func set(_ enabled: Bool, for list: Blocklist) {
        overrides[list.id] = enabled == list.isDefault ? nil : enabled
    }

    /// The choices as they fit the share: past it, the fetch states of lists that are off go
    /// first, then the oldest others (they only cost a full download next time), then the
    /// compile times. The user's on and off choices always stay; 120 of them take about 3 KB.
    public func fitted(to share: DefaultsBudget.Share = DefaultsBudget.blocklistState, enabled: Set<String>)
        -> BlocklistChoices
    {
        var result = self
        func fits() -> Bool {
            guard let size = try? JSONEncoder().encode(result).count else { return false }
            return size <= share.maxBytes && result.overrides.count + result.fetchStates.count <= share.maxItems
        }
        let byAge = result.fetchStates.keys.sorted { a, b in
            let (enabledA, enabledB) = (enabled.contains(a), enabled.contains(b))
            if enabledA != enabledB { return !enabledA }
            let (dateA, dateB) = (result.fetchStates[a]?.lastSuccess, result.fetchStates[b]?.lastSuccess)
            return (dateA ?? .distantPast, a) < (dateB ?? .distantPast, b)
        }
        for id in byAge where !fits() { result.fetchStates[id] = nil }
        if !fits() { result.compileSeconds = [:] }
        return result
    }
}
