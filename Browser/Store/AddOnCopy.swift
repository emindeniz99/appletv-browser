//
//  AddOnCopy.swift
//  Browser
//
//  The add-on code (userscripts with their `@require` and `@resource` files, extensions'
//  downloaded files) lives in the profile's Caches, which tvOS may empty, so a copy is kept in
//  UserDefaults suites of its own (`FileVault` in BrowserStore, docs/storage.md, Add-on code). Not
//  the Keychain: its items outlive the app, so a deleted app would leave megabytes there for good.
//  A launch puts back what a purge took (`ProfileStorage.restoreAddOns`); a change to the add-ons
//  and the app going to the background copy what changed. Add-ons with no address go into the
//  copy first, and one that would not fit is refused before it is saved (`fits`); one from an
//  address may stay in Caches only, and after a purge `AddOnRefetch` fetches it again.
//

import BrowserCore
import BrowserStore
import Foundation

@MainActor
enum AddOnCopy {
    /// Suites for the copy, each held under `StoreShelf.suiteCapacity`.
    static let suiteCount = 10
    /// The add-ons' own share, apart from the other suites, so a large extension never pushes
    /// history out: 3 MB per profile.
    static let share = 3 * 1024 * 1024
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
        let item = DispatchWorkItem { run(vault, required: required(storage)) }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    /// Copies at once and waits (the app going to the background).
    static func syncNow(_ storage: ProfileStorage) {
        pending?.cancel()
        guard let vault = storage.addOnVault else { return }
        let required = required(storage)
        let report = queue.sync { vault.sync(required: required) }
        logged(report)
    }

    private static func run(_ vault: FileVault, required: Set<String>) {
        queue.async {
            let report = vault.sync(required: required)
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

    /// The add-ons of the active profile with no address to fetch them from again, by their name
    /// in the copy: they go in first.
    static func required(_ storage: ProfileStorage) -> Set<String> {
        guard storage.id == ProfileStorage.current.id else { return [] }
        let scripts = UserscriptLibrary.shared.scripts.filter { !$0.isBuiltIn && !$0.canBeFetchedAgain }
        let files = ExtensionLibrary.shared.extensions.filter { !$0.canBeFetchedAgain }
        return Set(scripts.map { userscripts + "/" + $0.id } + files.map { extensions + "/" + $0.id + ".bin" })
    }

    /// Whether a userscript with no address, with `files`, fits the copy beside the other add-ons
    /// that have none. Guest keeps no copy, so anything fits there.
    static func fits(userscript id: String, files: [Data]) -> Bool {
        fits(userscripts + "/" + id, bytes: files.reduce(0) { $0 + FileVault.storedSize(of: $1) })
    }

    static func fits(extension id: String, data: Data) -> Bool {
        fits(extensions + "/" + id + ".bin", bytes: FileVault.storedSize(of: data))
    }

    private static func fits(_ addOn: String, bytes: Int) -> Bool {
        let storage = ProfileStorage.current
        guard let vault = storage.addOnVault else { return true }
        let fits = vault.fits(addOn: addOn, storedBytes: bytes, required: required(storage))
        if !fits {
            Diagnostics.log(
                .storage,
                "Add-on \(addOn) (\(bytes / 1024) KB) has no address and does not fit the add-on copy; refused")
        }
        return fits
    }

    /// Whether Settings should mark the add-on Only in Cache.
    static func isCachesOnly(userscript id: String) -> Bool {
        ProfileStorage.current.addOnVault?.isCachesOnly(prefix: userscripts, item: id) ?? false
    }

    static func isCachesOnly(extension id: String) -> Bool {
        ProfileStorage.current.addOnVault?.isCachesOnly(prefix: extensions, item: id + ".bin") ?? false
    }
}
