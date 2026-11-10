//
//  AddOnCopy.swift
//  Browser
//
//  The add-on code (userscripts with their `@require` and `@resource` files, extensions'
//  downloaded files) lives in the profile's Caches, which tvOS may empty, so a copy is kept in
//  UserDefaults suites of its own (`FileVault` in BrowserStore, docs/storage.md, Add-on code). Not
//  the Keychain: its items outlive the app, so a deleted app would leave megabytes there for good.
//  A launch puts back what a purge took (`ProfileStorage.restoreAddOns`); a change to the add-ons
//  and the app going to the background copy what changed.
//

import BrowserCore
import BrowserStore
import Foundation

@MainActor
enum AddOnCopy {
    /// Suites for the copy, each held under `StoreShelf.suiteCapacity`.
    static let suiteCount = 10
    /// The add-ons' own share, apart from the store's, so a large extension never pushes history
    /// out: 3 MB per profile by the per-suite rule; with the app-wide rule (untested on the TV)
    /// only small userscripts fit its 128 KB.
    static var share: Int {
        UserDefaults.standard.bool(forKey: "WBStoreBudgetAppWide") ? 128 * 1024 : 3 * 1024 * 1024
    }
    static let userscripts = "u"
    static let extensions = "e"

    private static let queue = DispatchQueue(label: "local.appletvbrowser.addon-copy", qos: .utility)
    private static var pending: DispatchWorkItem?
    private static var lastCachesOnly: Set<String> = []

    /// Starts following the active profile's add-ons: a change copies them a second later.
    static func start() {
        NotificationCenter.default.addObserver(forName: .addOnsDidChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { syncSoon(ProfileStorage.current) }
        }
    }

    /// Copies what changed in `storage`'s add-on folders, a second after the last call.
    static func syncSoon(_ storage: ProfileStorage, delay: TimeInterval = 1) {
        guard let vault = storage.addOnVault else { return }
        pending?.cancel()
        let item = DispatchWorkItem { run(vault) }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    /// Copies at once and waits (the app going to the background).
    static func syncNow(_ storage: ProfileStorage) {
        pending?.cancel()
        guard let vault = storage.addOnVault else { return }
        let report = queue.sync { vault.sync() }
        logged(report)
    }

    private static func run(_ vault: FileVault) {
        queue.async {
            let report = vault.sync()
            DispatchQueue.main.async { MainActor.assumeIsolated { logged(report) } }
        }
    }

    private static func logged(_ report: FileVault.Report) {
        if report.written > 0 || report.removed > 0 {
            Diagnostics.log(
                .storage,
                "Add-on copy: \(report.written) files written, \(report.removed) removed, "
                    + "\((report.storedBytes + 1023) / 1024) KB in UserDefaults")
        }
        let only = Set(report.cachesOnly.keys)
        if only != lastCachesOnly {
            for (addOn, bytes) in report.cachesOnly.sorted(by: { $0.key < $1.key }) {
                Diagnostics.log(
                    .storage,
                    "Add-on \(addOn) (\(bytes / 1024) KB) is larger than the add-ons' share in UserDefaults; "
                        + "it stays in Caches only")
            }
            lastCachesOnly = only
        }
    }

    /// Whether Settings should mark the add-on Only in Cache.
    static func isCachesOnly(userscript id: String) -> Bool {
        ProfileStorage.current.addOnVault?.isCachesOnly(prefix: userscripts, item: id) ?? false
    }

    static func isCachesOnly(extension id: String) -> Bool {
        ProfileStorage.current.addOnVault?.isCachesOnly(prefix: extensions, item: id + ".bin") ?? false
    }
}
