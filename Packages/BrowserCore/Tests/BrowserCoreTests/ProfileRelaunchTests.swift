import Foundation
import Testing

@testable import BrowserCore

/// A cold launch honours Lock After (docs/design/profiles.md, Coming back): tvOS ends background
/// apps often, so a launch that always asked made the PIN the most common screen. But a recent
/// unlock is no excuse after the Apple TV restarted or slept, which tvOS never tells the app: the
/// clocks are the only witness, so these tests drive them.
@Suite struct ProfileRelaunchTests {
    /// Unlocked 10 minutes into a boot.
    private let unlocked = UnlockStamp(
        wall: Date(timeIntervalSinceReferenceDate: 784_000_000), running: 600, awake: 600)

    /// `minutes` later on every clock, `asleep` minutes of them asleep.
    private func later(_ minutes: Double, asleep: Double = 0) -> UnlockStamp {
        UnlockStamp(
            wall: unlocked.wall + minutes * 60, running: unlocked.running + minutes * 60,
            awake: unlocked.awake + (minutes - asleep) * 60)
    }

    private func reason(_ now: UnlockStamp, _ lockAfter: LockAfter = .thirtyMinutes, scale: Double = 1)
        -> ProfileRelaunch.Reason?
    {
        ProfileRelaunch.reason(stamp: unlocked, now: now, lockAfter: lockAfter, scale: scale)
    }

    @Test("Within Lock After the profile opens without its PIN; from Lock After on it asks")
    func window() {
        #expect(reason(later(5)) == nil, "5 minutes after the PIN, 30 minutes allowed")
        #expect(reason(later(29.9)) == nil)
        #expect(reason(later(30)) == .lockAfter, "the same edge as on a return from the background")
        #expect(reason(later(4), .fiveMinutes) == nil)
        #expect(reason(later(5), .fiveMinutes) == .lockAfter)
        #expect(reason(later(239), .fourHours) == nil)
        #expect(reason(later(240), .fourHours) == .lockAfter)
    }

    @Test("Never keeps its meaning: any time later opens, but not after a restart or a sleep")
    func never() {
        #expect(reason(later(60 * 24 * 7), .never) == nil, "a week later, still the same boot, awake")
        #expect(reason(later(60, asleep: 30), .never) == .slept)
        let rebooted = UnlockStamp(wall: unlocked.wall + 3600, running: 300, awake: 300)
        #expect(reason(rebooted, .never) == .restarted)
    }

    @Test("After the Apple TV restarted it always asks, however the new boot's clocks fall")
    func restart() {
        // Restarted 2 minutes after the unlock and launched 3 minutes into the new boot: the
        // continuous clock started again below the stamp.
        #expect(reason(UnlockStamp(wall: unlocked.wall + 300, running: 180, awake: 180)) == .restarted)
        // Launched long into the new boot: the continuous clock is past the stamp again, but it
        // moved far less than the wall clock.
        #expect(reason(UnlockStamp(wall: unlocked.wall + 1200, running: 1100, awake: 1100)) == .restarted)
        // Same boot, the wall clock set by under a minute: no restart.
        var adjusted = later(10)
        adjusted.wall += 50
        #expect(reason(adjusted) == nil)
        // A clock set back an hour cannot be told from a restart: it asks.
        adjusted.wall -= 3700
        #expect(reason(adjusted) == .restarted)
    }

    @Test("After the Apple TV slept it asks, even within Lock After")
    func sleep() {
        #expect(reason(later(10, asleep: 5)) == .slept, "5 of 10 minutes asleep")
        #expect(reason(later(10, asleep: 0.9)) == nil, "under the minute that tells a sleep apart")
        #expect(reason(later(10, asleep: 1)) == .slept)
    }

    @Test("No stamp, or one that makes no sense, asks")
    func noStamp() {
        #expect(ProfileRelaunch.reason(stamp: nil, now: later(1), lockAfter: .never) == .noUnlock)
        var broken = later(1)
        broken.running = .nan
        #expect(reason(broken) == .restarted)
        // Uptime going back on the same continuous clock is impossible on one boot.
        #expect(reason(UnlockStamp(wall: unlocked.wall + 60, running: 660, awake: 10)) == .restarted)
    }

