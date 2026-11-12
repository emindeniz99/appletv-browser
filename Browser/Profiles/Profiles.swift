//
//  Profiles.swift
//  Browser
//
//  The TV's list of profiles and its device-wide choices (Ask at Launch, Lock After), in the
//  standard suite: `profiles.list`, `profiles.last`, `profiles.askAtLaunch`, `profiles.lockAfter`
//  and `profiles.pendingDelete`. The rules are `ProfileList`, `ProfileLaunch` and
//  `ProfileLock` in BrowserCore; what each profile keeps is `ProfileStorage`.
//

import BrowserCore
import Foundation
import Observation

@MainActor @Observable
final class Profiles {
    static let shared = Profiles()

    private(set) var list: ProfileList
    /// The active profile's id, `Profile.guestID` for Guest.
    private(set) var activeID = Profile.defaultID

    /// Settings > Profiles > Ask at Launch: the picker opens the app. Only with a second profile.
    var askAtLaunch: Bool {
        didSet { device.set(askAtLaunch, forKey: Keys.askAtLaunch) }
    }
    /// Settings > Profiles > Lock After.
    var lockAfter: LockAfter {
        didSet { device.set(lockAfter.rawValue, forKey: Keys.lockAfter) }
    }

    @ObservationIgnored private let device: UserDefaults

    private enum Keys {
        static let list = "profiles.list"
        static let last = "profiles.last"
        static let askAtLaunch = "profiles.askAtLaunch"
        static let lockAfter = "profiles.lockAfter"
        static let pendingDelete = "profiles.pendingDelete"
    }

    /// The default profile's name until it is renamed.
    static var defaultName: String { String(localized: "profiles.defaultName", defaultValue: "Me") }

    init(device: UserDefaults = ProfileStorage.device) {
        self.device = device
        list = ProfileList.decoded(device.data(forKey: Keys.list), defaultName: Self.defaultName)
        askAtLaunch = device.bool(forKey: Keys.askAtLaunch)
        lockAfter = (device.object(forKey: Keys.lockAfter) as? Int).flatMap(LockAfter.init(rawValue:)) ?? .default
    }

    var active: Profile? { list.profile(activeID) }
    var isGuest: Bool { activeID == Profile.guestID }

    /// What the diagnostics log calls a profile: its place in the list, never its name.
    func number(of id: String) -> Int { list.number(of: id) ?? 0 }

    // MARK: Launch

    /// Which profile opens, or whether the picker comes first. `-WBProfile <id>` (tests) opens
    /// that profile, made with a test name when it does not exist yet.
    func launchChoice() -> ProfileLaunch {
        if let forced = TestMode.profile, ProfileList.isValidID(forced), list.profile(forced) == nil {
            // The whole id: two test profiles whose ids share a prefix must not share a name.
            if case .failure(let problem) = add(name: "Test \(forced)", id: forced) {
                Diagnostics.log(.storage, "-WBProfile could not make its profile (\(problem)); opening the last one")
            }
        }
        // The default profile too: a test of what opens after the open profile is deleted needs
        // a default profile with a PIN.
        if let forced = TestMode.profile, ProfileList.isValidID(forced) || forced == Profile.defaultID,
            list.profile(forced) != nil, let pin = TestMode.profilePIN
        {
            if pin == "none" {
                ProfilePIN.remove(for: forced)
            } else if PINVerifier.isValid(pin) {
                _ = ProfilePIN.set(pin, for: forced)
            }
        }
        return ProfileLaunch.choice(
            list: list, last: device.string(forKey: Keys.last), askAtLaunch: askAtLaunch, forced: TestMode.profile)
    }

    /// Deletes the folders of profiles whose store was still open when they were deleted. Runs at
    /// launch, before any store is made, so none of them is open now.
    func deletePending() {
        let pending = device.stringArray(forKey: Keys.pendingDelete) ?? []
        guard !pending.isEmpty else { return }
        for id in pending where list.profile(id) == nil { ProfileStorage.deleteFiles(of: id) }
        device.removeObject(forKey: Keys.pendingDelete)
        Diagnostics.log(.storage, "Deleted the files of \(pending.count) profiles removed in an earlier run")
    }

    /// Called by `ProfileContext.activate`. Guest is never the one launch opens again.
    func didActivate(_ id: String) {
        activeID = id
        Diagnostics.setProfilePlace(number(of: id))
        if id != Profile.guestID { device.set(id, forKey: Keys.last) }
    }

    // MARK: Changes

    @discardableResult
    func add(name: String, id: String? = nil) -> Result<Profile, ProfileList.AddProblem> {
        var generator = SystemRandomNumberGenerator()
        let pending = device.stringArray(forKey: Keys.pendingDelete) ?? []
        let result = list.add(name: name, id: id ?? list.newID(avoiding: pending, using: &generator))
        if case .success = result { save() }
        return result
    }

    @discardableResult
    func rename(_ id: String, to name: String) -> ProfileList.NameProblem? {
        let problem = list.rename(id, to: name)
        if problem == nil { save() }
        return problem
    }

    func setAvatar(_ avatar: ProfileAvatar, for id: String) {
        list.setAvatar(avatar, for: id)
        save()
    }

    func setHasPIN(_ hasPIN: Bool, for id: String) {
        list.setHasPIN(hasPIN, for: id)
        save()
        // The open profile's phones: a new PIN locks every session, a removed one frees them.
        if id == activeID { PhoneRemote.shared.updateSessionLocks(relock: hasPIN) }
        PhoneRemote.shared.profilePINChanged(id)
        // A new PIN takes the profile's favourites off the Top Shelf at once; a removed one
        // puts them back.
        ProfileContext.pinChanged(for: id)
    }

    /// Deletes profile `id`, which is not the active one (the caller switches away first), in
    /// the order `ProfileRemoval` keeps: its store is closed before its folders go.
    func delete(_ id: String) async -> ProfileRemoval.Outcome {
        let place = number(of: id)
        let outcome = await ProfileRemoval.run(id, active: activeID, host: ProfileRemover())
        if outcome != .refused {
            list.remove(id)
            if device.string(forKey: Keys.last) == id { device.removeObject(forKey: Keys.last) }
            if list.others.isEmpty { askAtLaunch = false }
            save()
            // The places after it move up; the log's reader follows them through this line.
            Diagnostics.setProfilePlace(number(of: activeID))
            Diagnostics.log(.storage, DiagnosticsLog.deletedProfile(place, now: outcome == .deleted))
        }
        return outcome
    }

    fileprivate func deleteAtNextLaunch(_ id: String) {
        var pending = device.stringArray(forKey: Keys.pendingDelete) ?? []
        if !pending.contains(id) { pending.append(id) }
        device.set(pending, forKey: Keys.pendingDelete)
    }

    private func save() {
        device.set(list.encoded(), forKey: Keys.list)
    }
}

/// The app's side of `ProfileRemoval`.
@MainActor
private final class ProfileRemover: ProfileRemovalHost {
    func closeWebViews(of id: String) {
        // Only the active profile has web views, and the active profile is never deleted: its
        // tabs went with the switch away from it.
    }

    func removeWebsiteDataAndReleaseStore(of id: String) async -> Bool {
        await WebsiteData.removeData(ofProfile: id)
    }

    func deleteFiles(of id: String) {
        ProfileStorage.deleteFiles(of: id)
        ProfileSecrets.deleteAll(of: id)
    }

    func deleteAtNextLaunch(_ id: String) {
        Profiles.shared.deleteAtNextLaunch(id)
        ProfileSecrets.deleteAll(of: id)
    }
}
