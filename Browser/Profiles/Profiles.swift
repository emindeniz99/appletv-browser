//
//  Profiles.swift
//  Browser
//
//  The TV's list of profiles and its device-wide choices (Ask at Launch, Lock After), in the
//  device's suite: `profiles.list`, `profiles.last`, `profiles.askAtLaunch`, `profiles.lockAfter`,
//  `profiles.pendingDelete` and `profiles.deleted` (Recently Deleted). The rules are
//  `ProfileList`, `RecentlyDeleted`, `ProfileLaunch` and `ProfileLock` in BrowserCore; what each
//  profile keeps is `ProfileStorage`.
//

import BrowserCore
import BrowserStore
import Foundation
import Observation

@MainActor @Observable
final class Profiles {
    static let shared = Profiles()

    private(set) var list: ProfileList
    /// Profiles deleted on this TV whose data is kept for 30 days.
    private(set) var recentlyDeleted: RecentlyDeleted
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
        static let deleted = "profiles.deleted"
    }

    /// The default profile's name until it is renamed.
    static var defaultName: String { String(localized: "profiles.defaultName", defaultValue: "Me") }

    init(device: UserDefaults = ProfileStorage.device) {
        self.device = device
        list = ProfileList.decoded(device.data(forKey: Keys.list), defaultName: Self.defaultName)
        recentlyDeleted = RecentlyDeleted.decoded(device.data(forKey: Keys.deleted))
        askAtLaunch = device.bool(forKey: Keys.askAtLaunch)
        lockAfter = device.optionalInt(forKey: Keys.lockAfter).flatMap(LockAfter.init(rawValue:)) ?? .default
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
                Diagnostics.log(
                    .storage, "The launch's test profile could not be made (\(problem)); opening the last one")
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
            } else if PatternLock.isValid(pin) {
                // `UDLR` letters: a pattern of that length.
                _ = ProfilePIN.set(pin, kind: .pattern, for: forced)
            }
        }
        return ProfileLaunch.choice(
            list: list, last: device.string(forKey: Keys.last), askAtLaunch: askAtLaunch, forced: TestMode.profile
        ) { id in
            guard let reason = ProfilePIN.relaunchReason(id, lockAfter: lockAfter) else {
                Diagnostics.log(
                    .storage, "Profile \(number(of: id)) opened without its PIN: unlocked within Lock After")
                return true
            }
            Diagnostics.log(.storage, "Profile \(number(of: id)) asks for its PIN at launch (\(reason))")
            return false
        }
    }

    /// Deletes the folders of profiles whose store was still open when they were deleted, and the
    /// data of profiles kept 30 days under Recently Deleted. Runs at launch, before any store is
    /// made, so none of them is open now.
    func deletePending() {
        let expired = recentlyDeleted.expired(now: Self.now)
        if !expired.isEmpty {
            for id in expired {
                recentlyDeleted.remove(id)
                ProfileStorage.deleteFiles(of: id)
                ProfileSecrets.deleteAll(of: id)
            }
            saveDeleted()
            Diagnostics.log(.storage, "Deleted the data of \(expired.count) profiles kept 30 days in Recently Deleted")
        }
        let pending = device.stringArray(forKey: Keys.pendingDelete) ?? []
        guard !pending.isEmpty else { return }
        for id in pending where list.profile(id) == nil && recentlyDeleted.entry(id) == nil {
            ProfileStorage.deleteFiles(of: id)
        }
        device.removeObject(forKey: Keys.pendingDelete)
        Diagnostics.log(.storage, "Deleted the files of \(pending.count) profiles removed in an earlier run")
    }

    /// Seconds since 1970, the unit `RecentlyDeleted` and iCloud's records use.
    static var now: Int { Int(Date().timeIntervalSince1970) }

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
        // Never the id of a profile whose data is still here: one waiting to be deleted, or kept.
        let taken = (device.stringArray(forKey: Keys.pendingDelete) ?? []) + recentlyDeleted.ids
        let result = list.add(name: name, id: id ?? list.newID(avoiding: taken, using: &generator))
        if case .success = result {
            save()
            makeRoom()
        }
        return result
    }

    /// The store holds five profiles' data, live and kept together: past that, the oldest kept
    /// profiles go for good (docs/storage.md, Recently Deleted).
    private func makeRoom() {
        let over = recentlyDeleted.overBudget(liveOthers: list.others.count)
        guard !over.isEmpty else { return }
        for id in over { recentlyDeleted.remove(id) }
        saveDeleted()
        Diagnostics.log(
            .storage, "Deleted the data of \(over.count) profiles in Recently Deleted to make room for a new one")
        Task {
            for id in over { _ = await ProfileRemoval.run(id, active: activeID, host: ProfileRemover()) }
        }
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

    /// Deletes profile `id`, which is not the active one (the caller switches away first): it
    /// leaves the list and waits under Recently Deleted with all its data for 30 days. Its PIN
    /// stays too, so Restore can ask for it.
    @discardableResult
    func delete(_ id: String) -> Bool {
        guard ProfileList.isValidID(id), id != activeID, let profile = list.profile(id) else { return false }
        let place = number(of: id)
        recentlyDeleted.add(profile, at: Self.now)
        saveDeleted()
        leaveList(id)
        Diagnostics.log(.storage, DiagnosticsLog.deletedProfileKept(place))
        return true
    }

    /// Deletes profile `id` for good, keeping nothing: another Apple TV deleted it (iCloud), or
    /// Delete Now in Recently Deleted. In the order `ProfileRemoval` keeps: its store is closed
    /// before its folders go, and it is off the lists before anything waits. Not the active one (the
    /// caller switches away first).
    func deleteForGood(_ id: String) async -> ProfileRemoval.Outcome {
        let place = number(of: id)
        let wasListed = list.profile(id) != nil
        let outcome = await ProfileRemoval.run(id, active: activeID, host: ProfileRemover())
        if outcome != .refused {
            Diagnostics.log(
                .storage,
                wasListed
                    ? DiagnosticsLog.deletedProfile(place, now: outcome == .deleted)
                    : "Deleted a profile in Recently Deleted for good")
        }
        return outcome
    }

    fileprivate func takeOffLists(_ id: String) {
        if recentlyDeleted.entry(id) != nil {
            recentlyDeleted.remove(id)
            saveDeleted()
        }
        if list.profile(id) != nil { leaveList(id) }
    }

    private func leaveList(_ id: String) {
        list.remove(id)
        if device.string(forKey: Keys.last) == id { device.removeObject(forKey: Keys.last) }
        if list.others.isEmpty { askAtLaunch = false }
        save()
        // The places after it move up; the log's reader follows them through this line.
        Diagnostics.setProfilePlace(number(of: activeID))
    }

    /// Brings profile `id` back from Recently Deleted, with its data, picture and PIN; a number
    /// follows its name when another profile has taken it. A profile with a PIN is restored only
    /// after its PIN was typed (the caller asks). It syncs with iCloud again.
    func restore(_ id: String) -> Result<Profile, ProfileList.AddProblem> {
        guard let entry = recentlyDeleted.entry(id) else { return .failure(.limit) }
        let result = list.restore(entry)
        if case .success = result {
            recentlyDeleted.remove(id)
            saveDeleted()
            save()
            ICloudService.shared.profileRestored(id)
            Diagnostics.log(.storage, "Restored profile \(number(of: id)) from Recently Deleted")
        }
        return result
    }

    fileprivate func deleteAtNextLaunch(_ id: String) {
        var pending = device.stringArray(forKey: Keys.pendingDelete) ?? []
        if !pending.contains(id) { pending.append(id) }
        device.set(pending, forKey: Keys.pendingDelete)
    }

    fileprivate func deletionEnded(_ id: String) {
        let pending = (device.stringArray(forKey: Keys.pendingDelete) ?? []).filter { $0 != id }
        if pending.isEmpty {
            device.removeObject(forKey: Keys.pendingDelete)
        } else {
            device.set(pending, forKey: Keys.pendingDelete)
        }
    }

    private func save() {
        device.set(list.encoded(), forKey: Keys.list)
    }

    private func saveDeleted() {
        device.set(recentlyDeleted.encoded(), forKey: Keys.deleted)
    }
}

/// The app's side of `ProfileRemoval`.
@MainActor
private final class ProfileRemover: ProfileRemovalHost {
    func takeOffLists(_ id: String) { Profiles.shared.takeOffLists(id) }

    func closeWebViews(of id: String) {
        // Only the active profile has web views, and the active profile is never deleted: its
        // tabs went with the switch away from it.
    }

    func removeWebsiteDataAndReleaseStore(of id: String) async -> Bool {
        if let hold = TestMode.slowDeletion { try? await Task.sleep(for: .seconds(hold)) }
        return await WebsiteData.removeData(ofProfile: id)
    }

    func deleteFiles(of id: String) {
        ProfileStorage.deleteFiles(of: id)
        ProfileSecrets.deleteAll(of: id)
    }

    func deleteAtNextLaunch(_ id: String) {
        Profiles.shared.deleteAtNextLaunch(id)
        ProfileSecrets.deleteAll(of: id)
    }

    func deletionEnded(_ id: String) { Profiles.shared.deletionEnded(id) }
}
