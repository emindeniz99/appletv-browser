import Foundation
import Testing

@testable import BrowserCore

private let day = Date(timeIntervalSinceReferenceDate: 800_000_000)

private func url(_ text: String) -> URL { URL(string: text)! }

private func page(_ number: Int, _ address: String, read: Bool = false) -> SavedPage {
    SavedPage(
        id: BookmarkID.uuid(number), title: "Page \(number)", url: url(address), dateAdded: day,
        dateRead: read ? day.addingTimeInterval(60) : nil)
}

/// Save for Later (DESIGN.md, The toolbar: Share; docs/storage.md, What lives where). The list is
/// what the person chose to keep, so it must never lose a page silently: a page saved twice stays
/// one row, a full list refuses rather than trims, and a backup or an iCloud copy brings back
/// exactly the pages and their read marks.
@Suite struct SavedPagesTests {
    // MARK: The list

    @Test("A saved page goes first, newest saved first, with the site's name when it has no title")
    func addAndOrder() {
        var list = SavedPages()
        let result1 = list.save(title: "First", url: url("https://a.example/one"), now: day)
        #expect(result1 == .added)
        let result2 = list.save(title: "", url: url("https://b.example/two"), now: day.addingTimeInterval(1))
        #expect(result2 == .added)
        #expect(list.pages.map(\.url.absoluteString) == ["https://b.example/two", "https://a.example/one"])
        #expect(list.pages[0].title == "b.example", "an empty title becomes the site's, as a bookmark's does")
        #expect(list.pages.allSatisfy { !$0.isRead }, "a page is saved unread")
        #expect(list.contains(url("https://a.example/one")))
    }

    @Test("Saving an address that is saved already makes no second row: it goes first again, unread")
    func duplicateAddress() {
        var list = SavedPages()
        _ = list.save(title: "Article", url: url("https://a.example/story"), now: day)
        _ = list.save(title: "Other", url: url("https://b.example/"), now: day)
        let first = list.pages.last!.id
        let result3 = list.setRead(true, id: first, now: day)
        #expect(result3)
        // The same page by another spelling of its address (`normalizedForComparison`).
        let result4 = list.save(title: "Article, updated", url: url("https://a.example/story/"), now: day)
        #expect(result4 == .again)
        #expect(list.pages.count == 2)
        #expect(list.pages[0].id == first, "the same row, so the phone's id still names it")
        #expect(list.pages[0].title == "Article, updated")
        #expect(!list.pages[0].isRead, "saved again means to read again")
    }

    /// docs/bugs/2026-12-07-address-case-merges-pages.md: the series and the star are two articles.
    @Test("Two pages whose paths differ only in case are saved as two rows")
    func pathCaseIsAnotherPage() {
        var list = SavedPages()
        _ = list.save(title: "Series", url: url("https://en.wikipedia.org/wiki/Red_Dwarf"), now: day)
        let second = list.save(title: "Star", url: url("https://en.wikipedia.org/wiki/Red_dwarf"), now: day)
        #expect(second != .again)
        #expect(list.pages.count == 2)
        #expect(list.contains(url("https://en.wikipedia.org/wiki/Red_dwarf")))
        #expect(!list.contains(url("https://en.wikipedia.org/wiki/RED_DWARF")))
    }

    @Test("Only web pages can be saved: there is nothing to open again for another address")
    func webPagesOnly() {
        var list = SavedPages()
        let result5 = list.save(title: "A file", url: url("file:///tmp/a.pdf"))
        #expect(result5 == .notWebPage)
        let result6 = list.save(title: "Data", url: url("data:text/plain,hi"))
        #expect(result6 == .notWebPage)
        #expect(list.pages.isEmpty)
    }

    @Test("Remove takes the page away by its id or its address, and says when nothing was there")
    func remove() {
        var list = SavedPages([
            page(1, "https://a.example/"), page(2, "https://b.example/"), page(3, "https://c.example/"),
        ])
        let result7 = list.remove(ids: [BookmarkID.uuid(2)])
        #expect(result7 == 1)
        let result8 = list.remove(url: url("https://c.example"))
        #expect(result8)
        let result9 = list.remove(url: url("https://c.example"))
        #expect(!result9)
        #expect(list.pages.map(\.id) == [BookmarkID.uuid(1)])
        let result10 = list.remove(ids: [BookmarkID.uuid(9)])
        #expect(result10 == 0)
    }

