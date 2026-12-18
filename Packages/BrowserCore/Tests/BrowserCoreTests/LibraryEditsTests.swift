import Foundation
import Testing

@testable import BrowserCore

/// A bookmark with the fields the app's `Bookmark` keeps that matter to the budget.
struct LibraryMark: LibraryBookmark, Equatable {
    var id = UUID()
    var title: String
    var url: URL
    var isFavorite: Bool
    var opensAsApp: Bool?
}

private func mark(_ title: String, _ host: String, favorite: Bool = false) -> LibraryMark {
    LibraryMark(title: title, url: URL(string: "https://\(host)/")!, isFavorite: favorite)
}

private func records(_ change: BookmarkBatch.Change<LibraryMark>) -> [LibraryMark]? {
    if case .done(let records) = change { return records }
    return nil
}

/// The phone's Library edits many bookmarks with one command (docs/remote.md, The Library on the
/// phone). Each edit applies to the ids it names and nothing else, so a list the phone has not
/// refreshed cannot change a bookmark it did not mean, and none may push the bookmarks past their
/// share of the defaults budget.
@Suite struct BookmarkBatchTests {
    let a = mark("Alpha", "a.example", favorite: true)
    let b = mark("bravo", "b.example")
    let c = mark("Charlie", "c.example", favorite: true)
    var all: [LibraryMark] { [a, b, c] }

    @Test("Delete takes exactly the named bookmarks; ids that are gone are ignored, and none left at all is gone")
    func delete() {
        #expect(records(BookmarkBatch.deleting(all, ids: [a.id, c.id, UUID()])) == [b])
        #expect(BookmarkBatch.deleting(all, ids: [UUID()]) == .gone)
    }

    @Test("Make Favorite keeps each bookmark in its place, so it joins the favourites where its bookmark is")
    func makeFavorite() throws {
        let changed = try #require(records(BookmarkBatch.favoriting(all, ids: [b.id], on: true)))
        #expect(changed.map(\.id) == [a.id, b.id, c.id])
        #expect(changed.filter(\.isFavorite).map(\.title) == ["Alpha", "bravo", "Charlie"])
        let removed = try #require(records(BookmarkBatch.favoriting(all, ids: [a.id, c.id], on: false)))
        #expect(removed.allSatisfy { !$0.isFavorite })
        #expect(removed.count == 3, "Remove from Favorites keeps the bookmarks")
        #expect(BookmarkBatch.favoriting(all, ids: [UUID()], on: true) == .gone)
    }

    @Test("Delete All on Favorites takes only the favourites; on Bookmarks, everything")
    func deleteAll() {
        #expect(BookmarkBatch.deletingAll(all, favoritesOnly: true) == [b])
        #expect(BookmarkBatch.deletingAll(all, favoritesOnly: false).isEmpty)
    }

    @Test("Sort A–Z orders the favourites by title as a person reads them, in their own places only")
    func sort() {
        let z = mark("zulu 10", "z.example", favorite: true)
        let z2 = mark("Zulu 9", "z2.example", favorite: true)
        let e = mark("Éclair", "e.example", favorite: true)
        let other = mark("aaa not a favourite", "n.example")
        let sorted = BookmarkBatch.sortingFavorites([z, other, z2, e, a], locale: Locale(identifier: "en_US"))
        #expect(sorted.map(\.title) == ["Alpha", "aaa not a favourite", "Éclair", "Zulu 9", "zulu 10"])
        #expect(sorted[1] == other, "a bookmark that is not a favourite keeps its place")
    }

    @Test("Equal titles keep their order when sorted")
    func sortIsStable() {
        let first = mark("Same", "one.example", favorite: true)
        let second = mark("same", "two.example", favorite: true)
        #expect(BookmarkBatch.sortingFavorites([first, second]).map(\.id) == [first.id, second.id])
        #expect(BookmarkBatch.sortingFavorites([second, first]).map(\.id) == [second.id, first.id])
    }

    @Test("Edit changes title and address, keeps the address unique, and names a gone bookmark")
    func edit() throws {
        let url = URL(string: "https://news.example/today")!
        let changed = try #require(records(BookmarkBatch.editing(all, id: b.id, title: "  News\n", url: url)))
        #expect(changed[1].title == "News")
        #expect(changed[1].url == url)
        #expect(changed[1].id == b.id && changed[1].isFavorite == b.isFavorite)
        // Another bookmark's address, written differently, is still that bookmark's.
        #expect(BookmarkBatch.editing(all, id: b.id, title: "x", url: URL(string: "http://www.a.example")!) == .exists)
        // Its own address is no conflict.
        #expect(records(BookmarkBatch.editing(all, id: a.id, title: "A", url: a.url)) != nil)
        #expect(BookmarkBatch.editing(all, id: UUID(), title: "x", url: url) == .gone)
        // An empty title becomes the site's name, as a new bookmark's does.
        #expect(records(BookmarkBatch.editing(all, id: b.id, title: "", url: url))?[1].title == "news.example")
    }

