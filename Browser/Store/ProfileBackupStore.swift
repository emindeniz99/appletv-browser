//
//  ProfileBackupStore.swift
//  Browser
//
//  The active profile's places as a backup reads them and a restore writes them (`BackupSource`,
//  `BackupSink` in BrowserCore; docs/storage.md, Backup): its keep suite, its add-on folders in
//  Caches and its store. BrowserCore decides what is asked for; this only answers. A value is read
//  from the suite's own domain (`KeepDefaults.ownValue`), so a registered default or a launch
//  argument never passes for something the profile chose.
//
//  A restore writes while nothing of the profile is open (`ProfileSwitch.reopen`): the libraries,
//  lists and settings that hold the profile in memory are made again from what is written here.
//

import BrowserCore
import BrowserStore
import Foundation

@MainActor final class ProfileBackupStore: BackupSource, BackupSink {
    private let context: ProfileContext

    init(context: ProfileContext = .current) {
        self.context = context
        #if DEBUG
            // BackupSettings copies the raw values of these app enums, which BrowserCore cannot see.
            let enums: [String: [String]] = [
                "settings.arrowButtons": ArrowButtons.allCases.map(\.rawValue),
                "settings.pageMargins": PageMargins.allCases.map(\.rawValue),
            ]
            assert(enums == BackupSettings.appChoices, "BackupSettings.appChoices no longer matches the app's enums")
        #endif
    }

    // MARK: Reading

    func storedValue(forKey key: String) -> Any? {
        // The stored value alone, never a registered default or a launch argument; a list opened.
        (context.storage.defaults as? KeepDefaults)?.ownValue(forKey: key)
    }

    func addOnFile(_ path: String) -> Data? {
        url(for: path).flatMap { try? Data(contentsOf: $0) }
    }

    func scriptValues(owner: String) -> [String: String] { context.store.scriptValues(owner: owner) }

    /// The tabs as last saved; the caller saves the session first.
    func openTabs() -> [BackupTab] {
        guard let session = context.store.session() else { return [] }
        return session.tabs.map {
            BackupTab(url: $0.url, title: $0.title, selected: $0.id == session.selected ? true : nil)
        }
    }

    func history() -> [BackupVisit] { context.store.allHistory() }
    func recentSearches() -> [RecentSearch] { context.store.allRecentSearches() }
    func videoPositions() -> [BackupVideoPosition] { context.store.allPlaybackPositions() }
    func subtitleDelays() -> [BackupSubtitleDelay] { context.store.allSubtitleDelays() }

    // MARK: Writing

    func setStoredValue(_ value: Any?, forKey key: String) {
        if let value {
            context.storage.defaults.set(value, forKey: key)
        } else {
            context.storage.defaults.removeObject(forKey: key)
        }
    }

    func writeAddOnFile(_ data: Data, to path: String) -> Bool {
        guard let url = url(for: path) else { return false }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            Diagnostics.log(.storage, "A restored add-on file could not be written: \(error.localizedDescription)")
            return false
        }
    }

    func removeAddOnFiles(at path: String) {
        guard let url = url(for: path) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    func replaceScriptValues(_ values: [String: String], owner: String) {
        context.store.removeScriptValues(owner: owner)
        for (key, value) in values { context.store.setScriptValue(value, forKey: key, owner: owner) }
    }

    func restoreTabs(_ write: TabWrite) { context.store.restoreTabs(write) }
    func restoreHistory(_ write: StoreWrite<BackupVisit>) { context.store.restoreHistory(write) }
    func restoreSearches(_ write: StoreWrite<RecentSearch>) { context.store.restoreSearches(write) }
    func restoreVideo(_ write: VideoWrite) { context.store.restoreVideo(write) }

    /// A path of `AddOnPaths` in the profile's folders; nil for Guest, which has none, and for
    /// anything else.
    private func url(for path: String) -> URL? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2, !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { return nil }
        let folder: URL?
        switch parts[0] {
        case "Userscripts": folder = context.storage.userscriptsFolder
        case "Extensions": folder = context.storage.extensionsFolder
        default: return nil
        }
        return parts.dropFirst().reduce(folder) { $0?.appending(path: $1) }
    }
}
