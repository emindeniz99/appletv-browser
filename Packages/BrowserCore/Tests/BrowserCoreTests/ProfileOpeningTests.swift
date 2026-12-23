import Testing

@testable import BrowserCore

/// A profile the app opens by itself never shows its pages before its PIN
/// (docs/bugs/2026-11-10-delete-active-opens-default-without-pin.md): deleting the open profile
/// opened the default one at once, PIN or not.
@Suite struct ProfileOpeningTests {
    private static func list(defaultPIN: Bool) -> ProfileList {
        var list = ProfileList(defaultName: "Me")
        _ = list.add(name: "Kids", id: "0a1b2c3d")
        if defaultPIN { list.setHasPIN(true, for: Profile.defaultID) }
        return list
    }

    @Test("Deleting the open profile opens the default one behind the locked picker when it has a PIN")
    func afterDeletingWithPIN() {
        #expect(
            ProfileOpening.afterDeleting("0a1b2c3d", in: Self.list(defaultPIN: true))
                == ProfileOpening(id: Profile.defaultID, locked: true))
    }

    @Test("Without a PIN it still opens at once, in one step")
    func afterDeletingWithoutPIN() {
        #expect(
            ProfileOpening.afterDeleting("0a1b2c3d", in: Self.list(defaultPIN: false))
                == ProfileOpening(id: Profile.defaultID, locked: false))
    }

    @Test("Knowing the deleted profile's PIN is no way into the next one")
    func deletedProfilesPINDoesNotCount() {
        var list = Self.list(defaultPIN: true)
        list.setHasPIN(true, for: "0a1b2c3d")
        #expect(ProfileOpening.afterDeleting("0a1b2c3d", in: list).locked)
    }

    @Test("A reopen after a restore stays unlocked only if the profile was unlocked; Guest never locks")
    func reopen() {
        let list = Self.list(defaultPIN: true)
        #expect(!ProfileOpening.unchosen(Profile.defaultID, in: list, pinTyped: true).locked)
        #expect(ProfileOpening.unchosen(Profile.defaultID, in: list, pinTyped: false).locked)
        #expect(!ProfileOpening.unchosen("0a1b2c3d", in: list, pinTyped: false).locked, "no PIN")
        #expect(!ProfileOpening.unchosen(Profile.guestID, in: list, pinTyped: false).locked)
    }

    /// A card or a PIN pad outlives its profile (docs/bugs/2026-12-23-profile-opens-while-it-is-deleted.md).
    @Test("A profile that left the list does not open, whoever still holds its id; Guest always does")
    func deletedProfileDoesNotOpen() {
        var list = Self.list(defaultPIN: false)
        #expect(ProfileOpening.mayOpen("0a1b2c3d", in: list))
        list.remove("0a1b2c3d")
        #expect(!ProfileOpening.mayOpen("0a1b2c3d", in: list))
        #expect(ProfileOpening.mayOpen(Profile.defaultID, in: list))
        #expect(ProfileOpening.mayOpen(Profile.guestID, in: list))
    }
}
