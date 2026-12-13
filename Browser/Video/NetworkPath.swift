//
//  NetworkPath.swift
//  Browser
//
//  Whether the Apple TV has a network, for the native player's recovery ladder: a video whose
//  connection dropped waits for the network to come back (`PlaybackRecovery.Step.waitForNetwork`)
//  instead of failing after AVFoundation's own 30 s
//  (docs/research/2026-12-13-player-error-recovery.md, gap 2). One monitor for the app, started
//  the first time it is asked.
//

import Foundation
import Network
import Synchronization

nonisolated final class NetworkPath: Sendable {
    static let shared = NetworkPath()

    private let monitor = NWPathMonitor()
    private let flag = Flag()

    private final class Flag: Sendable {
        let satisfied = Mutex(true)
    }

    private init() {
        Self.start(monitor, flag)
    }

    /// Network calls the handler on the monitor's own queue; it only writes the flag.
    private nonisolated static func start(_ monitor: NWPathMonitor, _ flag: Flag) {
        monitor.pathUpdateHandler = { path in
            flag.satisfied.withLock { $0 = path.status == .satisfied }
        }
        monitor.start(queue: DispatchQueue(label: "Browser.networkPath", qos: .utility))
    }

    /// The system has a usable path. True until the monitor's first answer says otherwise.
    var isSatisfied: Bool { flag.satisfied.withLock { $0 } }
}
