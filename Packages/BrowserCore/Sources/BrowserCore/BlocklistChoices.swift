//
//  BlocklistChoices.swift
//  BrowserCore
//
//  What the app keeps about the block lists in UserDefaults, in two parts. Which lists the user
//  switched away from their default is a profile's choice (`BlocklistChoices`, in the profile's
//  suite, within `DefaultsBudget.blocklistChoices`). The HTTP validators of lists fetched on the
//  device, how long each group took to compile here, and the lists waiting for a conversion
//  describe the device (`BlocklistState`, in the standard suite, within
//  `DefaultsBudget.blocklistState`): every profile uses the same fetched lists.
//

import Foundation

/// One profile's block list choices.
public struct BlocklistChoices: Codable, Equatable, Sendable {
    /// Lists switched away from their default: id to on or off.
    public private(set) var overrides: [String: Bool]

    public init(overrides: [String: Bool] = [:]) {
        self.overrides = overrides
    }

    public func isEnabled(_ list: Blocklist) -> Bool {
        overrides[list.id] ?? list.isDefault
    }

    public mutating func set(_ enabled: Bool, for list: Blocklist) {
        overrides[list.id] = enabled == list.isDefault ? nil : enabled
    }

    /// Whether the choices fit their share. Nothing is ever trimmed from them: a lost choice
    /// would silently turn a list back on or off, so a change that does not fit is refused.
    /// Every list of today's two catalogs switched away from its default takes about 3 KB.
    public func fits(_ share: DefaultsBudget.Share = DefaultsBudget.blocklistChoices) -> Bool {
        guard let size = try? JSONEncoder().encode(self).count else { return false }
        return size <= share.maxBytes && overrides.count <= share.maxItems
    }
}

/// The device's block list state, shared by every profile.
public struct BlocklistState: Codable, Equatable, Sendable {
    /// Lists fetched on the device.
    public var fetchStates: [String: ListFetchState]
    /// The last compile time of each group on this device, in seconds.
    public var compileSeconds: [String: Double]
    /// Lists fetched with new text that no group converted on this device has taken in yet.
    private var pending: Set<String>?

    public var unconvertedLists: Set<String> {
        get { pending ?? [] }
        set { pending = newValue.isEmpty ? nil : newValue }
    }

    public init(fetchStates: [String: ListFetchState] = [:], compileSeconds: [String: Double] = [:]) {
        self.fetchStates = fetchStates
        self.compileSeconds = compileSeconds
    }

    /// The state as it fits the share: past it, the fetch states of lists that no profile has on
    /// go first, then the oldest others (they only cost a full download next time), then the
    /// compile times.
    public func fitted(to share: DefaultsBudget.Share = DefaultsBudget.blocklistState, enabled: Set<String>)
        -> BlocklistState
    {
        var result = self
        func fits() -> Bool {
            guard let size = try? JSONEncoder().encode(result).count else { return false }
            return size <= share.maxBytes && result.fetchStates.count <= share.maxItems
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