    @Test("Opening a saved page marks it read in place; Mark as Unread brings it back to the shelf")
    func markRead() {
        var list = SavedPages([page(1, "https://a.example/"), page(2, "https://b.example/")])
        #expect(list.unread.count == 2)
        let result11 = list.opened(url("https://b.example/"), now: day)
        #expect(result11)
        let result12 = list.opened(url("https://b.example/"), now: day)
        #expect(!result12, "read already")
        let result13 = list.opened(url("https://elsewhere.example/"), now: day)
        #expect(!result13, "not saved")
        #expect(list.pages.map(\.id) == [BookmarkID.uuid(1), BookmarkID.uuid(2)], "its place does not change")
        #expect(list.unread.map(\.id) == [BookmarkID.uuid(1)], "the shelf shows only what is left to read")
        let result14 = list.setRead(false, id: BookmarkID.uuid(2))
        #expect(result14)
        let result15 = list.setRead(false, id: BookmarkID.uuid(2))
        #expect(!result15, "unread already")
        #expect(list.unread.count == 2)
    }

    @Test("Past its share a new page is refused and nothing saved is dropped")
    func fullRefuses() {
        var list = SavedPages()
        var count = 0
        // Addresses that do not compress fill the bytes before the count.
        while list.save(title: "Page \(count)", url: url("https://a.example/" + TestText.random(400, seed: count)))
            == .added
        {
            count += 1
        }
        #expect(count > 10 && count < DefaultsBudget.savedPages.maxItems)
        let before = list.pages
        // Another page of the same kind: the one that did not fit, kept out with nothing trimmed.
        let result16 = list.save(
            title: "One more", url: url("https://b.example/" + TestText.random(400, seed: 99_999)))
        #expect(result16 == .full)
        #expect(list.pages == before)
        #expect(ListJSON.measuredSize(list.pages) <= DefaultsBudget.savedPages.maxBytes)
    }

    @Test("500 typical pages fit the share as stored, and the share counts what is stored")
    func typicalPagesFit() throws {
        let pages = (0..<500).map {
            SavedPage(
                id: BookmarkID.uuid($0 + 1), title: "An article with a typical headline, number \($0)",
                url: url(TestText.typicalURL($0)), dateAdded: day.addingTimeInterval(Double($0) * 3_600),
                dateRead: $0 % 3 == 0 ? day : nil)
        }
        #expect(DefaultsBudget.fits(pages, in: DefaultsBudget.savedPages))
        let stored = CompactBlob.encode(
            try #require(SavedPageRows.encode(pages)), codec: .lzma, key: BackupKeys.savedPages
        )
        .count
        print("500 typical saved pages: \(stored / 1024) KB stored of the share's 24 KB")
        #expect(stored == ListJSON.measuredSize(pages))
    }

    // MARK: Rows

    @Test("The rows keep every field, read marks included, and ids stay the same across a save")
    func rowsRoundTrip() throws {
        let pages = [page(1, "https://a.example/", read: true), page(2, "https://b.example/x")]
        let read = try #require(SavedPageRows.decode(SavedPageRows.encode(pages)))
        #expect(read == pages)
        let fresh = SavedPage(title: "New", url: url("https://c.example/"), dateAdded: day)
        let numbered = try #require(SavedPageRows.decode(SavedPageRows.encode([fresh] + pages)))
        #expect(numbered[0].id == BookmarkID.uuid(3), "a page made this run gets the next free number")
    }

    @Test("A newer build's list does not read, so it is never written over; a bad row is dropped, not the list")
    func newerAndDamagedRows() {
        let newer = Data(#"{"v":2,"r":[]}"#.utf8)
        #expect(SavedPageRows.decode(newer) == nil)
        let mixed = Data(
            #"{"v":1,"r":[{"n":1,"u":"https://a.example/","t":"A","d":1},{"n":2,"u":"javascript:1","t":"B","d":1},{"n":3}]}"#
                .utf8)
        #expect(SavedPageRows.decode(mixed)?.map(\.title) == ["A"])
    }

    // MARK: Backup

    @MainActor private func backUp(_ profile: MemoryProfile) throws -> BackupFile {
        let file = BackupFile(
            build: "test", created: day, profile: BackupProfileInfo(name: "Me"),
            sections: ProfileBackup.contents(of: profile, sections: [.bookmarks]))
        return try ProfileBackup.decode(ProfileBackup.encode(file)).get()
    }

    @MainActor private func restore(_ file: BackupFile, into profile: MemoryProfile, mode: RestoreMode) -> RestorePlan {
        let current = ProfileBackup.contents(of: profile, sections: [.bookmarks])
        let plan = ProfileBackup.plan(file.sections, current: current, sections: [.bookmarks], mode: mode)
        ProfileBackup.write(plan, to: profile)
        return plan
    }

    @MainActor private func saved(_ profile: MemoryProfile) -> [SavedPage] {
        SavedPageRows.decode(profile.stored[BackupKeys.savedPages] as? Data) ?? []
    }

    @Test("A backup carries the saved pages with the bookmarks, and restores them as they were")
    @MainActor func backupRoundTrip() throws {
        let original = MemoryProfile()
        let pages = [page(1, "https://a.example/", read: true), page(2, "https://b.example/")]
        original.stored[BackupKeys.savedPages] = SavedPageRows.encode(pages)
        original.stored[BackupKeys.bookmarks] = BookmarkRows.encode([
            BackupBookmark(title: "Mark", url: url("https://m.example/"), isFavorite: true, dateAdded: day)
        ])
        let file = try backUp(original)
        #expect(file.sections.savedPages == pages)
        #expect(ProfileBackup.summary(of: file.sections)[.bookmarks]?.parts["savedPages"] == 2)

        let empty = MemoryProfile()
        let plan = restore(file, into: empty, mode: .merge)
        #expect(saved(empty) == pages, "the read marks come back too")
        #expect(plan.report[.bookmarks]?.added == 3, "one bookmark and two saved pages")
    }

    @Test("Merge keeps the pages here and adds the file's others; Replace takes the file's list")
    @MainActor func mergeAndReplace() throws {
        let source = MemoryProfile()
        source.stored[BackupKeys.savedPages] = SavedPageRows.encode([
            page(1, "https://a.example/"), page(2, "https://b.example/"),
        ])
        let file = try backUp(source)

        let here = MemoryProfile()
        here.stored[BackupKeys.savedPages] = SavedPageRows.encode([
            page(1, "https://b.example/", read: true), page(2, "https://c.example/"),
        ])
        let merged = restore(file, into: here, mode: .merge)
        #expect(
            saved(here).map(\.url.absoluteString) == [
                "https://b.example/", "https://c.example/", "https://a.example/",
            ])
        #expect(saved(here)[0].isRead, "what is here keeps its read mark")
        #expect(merged.report[.bookmarks]?.kept == 1)

        _ = restore(file, into: here, mode: .replace)
        #expect(saved(here).map(\.url.absoluteString) == ["https://a.example/", "https://b.example/"])
    }

