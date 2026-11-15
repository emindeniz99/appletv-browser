import BrowserCore
import Foundation
import Testing

@testable import BrowserStore

/// Save for Later lives in each profile's keep suite, beside the bookmarks (docs/storage.md, What
/// lives where). A profile is one person's: a page one person saved must never show in another's
/// list, and the list must come back after a relaunch as it was left.
@Suite(.serialized) struct SavedPagesStoreTests {
    private final class Profile {
        let suite = "BrowserTests.saved.\(UUID().uuidString)"
        func open() throws -> KeepDefaults { try #require(KeepDefaults(suite: suite, copyFile: nil)) }
        deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }
    }

    @Test("Each profile keeps its own list, and a relaunch reads it back with its read marks")
    func perProfile() throws {
        let kids = Profile()
        let me = Profile()
        var mine = SavedPages()
        _ = mine.save(title: "Recipe", url: URL(string: "https://food.example/soup")!)
        _ = mine.save(title: "Film review", url: URL(string: "https://films.example/review")!)
        let opened = mine.opened(URL(string: "https://food.example/soup")!)
        #expect(opened)
        #expect(try me.open().storeSavedPages(mine))

        #expect(try kids.open().storedSavedPages() == nil, "another profile's suite holds none of it")
        let reopened = try #require(try me.open().storedSavedPages())
        #expect(reopened.pages.map(\.url.absoluteString) == mine.pages.map(\.url.absoluteString))
        #expect(reopened.pages.map(\.isRead) == [false, true])
        // Sealed in the suite as every keep list is, under its own key.
        #expect(UserDefaults.standard.persistentDomain(forName: me.suite)?[BackupKeys.savedPages] is Data)
    }

    @Test("A list a newer build wrote stays as it is: it reads as none, and the run cannot write over it")
    func newerListIsKept() throws {
        let me = Profile()
        let keep = try me.open()
        #expect(keep.save(Data(#"{"v":9,"r":[]}"#.utf8), forKey: BackupKeys.savedPages))
        let again = try me.open()
        #expect(again.storedSavedPages() == nil)
        var list = SavedPages()
        _ = list.save(title: "New", url: URL(string: "https://a.example/")!)
        #expect(!again.storeSavedPages(list), "read-only for the run")
    }
}
