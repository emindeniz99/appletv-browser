//
//  ProfileOpening.swift
//  BrowserCore
//
//  A profile the app opens without anyone choosing it on the picker: the one after the open
//  profile was deleted, or the open one again after a restore or a copy wrote into it. A profile
//  with a PIN opens like that only behind the locked picker, as after Lock After, so its pages
//  never show before its PIN (docs/bugs/2026-11-10-delete-active-opens-default-without-pin.md).
//  One without a PIN opens at once, in one step, as before.
//

import Foundation

public struct ProfileOpening: Equatable, Sendable {
    public var id: String
    /// The locked picker comes up over its pages, its own card focused.
    public var locked: Bool

    public init(id: String, locked: Bool) {
        self.id = id
        self.locked = locked
    }

    /// Whether somebody may open `id` now: Guest, or a profile still on the list. A card, or a PIN pad
    /// that was up already, can name one that was deleted meanwhile
    /// (docs/bugs/2026-12-23-profile-opens-while-it-is-deleted.md).
    public static func mayOpen(_ id: String, in list: ProfileList) -> Bool {
        id == Profile.guestID || list.profile(id) != nil
    }

    /// Profile `id`, opened by the app: locked when it has a PIN, unless `pinTyped` (its PIN was
    /// just right on the picker or a pad, or it was open and unlocked a moment ago). Guest has no
    /// PIN.
    public static func unchosen(_ id: String, in list: ProfileList, pinTyped: Bool) -> ProfileOpening {
        ProfileOpening(id: id, locked: !pinTyped && list.profile(id)?.hasPIN == true)
    }

    /// What deleting the open profile `deleted` opens: the first other profile, the default one
    /// (it is never deleted), locked when it has a PIN. Nobody typed that PIN: knowing the
    /// deleted profile's PIN, or using one without a PIN, is no way into another.
    public static func afterDeleting(_ deleted: String, in list: ProfileList) -> ProfileOpening {
        let next = list.profiles.first { $0.id != deleted } ?? list.defaultProfile
        return unchosen(next.id, in: list, pinTyped: false)
    }
}