    @Test("An edit changes only the fields it names: a phone's older copy of the list cannot undo a newer change")
    func editKeepsWhatItDoesNotName() throws {
        // Another phone (or the TV) renamed b and turned Open as App on after this phone read the
        // list; this phone then changes only the address. The rename and the switch stay.
        var newer = all
        newer[0].opensAsApp = true
        newer[1].title = "Renamed elsewhere"
        let url = URL(string: "https://moved.example/")!
        let moved = try #require(records(BookmarkBatch.editing(newer, id: b.id, url: url)))
        #expect(moved[1].title == "Renamed elsewhere" && moved[1].url == url)
        // Open as App alone: the name and address stay as the TV has them.
        let app = try #require(records(BookmarkBatch.editing(newer, id: a.id, opensAsApp: false)))
        #expect(app[0].opensAsApp == nil && app[0].title == newer[0].title && app[0].url == newer[0].url)
        #expect(app[1] == newer[1])
        // A title alone that is empty takes the name of the address the bookmark has.
        #expect(records(BookmarkBatch.editing(newer, id: b.id, title: ""))?[1].title == "b.example")
        // A new address alone is still checked against the others.
        #expect(BookmarkBatch.editing(newer, id: b.id, url: URL(string: "http://www.a.example")!) == .exists)
    }

    @Test("Open as App rides on the phone's edit: a favourite takes it and gives it back; a plain bookmark never does")
    func editOpenAsApp() throws {
        let on = try #require(
            records(BookmarkBatch.editing(all, id: a.id, title: a.title, url: a.url, opensAsApp: true)))
        #expect(on[0].opensAsApp == true)
        // Off is written as nothing, so a bookmark that is no app stores no field.
        let off = try #require(
            records(BookmarkBatch.editing(on, id: a.id, title: a.title, url: a.url, opensAsApp: false)))
        #expect(off[0].opensAsApp == nil)
        // An edit without the switch (an older panel, a plain bookmark's dialog) leaves it as it was.
        let kept = try #require(records(BookmarkBatch.editing(on, id: a.id, title: "Renamed", url: a.url)))
        #expect(kept[0].opensAsApp == true)
        // Only a favourite opens as an app: the start page and the Top Shelf show only favourites.
        let plain = try #require(
            records(BookmarkBatch.editing(all, id: b.id, title: b.title, url: b.url, opensAsApp: true)))
        #expect(plain[1].opensAsApp == nil)
    }

    @Test("An edit that makes the bookmarks larger is refused once they would leave their share; a shorter one is not")
    func editRespectsBudget() throws {
        let share = DefaultsBudget.Share(maxItems: 10, maxBytes: 300, maxItemBytes: 300)
        let list = [mark("A", "a.example"), mark("B", "b.example")]
        #expect(DefaultsBudget.fits(list, in: share))
        let long = URL(string: "https://a.example/" + String(repeating: "x", count: 200))!
        #expect(BookmarkBatch.editing(list, id: list[0].id, title: "A", url: long, share: share) == .full)
        // A list an older build let grow past the share may still be shortened: nothing grows.
        let tight = DefaultsBudget.Share(maxItems: 10, maxBytes: 300, maxItemBytes: 300)
        let over = [mark(String(repeating: "t", count: 150), "a.example"), mark("B", "b.example")]
        #expect(!DefaultsBudget.fits(over, in: tight))
        #expect(
            records(BookmarkBatch.editing(over, id: over[0].id, title: "Short", url: over[0].url, share: tight)) != nil)
    }

    @Test("Adding puts a new bookmark first; a known address is there already, unless it becomes a favourite")
    func add() throws {
        let new = mark("Delta", "d.example", favorite: false)
        #expect(try #require(records(BookmarkBatch.adding(new, to: all))).first == new)
        var again = mark("B again", "B.example")
        #expect(BookmarkBatch.adding(again, to: all) == .exists)
        again.isFavorite = true
        let made = try #require(records(BookmarkBatch.adding(again, to: all)))
        #expect(
            made.count == 3 && made[1].isFavorite && made[1].title == "bravo", "the bookmark keeps its title and place")
        var fav = a
        fav.id = UUID()
        #expect(BookmarkBatch.adding(fav, to: all) == .exists)
    }

    @Test("Adding past the bookmarks' share is refused, as the TV's Favorite is")
    func addRespectsBudget() {
        let share = DefaultsBudget.Share(maxItems: 2, maxBytes: 10_000, maxItemBytes: 2_000)
        #expect(BookmarkBatch.adding(mark("D", "d.example"), to: [a, b], share: share) == .full)
    }

    @Test("A typed address is a web address or a host; anything the address bar would search for is not")
    func typedAddress() {
        #expect(BookmarkBatch.address("https://example.com/a?b=1")?.absoluteString == "https://example.com/a?b=1")
        #expect(BookmarkBatch.address("  example.com/news ")?.absoluteString == "https://example.com/news")
        #expect(BookmarkBatch.address("192.168.1.20:8080")?.absoluteString == "http://192.168.1.20:8080")
        #expect(BookmarkBatch.address("the news today") == nil)
        #expect(BookmarkBatch.address("javascript:alert(1)") == nil)
        #expect(BookmarkBatch.address("ftp://files.example/") == nil)
        #expect(BookmarkBatch.address("") == nil)
    }
}

