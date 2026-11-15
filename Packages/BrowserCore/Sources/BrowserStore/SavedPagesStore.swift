//
//  SavedPagesStore.swift
//  BrowserStore
//
//  Save for Later in a profile's keep suite (`library.savedPages`, docs/storage.md, What lives
//  where), beside the bookmarks: each profile's own suite, so each profile has its own list, and
//  Guest, whose defaults live in memory, writes none.
//

import BrowserCore
import Foundation

extension UserDefaults {
    /// The saved pages as stored; nil when there are none. A list this build cannot read stays as
    /// it is, read-only for the run (`storedList`), so the empty list a run starts with never
    /// replaces it.
    public func storedSavedPages() -> SavedPages? {
        storedList(forKey: BackupKeys.savedPages, decode: SavedPageRows.decode).map(SavedPages.init)
    }

    /// Writes the saved pages; false when the suite refused them (its cap, a read-only list).
    @discardableResult
    public func storeSavedPages(_ list: SavedPages) -> Bool {
        guard let data = SavedPageRows.encode(list.pages) else { return false }
        return trySet(data, forKey: BackupKeys.savedPages)
    }
}