    @Test("A file made before Save for Later leaves the saved pages alone, even with Replace")
    @MainActor func olderFileLeavesSavedPages() throws {
        let here = MemoryProfile()
        here.stored[BackupKeys.savedPages] = SavedPageRows.encode([page(1, "https://keep.example/")])
        let json = #"""
            {"format":"web-browser-profile-backup","version":1,"sections":{"bookmarks":[
            {"id":"00000000-0000-0000-0000-000000000001","title":"Old","url":"https://old.example/","isFavorite":false,"dateAdded":800000000}]}}
            """#
        let file = try ProfileBackup.decode(Data(json.utf8)).get()
        _ = restore(file, into: here, mode: .replace)
        #expect(saved(here).map(\.url.absoluteString) == ["https://keep.example/"])
        #expect(
            (BookmarkRows.decode(here.stored[BackupKeys.bookmarks] as? Data) ?? []).map(\.url.absoluteString)
                == ["https://old.example/"])
    }

    // MARK: iCloud

    @Test("Saved pages sync in a key of their own, and neither unit's change touches the other's list")
    @MainActor func iCloudUnits() throws {
        let profile = Profile(id: Profile.defaultID, name: "Me", avatar: ProfileAvatar(symbol: 0, color: 0))
        let source = MemoryProfile()
        source.stored[BackupKeys.savedPages] = SavedPageRows.encode([page(1, "https://a.example/", read: true)])
        source.stored[BackupKeys.bookmarks] = BookmarkRows.encode([
            BackupBookmark(title: "Mark", url: url("https://m.example/"), isFavorite: false, dateAdded: day)
        ])
        let key = try #require(ICloudKeys.key(Profile.defaultID, .savedPages))
        #expect(key == "webbrowser.p.default.savedPages")
        let unit = ICloudContent.read(.savedPages, of: source, profile: profile)
        let stored = ICloudRecords.encode(unit, key: key, time: 1)
        let read = try ICloudRecords.decode(stored, key: key).get()
        #expect(read.c.savedPageList == SavedPageRows.decode(source.stored[BackupKeys.savedPages] as? Data))

        // Replace of the saved pages from iCloud: the bookmarks here stay.
        let target = MemoryProfile()
        target.stored[BackupKeys.bookmarks] = BookmarkRows.encode([
            BackupBookmark(title: "Mine", url: url("https://mine.example/"), isFavorite: false, dateAdded: day)
        ])
        _ = read.c.apply(.savedPages, to: target, firstContact: false, context: RestoreContext())
        #expect(saved(target).map(\.url.absoluteString) == ["https://a.example/"])
        #expect(saved(target)[0].isRead)
        #expect(
            (BookmarkRows.decode(target.stored[BackupKeys.bookmarks] as? Data) ?? []).map(\.url.absoluteString)
                == ["https://mine.example/"])

        // Replace of the bookmarks from iCloud: the saved pages here stay.
        let marks = ICloudContent.read(.bookmarks, of: source, profile: profile)
        _ = marks.apply(.bookmarks, to: target, firstContact: false, context: RestoreContext())
        #expect(saved(target).map(\.url.absoluteString) == ["https://a.example/"])
    }
}
