//
//  RemotePorts.swift
//  BrowserRemote
//
//  The ports the phone remote listens on (docs/remote.md, When the server runs): three in a row,
//  over TCP for the TV's page and its WebSocket and over UDP for the secure transport, the first
//  free one used. 47801 to 47803 unless a launch names another base.
//
//  Simulators share the Mac's loopback, so two simulators running the app at once would fight
//  over one range: an app left running in one broke the secure transport's checks of another
//  agent's e2e run in the other (2026-11-10). `-WBRemotePortBase <n>`, or the same key in a pool
//  simulator's global defaults (`scripts/sim/pool.mts` writes it at each claim), moves every port
//  the remote opens to n, n + 1 and n + 2 (docs/testing.md#the-simulator-pool). Without it nothing
//  changes, so the TV and the phones paired with it keep 47801.
//

import Foundation

public enum RemotePorts {
    /// The ports tried in turn when no base is given.
    public static let defaults: [UInt16] = [47_801, 47_802, 47_803]
    /// How many ports a range holds.
    public static let count = defaults.count
    #if !DISTRIBUTION
        /// The defaults key, and so the launch argument (`-WBRemotePortBase`).
        public static let key = "WBRemotePortBase"
    #endif
    /// The lowest base: ports below 1024 are the system's.
    public static let lowestBase = 1_024

    /// `base`, `base + 1` and `base + 2`, or the defaults for nil or a base whose range would not
    /// fit (below 1024, or past 65535).
    public static func ports(base: Int?) -> [UInt16] {
        guard let base, bases.contains(base) else { return defaults }
        return (0..<count).map { UInt16(base + $0) }
    }

    /// The bases whose whole range is a port a user's app may open.
    static let bases = lowestBase...(Int(UInt16.max) - count + 1)

    /// The base a launch gives, as `UserDefaults` reads it: a launch argument comes as a string,
    /// a value written with `defaults write -int` as a number. Anything else, or a base out of
    /// range, is nil.
    public static func base(_ value: Any?) -> Int? {
        let number: Int?
        switch value {
        case let text as String: number = Int(text.trimmingCharacters(in: .whitespaces))
        case let value as NSNumber where CFGetTypeID(value) != CFBooleanGetTypeID():
            number = value.doubleValue == value.doubleValue.rounded() ? value.intValue : nil
        default: number = nil
        }
        guard let number, bases.contains(number) else { return nil }
        return number
    }
}