    @Test("A return from the background and a cold launch after the same sleep both ask, for every Lock After")
    func sleepAsksBothWays() {
        // tvOS may end the app while the TV sleeps or keep it: which one happens must not decide
        // whether the PIN is asked (owner, 2026-11-15).
        for after in LockAfter.allCases {
            let slept = later(10, asleep: 5)
            #expect(reason(slept, after) == .slept, "\(after): the launch")
            #expect(
                ProfileLock.locksOnReturn(hasPIN: true, lockAfter: after, left: unlocked, now: slept),
                "\(after): the return")
        }
    }

    @Test("A test launch's time scale and -WBProfileLockSeconds shorten Lock After, never the sleep gap")
    func testLaunches() {
        #expect(reason(later(7.4), scale: 0.25) == nil && reason(later(7.5), scale: 0.25) == .lockAfter)
        #expect(
            ProfileRelaunch.reason(stamp: unlocked, now: later(0.05), lockAfter: .never, testLimit: 2) == .lockAfter,
            "3 s against a 2 s test limit")
        #expect(ProfileRelaunch.reason(stamp: unlocked, now: later(0.02), lockAfter: .never, testLimit: 2) == nil)
        #expect(reason(later(10, asleep: 0.5), scale: 0.01) == .lockAfter, "30 s asleep is still no sleep")
    }

    @Test("The launch opens a profile with a PIN only while its unlock holds; Ask at Launch still asks")
    func launch() {
        var profiles = ProfileList(defaultName: "Me")
        _ = profiles.add(name: "Kids", id: "00000001")
        profiles.setHasPIN(true, for: "00000001")
        let holds: (String) -> Bool = { $0 == "00000001" }
        #expect(
            ProfileLaunch.choice(list: profiles, last: "00000001", askAtLaunch: false, stillUnlocked: holds)
                == .open("00000001"))
        #expect(
            ProfileLaunch.choice(list: profiles, last: "00000001", askAtLaunch: false) == .picker(focus: "00000001"),
            "no unlock that holds: the PIN")
        #expect(
            ProfileLaunch.choice(list: profiles, last: "00000001", askAtLaunch: true, stillUnlocked: holds)
                == .picker(focus: "00000001"), "Ask at Launch is the picker, whoever unlocked last")
        // Another profile's unlock opens nothing: the default profile here has a PIN too.
        profiles.setHasPIN(true, for: Profile.defaultID)
        #expect(
            ProfileLaunch.choice(list: profiles, last: nil, askAtLaunch: false, stillUnlocked: holds)
                == .picker(focus: Profile.defaultID))
    }

    @Test("The stamp lives in the PIN's Keychain item and survives its round trip; a new PIN has none")
    func stored() throws {
        var record = try #require(PINRecord.make(pin: "1234"))
        #expect(record.unlocked == nil, "a new PIN starts without an unlock")
        record.unlocked = later(1)
        let decoded = try #require(PINRecord.decoded(record.encoded()))
        #expect(decoded == record)
        #expect(decoded.matches("1234"))
        // A damaged stamp drops only the stamp: the verifier still reads, so the PIN still asks.
        let data = try #require(record.encoded())
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["u"] = ["w": "not a date"]
        let changed = try JSONSerialization.data(withJSONObject: object)
        let damaged = try #require(PINRecord.decoded(changed))
        #expect(damaged.unlocked == nil && damaged.matches("1234"))
    }

    @Test("The device's clocks: the continuous one is never behind the uptime")
    func clocks() {
        // The uptime read on both sides, not a bound on the gap: a starved test can sit for seconds
        // between two reads, and the stamp must still fall between them.
        let before = ProcessInfo.processInfo.systemUptime
        let now = UnlockStamp.now()
        let after = ProcessInfo.processInfo.systemUptime
        #expect(now.running >= now.awake - 0.001)
        #expect(now.awake > 0 && now.awake >= before - 0.001 && now.awake <= after + 0.001)
    }
}
