import Foundation
import Testing

@testable import BrowserCore

/// Recently Deleted (owner, 2026-11-14): the Apple TV where a profile was deleted keeps its data
/// for 30 days, so a deletion by mistake, or by a child, can be undone; the kept data counts
/// against the TV's storage, and the oldest deleted profile goes first when room runs out.
@Suite struct RecentlyDeletedTests {
    private static let day = 86_400

    private func profile(_ id: String, _ name: String, pin: Bool = false) -> Profile {
        Profile(id: id, name: name, avatar: ProfileAvatar(symbol: 1, color: 2), hasPIN: pin)
    }

    private func list(_ names: String...) -> ProfileList {
        var list = ProfileList(defaultName: "Me")
        for (index, name) in names.enumerated() { _ = list.add(name: name, id: String(format: "%08x", index + 1)) }
        return list
    }

    @Test("A deleted profile is kept 30 days, then its data goes for good")
    func thirtyDays() {
        var deleted = RecentlyDeleted()
        deleted.add(profile("0000000a", "Kids"), at: 1_000)
        let almost = 1_000 + 30 * Self.day - 1
        #expect(deleted.expired(now: almost).isEmpty, "a day short of 30 is still restorable")
        #expect(deleted.entries[0].daysLeft(now: almost) == 1)
        #expect(deleted.expired(now: 1_000 + 30 * Self.day) == ["0000000a"])
        #expect(deleted.entries[0].daysLeft(now: 1_000) == 30)
    }

    @Test("The default profile and Guest are never kept: they are never deleted")
    func onlyDeletable() {
        var deleted = RecentlyDeleted()
        deleted.add(profile(Profile.defaultID, "Me"), at: 1)
        deleted.add(profile(Profile.guestID, "Guest"), at: 1)
        #expect(deleted.isEmpty)
        let stored = Data(
            #"[{"p":{"i":"default","n":"Me","a":{"s":0,"c":0}},"d":1},{"p":{"i":"0000000a","n":"Kids","a":{"s":0,"c":0}},"d":2},{"p":{"i":"0000000a","n":"Twice","a":{"s":0,"c":0}},"d":3}]"#
                .utf8)
        #expect(RecentlyDeleted.decoded(stored).ids == ["0000000a"], "a stored default or a second entry is dropped")
        #expect(RecentlyDeleted.decoded(Data("damaged".utf8)).isEmpty)
    }

    @Test("A kept profile keeps its PIN, so Restore can ask for it")
    func keepsPIN() {
        var deleted = RecentlyDeleted()
        deleted.add(profile("0000000a", "Locked", pin: true), at: 5)
        let round = RecentlyDeleted.decoded(deleted.encoded())
        #expect(round.entry("0000000a")?.profile.hasPIN == true)
        var profiles = list()
        guard case .success(let back) = profiles.restore(round.entries[0]) else {
            Issue.record("restore refused")
            return
        }
        #expect(back.hasPIN, "a locked profile must not come back unlocked")
    }

    @Test("A restored profile whose name is taken gets a number, within 20 characters")
    func takenName() {
        var profiles = list("Kids", "Kids 2")
        let entry = DeletedProfile(profile: profile("0000000a", "kids"), deleted: 1)
        guard case .success(let back) = profiles.restore(entry) else {
            Issue.record("restore refused")
            return
        }
        // "Kids 2" is taken too, so the next number; ignoring case, as names are compared.
        #expect(back.name == "kids 3")
        #expect(back.id == "0000000a", "it keeps its id, so its data is found again")
        #expect(profiles.freeName(for: "Ayşe") == "Ayşe", "a free name is kept as it is")
        let long = String(repeating: "x", count: 20)
        let full = list(long)
        #expect(full.freeName(for: long) == String(repeating: "x", count: 18) + " 2")
    }

    @Test("Live and kept profiles together never pass the store's five; the oldest kept goes first")
    func budget() {
        var deleted = RecentlyDeleted()
        deleted.add(profile("0000000b", "Newer"), at: 200)
        deleted.add(profile("0000000a", "Older"), at: 100)
        #expect(deleted.ids == ["0000000a", "0000000b"], "oldest first")
        // Two live besides the default and two kept: four, the store's limit; nothing goes.
        #expect(deleted.overBudget(liveOthers: 2).isEmpty)
        // A third live profile is added: the oldest kept one makes room.
        #expect(deleted.overBudget(liveOthers: 3) == ["0000000a"])
        #expect(deleted.overBudget(liveOthers: 4) == ["0000000a", "0000000b"])
    }

    @Test("Restore always has room: kept profiles hold the list's places")
    func restoreHasRoom() {
        // Deleting moves a profile from the list to Recently Deleted, so the two together never
        // pass four, and a restore never finds the list full.
        var profiles = list("A", "B", "C", "D")
        var deleted = RecentlyDeleted()
        let gone = profiles.profile("00000004")!
        _ = profiles.remove(gone.id)
        deleted.add(gone, at: 1)
        #expect(deleted.overBudget(liveOthers: profiles.others.count).isEmpty)
        #expect(profiles.restore(deleted.entries[0]) == .success(gone))
    }
}
