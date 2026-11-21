import BrowserCore
import BrowserStore
import Foundation

// The template a change of a stored format copies (docs/storage.md, Migrations). To add one:
//
// 1. Copy the step below into `StoreFormat.app`'s steps (BrowserStore/StoreMigrations.swift),
//    raise `current` by one, and set `from` to the old `current`.
// 2. Decide on purpose: `.migrate` keeps the data in its new shape; `.drop` deletes the suites it
//    names, unread, and the scope starts empty there. Before 1.0 either is allowed; say which and
//    why in `why` and in the commit.
// 3. Name in `suites` every suite the step reads, writes or retires, and nothing else. A suite it
//    makes under a new name goes into `ProfilePaths.isCurrentSuite`, or the layout sweep deletes it.
// 4. Keep it idempotent: run again on what it left, whole or halfway (a kill between the write and
//    the number), it must give the same result. Leave a value it cannot read as it is.
// 5. Copy the template's tests (StoreMigrationsTests, "Template"): a fixture written by today's
//    code, migrated and compared with what the new code reads, then run twice and halfway.
//
// This one moves a keep list to another key and renames a setting: a blob's key is in its
// checksum, so a list that changes key is opened under the old key and sealed again under the new.

enum StoreStepTemplate {
    static let oldList = "library.bookmarks"
    static let newList = "library.bookmarksMoved"
    static let oldSetting = "settings.exampleOld"
    static let newSetting = "settings.exampleNew"

    static let migrate = StoreStep(
        from: 4, why: "the bookmarks moved to another key, a setting was renamed",
        suites: { scope, bundleID in
            guard case .profile(let id) = scope else { return [] }
            return [ProfilePaths(id: id).keepSuiteName(bundleID: bundleID)]
        },
        change: .migrate { suites in
            for (suite, var domain) in suites {
                // A blob that does not open stays where it is, for the stores to keep read-only. A
                // new key already there (a halfway run, or a run after this step failed) is kept.
                if let blob = domain[oldList] as? Data, let json = try? CompactBlob.decode(blob, key: oldList) {
                    if domain[newList] == nil { domain[newList] = CompactBlob.encode(json, codec: .lzma, key: newList) }
                    domain[oldList] = nil
                }
                if let value = domain[oldSetting] {
                    domain[newSetting] = domain[newSetting] ?? value
                    domain[oldSetting] = nil
                }
                suites[suite] = domain
            }
        })

    /// The drop the same change could make instead: history, the tabs and the hot pages go, the
    /// keep suite stays.
    static let drop = StoreStep(
        from: 4, why: "the churn lists changed shape; not kept",
        suites: { scope, bundleID in
            guard case .profile(let id) = scope else { return [] }
            let paths = ProfilePaths(id: id)
            return [paths.churnSuiteName(bundleID: bundleID), paths.hotSuiteName(bundleID: bundleID)]
        }, change: .drop)
}
