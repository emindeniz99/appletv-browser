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
import os

enum CookieVault {

    /// Keychain items of the backup: one generic password per chunk, the account is its index.
    private static let service = (Bundle.main.bundleIdentifier ?? "local.appletvbrowser") + ".cookie-backup"
    /// A backup waits this long after a navigation, so a burst of page loads writes once.
    private static let debounce: Duration = .seconds(5)
    /// A launch waits at most this long for WebKit before loading pages anyway.
    private static let restoreTimeout: Duration = .seconds(3)

    private static let log = Logger(subsystem: "local.appletvbrowser", category: "cookies")
    private static var pendingBackup: Task<Void, Never>?
    /// Bumped by `deleteBackup`, so a backup that read the cookies before data was cleared
    /// never writes them back.
    private static var generation = 0
    /// What the Keychain holds now, so an unchanged set of cookies is not written again.
    private static var lastWritten: [Data]?

    // MARK: Restore

    /// Puts back every backed-up cookie that WebKit's store lost. Runs once at launch, before
    /// the first page loads; gives up after `restoreTimeout` so a stuck WebKit cannot hold the
    /// browser on a black screen.
    static func restoreMissingCookies() async {
        let restore = Task { await restore() }
        let timeout = Task {
            try? await Task.sleep(for: restoreTimeout)
            restore.cancel()
        }
        await restore.value
        timeout.cancel()
    }

    private static func restore() async {
        guard let store = defaultCookieStore() else { return }
        let chunks = readChunks()
        lastWritten = chunks
        guard let backup = CookieBackup.cookies(fromChunks: chunks) else {
            log.error("Cookie backup unreadable (\(chunks.count) items); nothing restored")
            return
        }
        guard !backup.isEmpty else { return }
        let present = Set(await allCookies(in: store).map(BackedUpCookie.identity(of:)))
        let missing = CookieBackup.missing(backup, present: present, now: Date())
        for cookie in missing {
            guard !Task.isCancelled, let http = cookie.httpCookie else { continue }
            await withCheckedContinuation { continuation in
                store.setCookie(http) { continuation.resume() }
            }
        }
        if !missing.isEmpty {
            log.notice("Restored \(missing.count) of \(backup.count) backed-up cookies")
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

    /// Writes the backup now (the app is going to the background).
    static func backUpNow() async {
        pendingBackup?.cancel()
        pendingBackup = nil
        guard let store = defaultCookieStore() else { return }
        let startedIn = generation
        let cookies = await allCookies(in: store).compactMap(BackedUpCookie.init)
        let chunks = CookieBackup.chunks(of: CookieBackup.selection(cookies, now: Date()))
        guard generation == startedIn, chunks != lastWritten else { return }
        if writeChunks(chunks) {
            lastWritten = chunks
        } else {
            log.error("Cookie backup could not be written to the Keychain")
        }
    }

    /// Clear Cookies & Website Data: the copy goes with the cookies.
    static func deleteBackup() {
        pendingBackup?.cancel()
        pendingBackup = nil
        generation += 1
        _ = writeChunks([])
        lastWritten = []
    }

    // MARK: WebKit

    private static func defaultCookieStore() -> WebKitHTTPCookieStore? {
        WebKitRuntime.websiteDataStore?.defaultDataStore().httpCookieStore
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
