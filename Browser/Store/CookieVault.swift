//
//  CookieVault.swift
//  Browser
//
//  Keeps a Keychain copy of the persistent cookies of normal tabs, so a sign-in survives tvOS
//  emptying WebKit's files while the app is not running. Apple's tvOS guidance promises only
//  UserDefaults and the Keychain to stay; the simulator cannot show what a real purge takes
//  (docs/storage.md), so the copy is kept whether or not one ever happens.
//
//  It reads only WebKit's default (persistent) store. Private tabs live in a separate
//  non-persistent store that this file never touches. The rules (which cookies, how they are
//  split, what a launch restores) are CookieBackup in BrowserCore.
//

import BrowserCore
import Foundation
import Security

enum CookieVault {

    /// Keychain items of the backup: one generic password per chunk, the account is its index.
    private static let service = (Bundle.main.bundleIdentifier ?? "local.appletvbrowser") + ".cookie-backup"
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

    // MARK: Restore

    /// Puts back every backed-up cookie that WebKit's store lost. Runs once at launch, before
    /// the first page loads; returns after `restoreTimeout` at most, so a stuck WebKit cannot
    /// hold the browser on a black screen. The restore itself goes on in the background.
    static func restoreMissingCookies() async {
        let restore = Task { await restore() }
        if await !Deadline.wait(for: restore, atMost: restoreTimeout) {
            Diagnostics.log(.storage, "Cookie restore still running after 3 s; loading pages without waiting")
        }
    }

    private static func restore() async {
        defer {
            if gate.restoreFinished() { scheduleBackup() }
        }
        // A fresh install (no marker in defaults, which a delete wipes) must not get back the
        // logins of a deleted copy whose Keychain items outlived it: delete them first.
        let stored = readChunks()
        let launch = CookieBackup.launchBackup(
            chunks: stored, installMarked: UserDefaults.standard.bool(forKey: CookieBackup.installMarkerKey))
        // The items as they are now; nil when unknown, so the next backup writes in any case.
        var inKeychain: [Data]? = launch.chunks
        if launch.wipe {
            if writeChunks([]) {
                UserDefaults.standard.set(true, forKey: CookieBackup.installMarkerKey)
                Diagnostics.log(.storage, "First launch after install; deleted \(stored.count) Keychain cookie items")
            } else {
                inKeychain = nil
                Diagnostics.log(.storage, "First launch after install; Keychain cookie items could not be deleted")
            }
        }
        guard let store = defaultCookieStore() else { return }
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
        pendingBackup?.cancel()
        pendingBackup = Task {
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled else { return }
            await backUpNow()
        }
    }

    /// Writes the backup now (the app is going to the background). Until the launch restore has
    /// finished it writes nothing; the backup then runs once the restore is done.
    static func backUpNow() async {
        pendingBackup?.cancel()
        pendingBackup = nil
        guard gate.requestBackup() else { return }
        guard let store = defaultCookieStore() else { return }
        let startedIn = generation
        let cookies = await allCookies(in: store).compactMap(BackedUpCookie.init)
        let chunks = CookieBackup.chunks(of: CookieBackup.selection(cookies, now: Date()))
        guard generation == startedIn, chunks != lastWritten else { return }
        if writeChunks(chunks) {
            lastWritten = chunks
        } else {
            Diagnostics.log(.storage, "Cookie backup could not be written to the Keychain")
        }
    }

    /// Clear Cookies & Website Data: the copy goes with the cookies.
    static func deleteBackup() {
        pendingBackup?.cancel()
        pendingBackup = nil
        generation += 1
        // writeChunks counts errSecItemNotFound as success. Any other failure leaves the old
        // copy in the Keychain: say so, and forget what was written, so the next backup
        // replaces it rather than skipping as unchanged.
        if writeChunks([]) {
            lastWritten = []
        } else {
            lastWritten = nil
            Diagnostics.log(.storage, "Cookie backup could not be deleted from the Keychain")
        }
    }

    // MARK: WebKit

    private static func defaultCookieStore() -> WebKitHTTPCookieStore? {
        guard WebKitRuntime.hasCookieStore else { return nil }
        return WebKitRuntime.websiteDataStore?.defaultDataStore().httpCookieStore
    }

    private static func allCookies(in store: WebKitHTTPCookieStore) async -> [HTTPCookie] {
        await withCheckedContinuation { continuation in
            store.getAllCookies { continuation.resume(returning: $0) }
        }
    }

    // MARK: Keychain

    /// Every chunk in order, or what is there when an index is missing (the decoder then
    /// rejects the backup as a whole).
    private static func readChunks() -> [Data] {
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
    private static func writeChunks(_ chunks: [Data]) -> Bool {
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
