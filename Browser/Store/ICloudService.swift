//
//  ICloudService.swift
//  Browser
//
//  The iCloud copy of the keep data (docs/storage.md, iCloud): the key-value store, the TV's
//  profiles and the timing around `ICloudSync` in BrowserCore, which decides everything. A pass
//  runs 3 seconds after the last keep write, when iCloud reports a change, when the app comes to
//  the front, and for a profile about to open (`ProfileSwitch.show`), so a change from iCloud lands
//  before the profile's libraries read it. With Sync with iCloud off, or no iCloud account, it
//  reads and writes nothing.
//

import BrowserCore
import BrowserStore
import Foundation
import Observation
import UIKit

@MainActor @Observable
final class ICloudService {
    static let shared = ICloudService()

    /// Settings > iCloud > Sync with iCloud, the device's (`icloud.sync`), on by default.
    private(set) var isOn: Bool
    private(set) var availability = ICloudAvailability.available
    private(set) var status = ICloudStatus()
    /// iCloud refused a write (`NSUbiquitousKeyValueStoreQuotaViolationChange`) this run.
    private(set) var quotaExceeded = false

    @ObservationIgnored private let device: UserDefaults
    @ObservationIgnored private var engine: ICloudSync?
    @ObservationIgnored private var scheduled: Task<Void, Never>?
    @ObservationIgnored private var started = false

    static let onKey = "icloud.sync"
    static let stateKey = "icloud.state"

    private init(device: UserDefaults = ProfileStorage.device) {
        self.device = device
        // On unless turned off; a launch argument's "NO" is a string (`optionalBool`).
        isOn = device.optionalBool(forKey: Self.onKey) ?? true
    }

    // MARK: Starting

    /// At launch, before the first profile opens.
    func start() {
        guard !started else { return }
        started = true
        engine = ICloudSync(store: UbiquitousStore(), host: ICloudHost(device: device))
        observe()
        refreshAvailability()
    }

    private func refreshAvailability() {
        guard isOn else { return }
        // A free-account build is signed without the store's entitlement (Config/Signing.xcconfig).
        guard !AppInfo.isFreeAccountBuild else {
            availability = .noEntitlement
            engine?.availability = availability
            return
        }
        let answered = NSUbiquitousKeyValueStore.default.synchronize()
        availability = ICloudAvailability.check(
            hasAccount: FileManager.default.ubiquityIdentityToken != nil, storeAnswers: answered)
        engine?.availability = availability
    }

    private func observe() {
        let center = NotificationCenter.default
        center.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: NSUbiquitousKeyValueStore.default, queue: .main
        ) { note in
            let reason = (note.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? NSNumber)?.intValue
            Task { @MainActor in ICloudService.shared.changedInICloud(reason: reason) }
        }
        center.addObserver(forName: .NSUbiquityIdentityDidChange, object: nil, queue: .main) { _ in
            Task { @MainActor in ICloudService.shared.accountChanged() }
        }
        center.addObserver(forName: KeepDefaults.didSave, object: nil, queue: .main) { note in
            let key = note.userInfo?["key"] as? String ?? ""
            let suite = note.userInfo?["suite"] as? String ?? ""
            Task { @MainActor in ICloudService.shared.keepSaved(key: key, suite: suite) }
        }
    }

    // MARK: Triggers

    /// Profile `id` is about to open: its changes from iCloud land now, before anything reads it.
    func opening(_ id: String) {
        guard isOn, let engine else { return }
        scheduled?.cancel()
        status = engine.sync(opening: id)
    }

    /// The app came to the front: iCloud may have more.
    func cameToFront() {
        guard isOn, started else { return }
        refreshAvailability()
        passSoon(after: .zero)
    }

    private func changedInICloud(reason: Int?) {
        guard isOn else { return }
        switch reason ?? -1 {
        case NSUbiquitousKeyValueStoreQuotaViolationChange:
            if !quotaExceeded {
                Diagnostics.log(.storage, "iCloud: the store refused a write, its space for this app is full")
            }
            quotaExceeded = true
        case NSUbiquitousKeyValueStoreAccountChange:
            accountChanged()
            return
        default:
            break
        }
        passSoon(after: .zero)
    }

    /// Another iCloud account: nothing remembered is the new account's, so the next pass is a
    /// first contact with its values.
    private func accountChanged() {
        guard isOn else { return }
        Diagnostics.log(.storage, "iCloud: the account changed; starting again with its values")
        engine?.forget()
        quotaExceeded = false
        refreshAvailability()
        passSoon(after: .zero)
    }

    /// A keep suite (a profile's, or the device's with the profiles list) was written.
    private func keepSaved(key: String, suite: String) {
        guard isOn, started, !key.hasPrefix("icloud.") else { return }
        let bundle = ProfileStorage.bundleID
        guard
            suite == ProfilePaths.deviceSuiteName(bundleID: bundle)
                || (suite.hasPrefix(bundle + ".p.") && suite.hasSuffix(".keep"))
        else { return }
        passSoon(after: .seconds(3))
    }

    private func passSoon(after delay: Duration) {
        scheduled?.cancel()
        scheduled = Task { @MainActor in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            ICloudService.shared.pass()
        }
    }

    private func pass() {
        guard isOn, let engine else { return }
        // Nothing to compare while the launch is still choosing a profile: the opening runs one.
        guard ProfileContext.isActivated else { return }
        status = engine.sync()
    }

    // MARK: Settings

    func setOn(_ on: Bool) {
        guard on != isOn else { return }
        isOn = on
        device.set(on, forKey: Self.onKey)
        if on {
            Diagnostics.log(.storage, "iCloud: Sync with iCloud turned on")
            refreshAvailability()
            passSoon(after: .zero)
        } else {
            // Off forgets what was remembered, so on again is a first contact; iCloud keeps its values.
            scheduled?.cancel()
            engine?.forget()
            status = ICloudStatus()
            quotaExceeded = false
            Diagnostics.log(.storage, "iCloud: Sync with iCloud turned off; what is in iCloud stays")
        }
    }

    /// Remove from iCloud, asked for in Settings: every key under the app's name goes, and sync
    /// turns off here.
    func removeFromICloud() -> Int {
        guard let engine, availability == .available else { return 0 }
        scheduled?.cancel()
        let removed = engine.removeAll()
        NSUbiquitousKeyValueStore.default.synchronize()
        isOn = false
        device.set(false, forKey: Self.onKey)
        status = ICloudStatus()
        return removed
    }

    /// Restore brought profile `id` back from Recently Deleted: the next pass takes the marker its
    /// deletion left in iCloud away, so it syncs again. Remembered while sync is off, too.
    func profileRestored(_ id: String) {
        engine?.profileRestored(id)
        passSoon(after: .seconds(3))
    }

    /// `-WBTestICloudDelete`: as a pass that finds profile `id`, or the open one, deleted on another Apple TV.
    func testDelete(_ id: String?) {
        ICloudHost(device: device).deleteProfile(id ?? ProfileContext.current.id)
    }

    /// Apply Now: the open profile is left and opened again, as a restore does, so its waiting
    /// changes land.
    func applyNow() async {
        guard let window = SceneDelegate.window else { return }
        _ = await ProfileSwitch.reopen(in: window) {}
    }
}

