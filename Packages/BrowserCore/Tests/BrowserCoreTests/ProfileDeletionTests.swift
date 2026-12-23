import Testing

@testable import BrowserCore

/// A deletion that comes during a profile switch waits for it and looks again
/// (docs/bugs/2026-12-23-command-during-a-switch-opens-in-the-old-profile.md): it was refused while
/// the switch left the profile, and could delete the profile the switch was about to open.
@Suite struct ProfileDeletionTests {
    private static let places: [ProfileDeletion.Place] = [.listed, .recentlyDeleted, .gone]

    @Test("While a switch runs nothing is deleted or left, whatever else is true", arguments: places, [true, false])
    func waits(now: ProfileDeletion.Place, isOpen: Bool) {
        #expect(ProfileDeletion.next(asked: .listed, now: now, isOpen: isOpen, isSwitching: true) == .wait)
    }

    @Test("The open profile is left before it is deleted: also when the switch it waited for opened it")
    func leavesFirst() {
        #expect(ProfileDeletion.next(asked: .listed, now: .listed, isOpen: true, isSwitching: false) == .leave)
        #expect(ProfileDeletion.next(asked: .listed, now: .listed, isOpen: false, isSwitching: false) == .delete)
    }

    @Test("Delete Now takes a profile that is still in Recently Deleted")
    func deleteNow() {
        #expect(
            ProfileDeletion.next(asked: .recentlyDeleted, now: .recentlyDeleted, isOpen: false, isSwitching: false)
                == .delete)
    }

    @Test("Deleted another way while it waited: what Recently Deleted keeps of it stays")
    func deletedMeanwhile() {
        #expect(
            ProfileDeletion.next(asked: .listed, now: .recentlyDeleted, isOpen: false, isSwitching: false) == .drop)
        #expect(ProfileDeletion.next(asked: .listed, now: .gone, isOpen: false, isSwitching: false) == .drop)
    }

    @Test("Restored while Delete Now waited: it stays, open or not", arguments: [true, false])
    func restoredMeanwhile(isOpen: Bool) {
        #expect(
            ProfileDeletion.next(asked: .recentlyDeleted, now: .listed, isOpen: isOpen, isSwitching: false) == .drop)
    }

    @Test("A profile that was in neither list has nothing to delete")
    func neverThere() {
        #expect(ProfileDeletion.next(asked: .gone, now: .gone, isOpen: false, isSwitching: false) == .drop)
    }

    @Test("A place in the list counts before one in Recently Deleted")
    func place() {
        #expect(ProfileDeletion.Place(isListed: true, isRecentlyDeleted: true) == .listed)
        #expect(ProfileDeletion.Place(isListed: false, isRecentlyDeleted: true) == .recentlyDeleted)
        #expect(ProfileDeletion.Place(isListed: false, isRecentlyDeleted: false) == .gone)
    }
}
