//
//  ProfileRelaunch.swift
//  BrowserCore
//
//  A recent unlock survives a relaunch (docs/design/profiles.md, Coming back). tvOS often ends an
//  app in the background, and before this every cold launch of a profile with a PIN asked for it,
//  even a minute after it was typed. Now the app keeps a stamp of the last moment the profile was
//  open and unlocked (its PIN right, the profile open, or the app leaving the front with it
//  unlocked), in the profile's PIN item in the Keychain (`PINRecord.unlocked`). At launch the
//  profile opens without its PIN only when that stamp is within Lock After, the Apple TV has not
//  restarted since, and it has not slept.
//
//  tvOS tells an app nothing about a restart or a sleep: the app only goes to the background.
//  Two documented clocks tell afterwards. `mach_continuous_time` runs on while the device sleeps
//  and starts again from zero at a restart; `systemUptime` stops while it sleeps. Same boot: the
//  continuous clock moved as far as the wall clock (a minute either way allows for the clock being
//  set). The difference between the continuous clock and the uptime is time asleep. The boot
//  session id (`kern.bootsessionuuid`) is not used: it was never API, and iOS 18 stopped
//  answering it.
//

import Darwin
import Foundation

/// One moment on the three clocks.
public struct UnlockStamp: Codable, Equatable, Sendable {
    public var wall: Date
    /// Seconds on `mach_continuous_time`: runs while the TV sleeps, starts again at a restart.
    public var running: TimeInterval
    /// Seconds on `mach_absolute_time`, the clock of `systemUptime`: stops while the TV sleeps.
    public var awake: TimeInterval

    public init(wall: Date, running: TimeInterval, awake: TimeInterval) {
        self.wall = wall
        self.running = running
        self.awake = awake
    }

    /// Now, on the device's clocks.
    public static func now() -> UnlockStamp {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        let seconds = { (ticks: UInt64) in Double(ticks) * Double(timebase.numer) / Double(timebase.denom) / 1e9 }
        // The uptime first: the continuous clock read after it is never behind it, however long the
        // thread waits between the two reads. Read the other way round, a wait longer than the time
        // the device slept puts `awake` ahead of `running`.
        let awake = seconds(mach_absolute_time())
        let running = seconds(mach_continuous_time())
        return UnlockStamp(wall: Date(), running: running, awake: awake)
    }

    /// Whether this moment and `earlier` are on one boot, so the continuous clock times what lies
    /// between them: it moved forward, and as far as the wall clock (`ProfileRelaunch.clockTolerance`
    /// either way allows for the clock being set). A restart parts the two by at least the uptime
    /// at `earlier`; a clock set by more than the tolerance counts as one too.
    public func isSameBoot(as earlier: UnlockStamp) -> Bool {
        let running = running - earlier.running
        let awake = awake - earlier.awake
        let wall = wall.timeIntervalSince(earlier.wall)
        return running.isFinite && awake.isFinite && wall.isFinite && running >= 0 && awake >= 0
            && abs(wall - running) < ProfileRelaunch.clockTolerance
    }

    /// Seconds the device slept from `earlier` to this moment: the continuous clock ran on while
    /// the uptime stood still. Meaningful only on one boot.
    public func asleep(since earlier: UnlockStamp) -> TimeInterval {
        (running - earlier.running) - (awake - earlier.awake)
    }

    private enum CodingKeys: String, CodingKey {
        case wall = "w"
        case running = "r"
        case awake = "a"
    }
}

public enum ProfileRelaunch {
    /// Why a launch asks for the PIN after all.
    public enum Reason: Equatable, Sendable {
        /// No stamp: the PIN was not typed since it was set, or the profile locked.
        case noUnlock
        /// The Apple TV restarted since, or the clocks disagree, which counts as one.
        case restarted
        /// The Apple TV slept since.
        case slept
        /// Longer ago than Lock After.
        case lockAfter
    }

    /// How far the continuous clock and the wall clock may part on one boot before the launch
    /// counts as after a restart. A restart parts them by the uptime at the stamp plus the time
    /// the TV was off, well over a minute: the app cannot be open and unlocked sooner after a boot.
    public static let clockTolerance: TimeInterval = 60

    /// Nil when the profile may open without its PIN, else why not. `scale` and `testLimit` are a
    /// test launch's time scale and `-WBProfileLockSeconds`, as for `ProfileLock`. Never still
    /// opens after any time, but not after a restart or a sleep.
    public static func reason(
        stamp: UnlockStamp?, now: UnlockStamp, lockAfter: LockAfter, scale: Double = 1,
        testLimit: TimeInterval? = nil
    ) -> Reason? {
        guard let stamp else { return .noUnlock }
        guard now.isSameBoot(as: stamp) else { return .restarted }
        let running = now.running - stamp.running
        if ProfileLock.slept(from: stamp, to: now) { return .slept }
        if let limit = lockAfter.seconds, running >= limit * scale { return .lockAfter }
        if let testLimit, running >= testLimit { return .lockAfter }
        return nil
    }
}