/// `NSUbiquitousKeyValueStore`, as the engine uses it.
nonisolated final class UbiquitousStore: ICloudStore {
    private var store: NSUbiquitousKeyValueStore { .default }

    func data(forKey key: String) -> Data? { store.data(forKey: key) }
    func set(_ data: Data, forKey key: String) { store.set(data, forKey: key) }
    func remove(forKey key: String) { store.removeObject(forKey: key) }
    var keys: [String] { Array(store.dictionaryRepresentation.keys) }
}

/// The app's side of `ICloudSync`: the profiles list, each profile's places, the log.
@MainActor
private final class ICloudHost: ICloudSyncHost {
    private let device: UserDefaults

    init(device: UserDefaults) {
        self.device = device
    }

    var profiles: [Profile] { Profiles.shared.list.profiles }

    var openProfileID: String? { ProfileContext.isActivated ? ProfileContext.current.id : nil }

    func target(for id: String) -> any BackupSource & BackupSink {
        id == ProfileContext.current.id ? ProfileBackupStore() : ProfileBackupStore(context: .detached(id))
    }

    func unreadableKeys(of id: String) -> Set<String> {
        let storage = id == ProfileContext.current.id ? ProfileContext.current.storage : ProfileStorage(id: id)
        return Set((storage.defaults as? KeepDefaults)?.readOnlyKeys.keys.map(\.self) ?? [])
    }

    var restoreContext: RestoreContext { PhoneBackup.restoreContext }

    func addProfile(_ id: String, name: String, avatar: ProfileAvatar) -> Bool {
        let chosen = Profiles.shared.list.freeName(for: name)
        guard case .success = Profiles.shared.add(name: chosen, id: id) else { return false }
        Profiles.shared.setAvatar(avatar, for: id)
        return true
    }

    func updateProfile(_ id: String, name: String, avatar: ProfileAvatar) {
        guard let profile = Profiles.shared.list.profile(id) else { return }
        if profile.name != name { Profiles.shared.rename(id, to: name) }
        if profile.avatar != avatar { Profiles.shared.setAvatar(avatar, for: id) }
    }

    func didApply(_ unit: ICloudUnit, to id: String, report: SectionReport?) {
        let fields = (report?.fields ?? [:]).sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }
        Diagnostics.log(
            .storage,
            "iCloud: profile \(Profiles.shared.number(of: id)) \(unit.rawValue) from iCloud"
                + (fields.isEmpty ? "" : ": " + fields.joined(separator: ", ")))
        // Records new here are fetched at the profile's next opening, even later this launch.
        if unit == .addOns { AddOnRefetch.runAgain(id) }
    }

    func reopenOpenProfile() {
        guard let window = SceneDelegate.window, window.rootViewController is BrowserViewController else { return }
        Task { @MainActor in
            guard await ProfileSwitch.reopen(in: window, {}) != nil else { return }
            (window.rootViewController as? BrowserViewController)?.toast.show(
                String(
                    localized: "Brought in from iCloud", comment: "Toast after iCloud's data filled the open profile"))
        }
    }

    var recentlyDeleted: [DeletedProfile] { Profiles.shared.recentlyDeleted.entries }

    func deleteProfile(_ id: String) {
        ProfileActions.deleteForGood(id)
    }

    func loadState() -> ICloudSyncState {
        guard let data = device.data(forKey: ICloudService.stateKey),
            let state = try? JSONDecoder().decode(ICloudSyncState.self, from: data)
        else { return ICloudSyncState() }
        return state
    }

    func saveState(_ state: ICloudSyncState) {
        guard state != loadState() else { return }
        device.set(try? JSONEncoder().encode(state), forKey: ICloudService.stateKey)
    }

    func log(_ line: String) { Diagnostics.log(.storage, line) }
}