/// Clear on the phone takes the last hour, today, today and yesterday, or all of history. The days
/// are the calendar's, so "today" from 00:10 is ten minutes, not 24 hours.
@Suite struct HistoryClearRangeTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        return calendar
    }()

    private func date(_ text: String) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = calendar.timeZone
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
        return formatter.date(from: text)!
    }

    @Test("Each range starts where it says, at the injected moment")
    func starts() {
        let now = date("2026-11-10T00:10:00")
        #expect(HistoryClearRange.hour.start(now: now, calendar: calendar) == date("2026-11-09T23:10:00"))
        #expect(HistoryClearRange.today.start(now: now, calendar: calendar) == date("2026-11-10T00:00:00"))
        #expect(HistoryClearRange.yesterday.start(now: now, calendar: calendar) == date("2026-11-09T00:00:00"))
        #expect(HistoryClearRange.all.start(now: now, calendar: calendar) == nil)
    }

    @Test("Yesterday is a calendar day, also across a daylight saving change")
    func dstDay() {
        var berlin = Calendar(identifier: .gregorian)
        berlin.timeZone = TimeZone(identifier: "Europe/Berlin")!
        // 2026-10-25 had 25 hours in Berlin.
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = berlin.timeZone
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
        let now = formatter.date(from: "2026-10-26T09:00:00")!
        #expect(
            HistoryClearRange.yesterday.start(now: now, calendar: berlin) == formatter.date(from: "2026-10-25T00:00:00")
        )
    }
}

/// Delete All from This Site takes the site and its subdomains, as the per-site lists count a site.
@Suite struct HistorySiteTests {
    @Test("A site covers itself, www and its subdomains, and nothing that only ends in the same letters")
    func covers() {
        let site = "example.com"
        for address in ["https://example.com/a", "http://www.example.com/", "https://news.example.com/x"] {
            #expect(HistorySite.contains(URL(string: address)!, site: site), "\(address)")
        }
        for address in ["https://notexample.com/", "https://example.com.evil.example/", "file:///example.com"] {
            #expect(!HistorySite.contains(URL(string: address)!, site: site), "\(address)")
        }
        #expect(HistorySite.site(of: URL(string: "https://www.Example.com/")) == "example.com")
    }
}

/// Website Settings on the phone shows what each site has set, and resets one setting of it. The
/// values come from the site's own record, the one This Site writes.
@Suite struct WebsiteKindTests {
    @Test("Every record field has a value when set, and clearing it brings that field alone back to Default")
    func recordFields() throws {
        let record = SitePreferences(
            site: "example.com", requestAs: .desktop, dark: .on, pointer: .smartFocus, autoplay: false, popups: .block,
            javaScript: false, minimumFontSize: 14, textSize: 125, boldText: false, hideStickyBars: true, strict: true,
            referrer: .omitted, tabSwitch: .keepPlaying, fullScreen: .site, videoStart: .native, clickThrough: true,
            redirects: .block, reader: true, likeIPhone: false, thirdParty: .video, allowedHosts: ["player.example"])
        let expected: [WebsiteSettingsIndex.Kind: String] = [
            .requestAs: "desktop", .dark: "on", .pointer: "smartFocus", .autoplay: "block", .popups: "block",
            .javaScript: "off", .minimumFontSize: "14", .textSize: "125", .boldText: "off", .hideStickyBars: "on",
            .strict: "on", .referrer: "none", .tabSwitch: "keepPlaying", .fullScreen: "site", .videoStart: "native",
            .clickThrough: "on", .redirects: "block", .reader: "on", .likeIPhone: "off", .thirdParty: "video",
        ]
        for kind in WebsiteSettingsIndex.Kind.allCases {
            #expect(kind.value(in: record) == expected[kind], "\(kind)")
            #expect(kind.isRecordField == (expected[kind] != nil), "\(kind)")
            guard kind.isRecordField else {
                #expect(kind.cleared(in: record) == nil)
                continue
            }
            let cleared = try #require(kind.cleared(in: record))
            #expect(kind.value(in: cleared) == nil, "\(kind) is back at Default")
            for other in WebsiteSettingsIndex.Kind.allCases where other != kind {
                #expect(other.value(in: cleared) == other.value(in: record), "\(other) stays when \(kind) is reset")
            }
        }
    }

    @Test("The site no longer lists a kind once it is cleared, and an emptied record lists nothing")
    func indexFollowsReset() throws {
        var list = SitePreferenceList()
        list.set(SitePreferences(site: "example.com", dark: .on))
        let index = {
            WebsiteSettingsIndex.items(
                preferences: list, zooms: [], blockingOff: [], bannersOff: [], parametersKept: [], siteRules: [])
        }
        #expect(index().map(\.kinds) == [[.dark]])
        list.set(try #require(WebsiteSettingsIndex.Kind.dark.cleared(in: list.preferences(forSite: "example.com"))))
        #expect(index().isEmpty)
    }
}
