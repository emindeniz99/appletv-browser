import Foundation
import Testing

@testable import BrowserCore

/// Add Profile takes a PIN or a pattern before the profile exists (candidate C62). What it keeps
/// until the add must not be the digits, and the add must never leave the lock and the profile
/// apart: a profile listed without the lock chosen for it is open to anyone, and a lock written
/// for an id the add refused is a Keychain item nothing deletes.
@Suite struct NewProfileLockTests {
    private let kids = Profile(id: "a1b2c3d4", name: "Kids", avatar: ProfileAvatar(symbol: 2, color: 3))

    @Test("A PIN typed twice is kept as its verifier, which takes that PIN and no other")
    func keepsTheVerifier() throws {
        var lock = NewProfileLock()
        #expect(lock.kind == nil)
        let kept1 = lock.set("2580", kind: .pin)
        #expect(kept1)
        let record = try #require(lock.record)
        #expect(lock.kind == .pin)
        #expect(record.matches("2580"))
        #expect(!record.matches("2581"))
    }

    @Test("A pattern keeps its kind and length, so the rows offer Change Pattern and the pad has its dots")
    func keepsAPattern() throws {
        var lock = NewProfileLock()
        let kept2 = lock.set("UDLRU", kind: .pattern)
        #expect(kept2)
        let record = try #require(lock.record)
        #expect(lock.kind == .pattern)
        #expect(record.length == 5)
        #expect(record.matches("UDLRU"))
    }

    @Test("Choosing again replaces the lock; something that is no lock keeps the one before")
    func replaces() throws {
        var lock = NewProfileLock()
        let kept3 = lock.set("1111", kind: .pin)
        #expect(kept3)
        let kept4 = lock.set("UUDD", kind: .pattern)
        #expect(kept4)
        #expect(lock.kind == .pattern)
        let kept5 = lock.set("12", kind: .pin)
        #expect(!kept5)
        let record = try #require(lock.record)
        #expect(record.matches("UUDD"))
    }

    @Test("Remove drops the lock: the profile is added without one")
    func remove() {
        var lock = NewProfileLock()
        let kept6 = lock.set("1111", kind: .pin)
        #expect(kept6)
        lock.remove()
        #expect(lock.record == nil)
        var written = 0
        let outcome = lock.add(
            { .success(kids) },
            write: { _, _ in
                written += 1
                return true
            })
        #expect(outcome == .added(kids))
        #expect(written == 0)
    }

    @Test("The lock is written for the id the add gave, after the add")
    func writesAfterTheAdd() throws {
        var lock = NewProfileLock()
        let kept7 = lock.set("2580", kind: .pin)
        #expect(kept7)
        var steps: [String] = []
        let outcome = lock.add(
            {
                steps.append("add")
                return .success(kids)
            },
            write: { record, id in
                steps.append("write \(id)")
                return record.matches("2580")
            })
        #expect(outcome == .added(kids))
        #expect(steps == ["add", "write a1b2c3d4"])
    }

    @Test("A refused add writes no lock, so no Keychain item waits for an id no profile has")
    func refusedAddWritesNothing() {
        var lock = NewProfileLock()
        let kept8 = lock.set("2580", kind: .pin)
        #expect(kept8)
        var written = 0
        let outcome = lock.add(
            { .failure(.name(.taken)) },
            write: { _, _ in
                written += 1
                return true
            })
        #expect(outcome == .refused(.name(.taken)))
        #expect(written == 0)
    }

    @Test("A lock the Keychain refused is reported, not dropped: the person chose a lock and has none")
    func failedWriteIsReported() {
        var lock = NewProfileLock()
        let kept9 = lock.set("2580", kind: .pin)
        #expect(kept9)
        #expect(lock.add({ .success(kids) }, write: { _, _ in false }) == .addedWithoutLock(kids))
    }
}
