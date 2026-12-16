import Foundation
import Testing

@testable import BrowserRemote

/// A paired phone is not the profile's owner: each session to a profile with a PIN types it on
/// its own phone first (owner, 2026-11-08), unless the TV has that profile open with its PIN typed
/// in this run (owner, 2026-12-17).
@Suite struct SessionLocksTests {
    @Test("Every session is locked while the profile has a PIN; unlocking one leaves the others locked")
    func perSession() {
        var locks = SessionLocks()
        #expect(!locks.isLocked(1), "a profile without a PIN locks nothing")
        locks.set(required: true, relock: true)
        #expect(locks.isLocked(1) && locks.isLocked(2))
        locks.unlock(1)
        #expect(!locks.isLocked(1) && locks.isLocked(2))
        locks.forget(1)
        #expect(locks.isLocked(1), "a closed session's unlock does not carry to the next one with its id")
    }

    @Test("A switch, Lock After or the TV's sleep locks every session again; a profile without a PIN frees them")
    func relock() {
        var locks = SessionLocks()
        locks.set(required: true, relock: true)
        locks.unlock(1)
        locks.set(required: true, relock: false)
        #expect(!locks.isLocked(1), "a refresh that relocks nothing keeps the unlock")
        locks.set(required: true, relock: true)
        #expect(locks.isLocked(1))
        locks.unlock(1)
        locks.set(required: false, relock: false)
        #expect(!locks.isLocked(1) && !locks.isLocked(2))
        locks.set(required: true, relock: false)
        #expect(locks.isLocked(1), "back to a PIN profile: the old unlock is gone")
        locks.unlock(7)
        locks.set(required: false, relock: false)
        locks.unlock(7)
        locks.set(required: true, relock: false)
        #expect(locks.isLocked(7), "an unlock while no PIN is required counts for nothing later")
    }

    // The owner typed Kids' PIN on the TV and the paired phone asked for it again a second later
    // (first-time walkthrough, 2026-12-16, finding 9). One PIN now (owner, 2026-12-17): while the TV
    // has the profile open with its PIN, a paired phone asks for nothing; once the TV locks, it asks.
    @Test("While the TV has the profile open with its PIN, a paired phone's session asks for nothing")
    func tvUnlockOpensPairedPhones() {
        var locks = SessionLocks()
        locks.set(required: true, relock: true)
        #expect(locks.isLocked(1, phone: "kitchen"), "before the TV took the PIN")
        locks.set(required: true, relock: true, tvUnlocked: true)
        #expect(!locks.isLocked(1, phone: "kitchen") && !locks.isLocked(2, phone: "sofa"))
        #expect(!locks.isLocked(9, phone: "sofa"), "a session that opens later rides on it too")
        #expect(locks.isLocked(3), "a session whose phone is not known yet is no paired phone: still locked")
    }

    @Test("When the TV locks again (Lock After, a switch, a relaunch), every phone that rode on it asks again")
    func tvLockAsksAgain() {
        var locks = SessionLocks()
        locks.set(required: true, relock: true, tvUnlocked: true)
        #expect(!locks.isLocked(1, phone: "kitchen"))
        // Lock After and the TV's sleep relock; the TV is no longer open with the PIN.
        locks.set(required: true, relock: true)
        #expect(locks.isLocked(1, phone: "kitchen"), "the TV locked: the phone asks again")
        // A refresh that says nothing of the TV's unlock ends it too: only the app says it holds.
        locks.set(required: true, relock: false, tvUnlocked: true)
        locks.set(required: true, relock: false)
        #expect(locks.isLocked(1, phone: "kitchen"))
        // A session that typed the PIN itself keeps its own unlock until a relock, as before.
        locks.unlock(4)
        locks.set(required: true, relock: false, tvUnlocked: false)
        #expect(!locks.isLocked(4, phone: "kitchen"))
        locks.set(required: true, relock: true)
        #expect(locks.isLocked(4, phone: "kitchen"))
        // A profile without a PIN: the TV's unlock means nothing, and a PIN profile later asks.
        locks.set(required: false, relock: false, tvUnlocked: true)
        locks.set(required: true, relock: false)
        #expect(locks.isLocked(1, phone: "kitchen"))
        // A relaunch starts with a new SessionLocks: locked until the TV takes the PIN again.
        var relaunched = SessionLocks()
        relaunched.set(required: true, relock: true)
        #expect(relaunched.isLocked(1, phone: "kitchen"))
    }

    @Test("Only the test phone of a test launch skips the lock")
    func exemption() {
        var locks = SessionLocks()
        locks.set(required: true, relock: true)
        locks.exemptPhone = "test"
        #expect(!locks.isLocked(1, phone: "test"))
        #expect(locks.isLocked(2, phone: "kitchen"))
        #expect(locks.isLocked(3), "a session whose phone is not known yet is locked")
    }

    @Test("A locked session may send its own PIN keys and the keepalive, nothing else")
    func gate() {
        #expect(SessionLocks.gate(.pin(.digit(3))) == .sessionPIN(.digit(3)))
        #expect(SessionLocks.gate(.pin(.cancel)) == .sessionPIN(.cancel))
        #expect(SessionLocks.gate(.keepAlive) == .keepAlive)
        for command: RemoteCommand in [
            .newTab, .click, .move(dx: 1, dy: 1), .profile("0a1b2c3d"), .button(.back), .button(.select),
            .control(screen: 1, index: 0), .open(text: "example.com", newTab: true),
        ] {
            #expect(SessionLocks.gate(command) == nil, "\(command) from a locked session")
        }
    }

    @Test("The locked state names the profile and its pad, and carries nothing of its pages")
    func lockedState() throws {
        let profile = RemoteState.Profile(id: "0a1b2c3d", name: "Kids", symbol: "star.fill", color: "#B3261E")
        let state = RemoteState.sessionLocked(
            profile: profile, pin: RemoteState.PinPad(profile: "Kids", digits: 2, step: .current))
        let message = state.message
        #expect(message["phoneLocked"] as? Bool == true)
        #expect(message["page"] == nil && message["media"] == nil && message["site"] == nil && message["screen"] == nil)
        #expect((message["tabs"] as? [Any])?.isEmpty == true && (message["favorites"] as? [Any])?.isEmpty == true)
        #expect((message["profiles"] as? [Any])?.isEmpty == true, "no list of profiles to switch to")
        let pin = try #require(message["pin"] as? [String: any Sendable])
        #expect(pin["digits"] as? Int == 2 && pin["profile"] as? String == "Kids")
    }
}
