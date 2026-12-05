//
//  RemotePorts.swift
//  BrowserRemote
//
//  The ports the phone remote listens on (docs/remote.md, When the server runs): three in a row,
//  over TCP for the TV's page and its WebSocket and over UDP for the secure transport, the first
//  free one used.
//
//  Each TV draws its own base once and keeps it (`choose`), so two TVs with the same `.local` name
//  or the same private address in different homes give a phone two origins, not one shared
//  `localStorage` (docs/bugs/2026-12-05-same-name-tvs-share-a-page.md).
//
//  Simulators share the Mac's loopback, so two simulators running the app at once would fight
//  over one range: an app left running in one broke the secure transport's checks of another
//  agent's e2e run in the other (2026-11-10). `-WBRemotePortBase <n>`, or the same key in a pool
//  simulator's global defaults (`scripts/sim/pool.mts` writes it at each claim), moves every port
//  the remote opens to n, n + 1 and n + 2 (docs/testing.md#the-simulator-pool). A test launch
//  (`-WBPhoneRemoteSecret`) without it keeps 47801 to 47803, where the scripts look.
//

import Foundation

public enum RemotePorts {
    /// A test launch's ports when no base is given; every TV used them before it drew its own.
    public static let defaults: [UInt16] = [47_801, 47_802, 47_803]
    /// How many ports a range holds.
    public static let count = defaults.count
    #if !DISTRIBUTION
        /// The defaults key, and so the launch argument (`-WBRemotePortBase`).
        public static let key = "WBRemotePortBase"
    #endif
    /// The lowest base: ports below 1024 are the system's.
    public static let lowestBase = 1_024

    /// The bases a TV draws from, so its whole range lies in 20000 to 44999. Below 49152, where
    /// Darwin picks the source ports of outgoing connections: a busy outgoing socket must never
    /// push the TV off its port, because a new port is a new origin and every phone pairs again.
    /// Above the Apple TV's own service ports (3689, 5000, 7000, 7100) and every port the Fetch
    /// standard blocks (the highest is 10080). Clear of 47801 to 47803 and of every test range
    /// (the pool's bases from 47811, and 48000 to 48992 from a simulator's UDID).
    public static let tvBases = 20_000...(44_999 - count + 1)

    /// What one launch listens on, and what it changes first.
    public struct Choice: Equatable, Sendable {
        /// The ports to try in turn.
        public let ports: [UInt16]
        /// A newly drawn base to keep, or nil when nothing is to be stored.
        public let store: Int?
        /// Forget every paired phone, before the base is stored.
        public let forgetPhones: Bool
    }

    /// The ports for a launch, in this order:
    /// 1. A launch base (`-WBRemotePortBase`, never in a distribution build) wins and stores
    ///    nothing.
    /// 2. A test launch (`-WBPhoneRemoteSecret`), which reads and writes no stored pairing, keeps
    ///    `defaults` and stores nothing.
    /// 3. The TV's stored base.
    /// 4. With none, a base drawn from `tvBases`, to store. A TV that still has phones paired from
    ///    the days of 47801 forgets them once: their credentials sit in the shared 47801 origin on
    ///    every paired phone, where a TV with the same name can still read them, and the new port is
    ///    a new origin with empty storage, so each phone scans again anyway. The caller forgets them
    ///    before it stores the base, so a kill in between never leaves old credentials alive behind
    ///    a stored base.
    public static func choose<G: RandomNumberGenerator>(
        launchBase: Int?, testLaunch: Bool, storedBase: Int?, hasStoredPhones: Bool, using generator: inout G
    ) -> Choice {
        if let launchBase { return Choice(ports: ports(base: launchBase), store: nil, forgetPhones: false) }
        if testLaunch { return Choice(ports: defaults, store: nil, forgetPhones: false) }
        if let storedBase, tvBases.contains(storedBase) {
            return Choice(ports: ports(base: storedBase), store: nil, forgetPhones: false)
        }
        let base = Int.random(in: tvBases, using: &generator)
        return Choice(ports: ports(base: base), store: base, forgetPhones: hasStoredPhones)
    }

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
