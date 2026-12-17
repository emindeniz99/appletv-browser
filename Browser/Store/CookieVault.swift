//
//  CookieVault.swift
//  Browser
//
//  Keeps a Keychain copy of the persistent cookies of normal tabs, so a sign-in survives tvOS
//  emptying WebKit's files while the app is not running. Apple's tvOS guidance promises only
//  UserDefaults and the Keychain to stay; the simulator cannot show what a real purge takes
//  (docs/storage.md), so the copy is kept whether or not one ever happens.
//
//  It reads only the active profile's persistent store, and writes that profile's own copy
//  (`ProfileStorage.current.cookieBackupService`: `<bundle id>.cookie-backup` for the default
//  profile, `<bundle id>.cookie-backup.<id>` for another). Guest has no copy: nothing is backed
//  up, restored or deleted for it. Private tabs live in a separate non-persistent store that this
//  file never touches. The rules (which cookies, how they are split, the caps, what a launch
//  restores) are CookieBackup in BrowserCore.
//

import BrowserCore
import Foundation
import Security

enum CookieVault {

    /// The active profile's backup: one generic password per chunk, the account is its index.
    /// Nil for Guest.
    private static var service: String? { ProfileStorage.current.cookieBackupService }
    /// A backup waits this long after a navigation, so a burst of page loads writes once.
    private static let debounce: Duration = .seconds(5)
    /// A launch waits at most this long for WebKit before loading pages anyway.
    private static let restoreTimeout: Duration = .seconds(3)

    private static var pendingBackup: Task<Void, Never>?
    /// Bumped by `deleteBackup`, so a backup that read the cookies before data was cleared
    /// never writes them back.
    private static var generation = 0
    /// What the Keychain holds now, so an unchanged set of cookies is not written again.
    private static var lastWritten: [Data]?
    /// Holds every backup until the launch restore has finished.
    private static var gate = CookieBackupGate()
    /// The profile the state above belongs to. When another profile is active, the state starts
    /// again (`followProfile`): its copy is unknown and its restore has not run.
    private static var owner: String?

    /// Starts the state again when the active profile changed since it was last used, so one
    /// profile's copy is never compared with, or held back by, another's.
    private static func followProfile() {
        let id = ProfileStorage.current.id
        guard owner != id else { return }
        owner = id
        pendingBackup?.cancel()
        pendingBackup = nil
        generation += 1
        lastWritten = nil
        gate = CookieBackupGate()
    }

    // MARK: Restore

    /// Puts back every backed-up cookie that the active profile's store lost. Runs at launch and
    /// after a profile switch, before the first page loads; returns after `restoreTimeout` at
    /// most, so a stuck WebKit cannot hold the browser on a black screen. The restore itself
    /// goes on in the background.
    static func restoreMissingCookies() async {
        let restore = Task { await restore() }
        if await !Deadline.wait(for: restore, atMost: restoreTimeout) {
            Diagnostics.log(.storage, "Cookie restore still running after 3 s; loading pages without waiting")
        }
    }

    private static func restore() async {
        followProfile()
        let restoring = owner
        defer {
            // A switch while this ran started another profile's state; its gate is not ours.
            if owner == restoring, gate.restoreFinished() { scheduleBackup() }
        }
        // A fresh install (no marker in the device's defaults, which a delete wipes) must not
        // get back the logins of a deleted copy whose Keychain items outlived it, nor its PINs:
        // every profile's items go first, whichever profile is active.
        // Plain UserDefaults, not the device's store: a damaged store blob must never look like a
        // new install, which would delete every PIN and cookie copy.
        let installMarked = UserDefaults.standard.bool(forKey: CookieBackup.installMarkerKey)
        let stored = installMarked ? (service.map { readChunks(service: $0) } ?? []) : []
        let launch = CookieBackup.launchBackup(chunks: stored, installMarked: installMarked)
        // The items as they are now; nil when unknown, so the next backup writes in any case.
        var inKeychain: [Data]? = launch.chunks
        if launch.wipe {
            if let deleted = ProfileSecrets.deleteItemsOfEarlierInstall() {
                UserDefaults.standard.set(true, forKey: CookieBackup.installMarkerKey)
                Diagnostics.log(.storage, "First launch after install; deleted \(deleted) Keychain items of profiles")
            } else {
                inKeychain = nil
                Diagnostics.log(.storage, "First launch after install; Keychain items of profiles could not be deleted")
            }
        }
        guard service != nil, let store = defaultCookieStore() else { return }
        let startedIn = generation
        let chunks = launch.chunks
        lastWritten = inKeychain
        guard let backup = CookieBackup.cookies(fromChunks: chunks) else {
            Diagnostics.log(.storage, "Cookie backup unreadable (\(chunks.count) items); nothing restored")
            return
        }
        guard !backup.isEmpty else { return }
        let present = Set(await allCookies(in: store).map(BackedUpCookie.identity(of:)))
        // Only a store that looks purged gets cookies back; a few missing ones are cookies a
        // site deleted (a sign-out), which a backup taken before it must not undo.
        let missing = CookieBackup.toRestore(backup, present: present, now: Date())
        if missing.isEmpty, !CookieBackup.missing(backup, present: present, now: Date()).isEmpty {
            Diagnostics.log(.storage, "WebKit kept most backed-up cookies; nothing restored")
        }
        var restored = 0
        for cookie in missing {
            // Clear Cookies & Website Data while this runs: put nothing more back.
            guard generation == startedIn else { break }
            guard let http = cookie.httpCookie else { continue }
            await withCheckedContinuation { continuation in
                store.setCookie(http) { continuation.resume() }
            }
            restored += 1
        }
        if !missing.isEmpty {
            Diagnostics.log(
                .storage, "Restored \(restored) of \(missing.count) missing cookies (\(backup.count) backed up)")
        }
    }

