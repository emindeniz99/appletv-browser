//
//  ProfileDeletion.swift
//  BrowserCore
//
//  What the deletion of a profile does next (`ProfileActions.remove` in the app). A deletion can
//  come while a switch runs: iCloud's pass runs inside a launch and inside a switch, and a phone or
//  Settings can ask at any time. Deleted at once, the profile could be the one that switch was about
//  to open; refused, the deletion was lost without a word
//  (docs/bugs/2026-12-23-command-during-a-switch-opens-in-the-old-profile.md). So it waits, then
//  looks again at everything it was asked about.
//

public enum ProfileDeletion {
    /// Where a profile is.
    public enum Place: Equatable, Sendable {
        /// Among the profiles.
        case listed
        /// In Recently Deleted, with its data.
        case recentlyDeleted
        case gone

        public init(isListed: Bool, isRecentlyDeleted: Bool) {
            self = isListed ? .listed : isRecentlyDeleted ? .recentlyDeleted : .gone
        }
    }

    public enum Step: Equatable, Sendable {
        /// A switch runs, away from the profile or to it: ask again when it has ended.
        case wait
        /// The profile is open: leave it for another, then ask again.
        case leave
        case delete
        /// The profile is not where it was when the deletion was asked for: deleted another way,
        /// when deleting it for good would take what Recently Deleted keeps, or restored, when
        /// somebody wants it back.
        case drop
    }

    /// `asked`: where the profile was when its deletion was asked for.
    public static func next(asked: Place, now: Place, isOpen: Bool, isSwitching: Bool) -> Step {
        if isSwitching { return .wait }
        guard now == asked, now != .gone else { return .drop }
        return isOpen ? .leave : .delete
    }
}