    // MARK: Backup

    /// Backs up a few seconds after the last navigation of a normal tab.
    static func scheduleBackup() {
        followProfile()
        pendingBackup?.cancel()
        pendingBackup = Task {
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled else { return }
            await backUpNow()
        }
    }

    /// Writes the backup now (the app is going to the background). Until the launch restore has
    /// finished it writes nothing; the backup then runs once the restore is done.
    /// A switch saves the profile it leaves with this before the new one is active.
    static func backUpNow() async {
        followProfile()
        pendingBackup?.cancel()
        pendingBackup = nil
        // The service and cap are taken now: the copy goes to the profile whose cookies are read.
        guard let service, gate.requestBackup() else { return }
        guard let store = defaultCookieStore() else { return }
        let startedIn = generation
        let cap = CookieBackup.cap(forProfile: ProfileStorage.current.id)
        let cookies = await allCookies(in: store).compactMap(BackedUpCookie.init)
        let chunks = CookieBackup.chunks(of: CookieBackup.selection(cookies, now: Date(), maxBytes: cap))
        guard generation == startedIn, chunks != lastWritten else { return }
        if writeChunks(chunks, service: service) {
            lastWritten = chunks
        } else {
            Diagnostics.log(.storage, "Cookie backup could not be written to the Keychain")
        }
    }

    /// A profile leave stopped waiting for `backUpNow` (WebKit's cookie store did not answer). The
    /// read still waiting then writes nothing when it answers: by then the profile may have been
    /// deleted with its copy, which a late write would bring back. The Keychain keeps the last
    /// copy that was written whole.
    static func abandonBackup() {
        generation += 1
    }

    /// Clear Cookies & Website Data: the active profile's copy goes with its cookies. Other
    /// profiles' copies stay (deleting a profile deletes its own, `ProfileSecrets`).
    static func deleteBackup() {
        followProfile()
        pendingBackup?.cancel()
        pendingBackup = nil
        generation += 1
        guard let service else { return }
        // writeChunks counts errSecItemNotFound as success. Any other failure leaves the old
        // copy in the Keychain: say so, and forget what was written, so the next backup
        // replaces it rather than skipping as unchanged.
        if writeChunks([], service: service) {
            lastWritten = []
        } else {
            lastWritten = nil
            Diagnostics.log(.storage, "Cookie backup could not be deleted from the Keychain")
        }
    }

    // MARK: WebKit

    private static func defaultCookieStore() -> WebKitHTTPCookieStore? {
        guard WebKitRuntime.hasCookieStore else { return nil }
        return WebsiteData.persistentStore?.httpCookieStore
    }

    private static func allCookies(in store: WebKitHTTPCookieStore) async -> [HTTPCookie] {
        await withCheckedContinuation { continuation in
            store.getAllCookies { continuation.resume(returning: $0) }
        }
    }

    // MARK: Keychain

    /// Every chunk in order, or what is there when an index is missing (the decoder then
    /// rejects the backup as a whole).
    private static func readChunks(service: String) -> [Data] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecMatchLimit as String: kSecMatchLimitAll,
            kSecReturnAttributes as String: true,
            kSecReturnData as String: true,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
            let items = result as? [[String: Any]]
        else { return [] }
        var byIndex: [Int: Data] = [:]
        for item in items {
            guard let account = item[kSecAttrAccount as String] as? String, let index = Int(account),
                let data = item[kSecValueData as String] as? Data
            else { continue }
            byIndex[index] = data
        }
        var chunks: [Data] = []
        while let data = byIndex[chunks.count] { chunks.append(data) }
        return chunks
    }

    /// Replaces the backup with `chunks`. The items stay on this Apple TV only, readable once
    /// it has been unlocked after a restart (tvOS has no lock screen, so that is at boot).
    private static func writeChunks(_ chunks: [Data], service: String) -> Bool {
        let all: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        let deleted = SecItemDelete(all as CFDictionary)
        guard deleted == errSecSuccess || deleted == errSecItemNotFound else { return false }
        for (index, data) in chunks.enumerated() {
            var item = all
            item[kSecAttrAccount as String] = String(index)
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { return false }
        }
        return true
    }
}
