import BrowserCore
import Foundation
import Testing

@testable import BrowserRemote

/// The phone's Library (docs/remote.md, The Library on the phone): reads answered to one phone, and
/// edits of many items as one command with a list of ids. What a message may carry is checked here,
/// before the app sees it: a list with a bad id is refused whole, rather than half applied.
@Suite struct LibraryCommandTests {
    let a = UUID()
    let b = UUID()

    private func command(_ message: [String: Any]) -> LibraryCommand? {
        guard case .library(let command) = RemoteCommand(message) else { return nil }
        return command
    }

    @Test("Each read the panel sends is understood, with history's paging and search")
    func reads() {
        #expect(command(["t": "lib", "op": "bookmarks"]) == .bookmarks)
        #expect(command(["t": "lib", "op": "websites"]) == .websites)
        #expect(command(["t": "lib", "op": "history"]) == .history(query: "", from: 0, count: 50))
        // Every phone message carries its counter as `n` and the challenge as `ch` (Protocol); no
        // field of a command may mean anything under those names.
        #expect(
            command(["t": "lib", "op": "history", "n": 7, "ch": "x"]) == .history(query: "", from: 0, count: 50),
            "the transport's counter is not a count")
        #expect(
            command(["t": "lib", "op": "history", "q": "  news\tsite ", "from": 100, "count": 150, "n": 7])
                == .history(query: "news site", from: 100, count: 150))
    }

    @Test("Save for Later: the list is read whole, and Delete and Mark as Read name pages by their ids")
    func savedPages() {
        #expect(command(["t": "lib", "op": "saved"]) == .savedPages)
        #expect(command(["t": "saved", "op": "delete", "ids": [a.uuidString]]) == .deleteSaved([a]))
        #expect(
            command(["t": "saved", "op": "read", "ids": [a.uuidString, b.uuidString], "on": false])
                == .markSaved([a, b], read: false))
        // A list with one bad id is refused whole, and `on` must be a JSON boolean.
        for message: [String: Any] in [
            ["t": "saved", "op": "delete", "ids": [a.uuidString, "x"]],
            ["t": "saved", "op": "read", "ids": [a.uuidString]],
            ["t": "saved", "op": "read", "ids": [a.uuidString], "on": 1], ["t": "saved", "op": "add"],
            ["t": "saved", "op": "delete", "ids": []],
        ] {
            #expect(command(message) == nil, "\(message)")
        }
        #expect(SessionLocks.gate(.library(.savedPages)) == nil, "a locked session reads none of it")
        #expect(SessionLocks.gate(.library(.deleteSaved([a]))) == nil)
    }

    @Test("A history read with a bad page or count is refused")
    func badReads() {
        for message: [String: Any] in [
            ["t": "lib", "op": "history", "from": -1], ["t": "lib", "op": "history", "from": 1.5],
            ["t": "lib", "op": "history", "from": true], ["t": "lib", "op": "history", "count": 0],
            ["t": "lib", "op": "history", "count": 501], ["t": "lib", "op": "history", "q": 7],
            ["t": "lib", "op": "history", "q": String(repeating: "q", count: 2_049)], ["t": "lib", "op": "tabs"],
            ["t": "lib"],
        ] {
            #expect(command(message) == nil, "\(message)")
        }
    }

    @Test("Bookmark edits: add by address, edit name and address, and the many-item edits by ids")
    func bookmarkEdits() {
        #expect(
            command(["t": "bm", "op": "add", "url": " example.com ", "fav": true])
                == .addBookmark(address: "example.com", title: "", favorite: true))
        #expect(
            command(["t": "bm", "op": "add", "url": "https://example.com", "title": " A\n title "])
                == .addBookmark(address: "https://example.com", title: "A title", favorite: false))
        #expect(
            command(["t": "bm", "op": "edit", "id": a.uuidString, "title": "New", "url": "https://n.example/"])
                == .editBookmark(a, title: "New", address: "https://n.example/", opensAsApp: nil))
        // An edit carries only what the phone changed: a field left out stays as the TV has it, so a
        // phone with an older copy of the list sends nothing back it did not change (the stale
        // bookmark bug). Open as App rides on the edit (C32), alone or with the others.
        #expect(
            command(["t": "bm", "op": "edit", "id": a.uuidString, "app": true])
                == .editBookmark(a, title: nil, address: nil, opensAsApp: true))
        #expect(
            command(["t": "bm", "op": "edit", "id": a.uuidString, "url": "https://n.example/", "app": false])
                == .editBookmark(a, title: nil, address: "https://n.example/", opensAsApp: false))
        #expect(
            command(["t": "bm", "op": "edit", "id": a.uuidString, "title": " Renamed "])
                == .editBookmark(a, title: "Renamed", address: nil, opensAsApp: nil))
        #expect(
            command(["t": "bm", "op": "edit", "id": a.uuidString, "title": ""])
                == .editBookmark(a, title: "", address: nil, opensAsApp: nil), "an empty title asks for the site's name"
        )
        #expect(
            command(["t": "bm", "op": "delete", "ids": [a.uuidString, b.uuidString, a.uuidString]])
                == .deleteBookmarks([a, b]), "a repeated id counts once")
        #expect(
            command(["t": "bm", "op": "favorite", "ids": [a.uuidString], "on": false]) == .favorite([a], on: false))
        #expect(command(["t": "bm", "op": "sort"]) == .sortFavorites)
        #expect(
            command(["t": "bm", "op": "deleteAll", "scope": "favorites"]) == .deleteAllBookmarks(favoritesOnly: true))
        #expect(command(["t": "bm", "op": "deleteAll", "scope": "all"]) == .deleteAllBookmarks(favoritesOnly: false))
    }

    @Test(
        "Malformed bookmark edits are refused: a list with one bad id, too many ids, an edit of nothing, a number for on"
    )
    func badBookmarkEdits() {
        let tooMany = (0...LibraryCommand.maxIDs).map { _ in UUID().uuidString }
        for message: [String: Any] in [
            ["t": "bm", "op": "delete", "ids": [a.uuidString, "nope"]],
            ["t": "bm", "op": "delete", "ids": []],
            ["t": "bm", "op": "delete", "ids": tooMany],
            ["t": "bm", "op": "delete", "ids": a.uuidString],
            ["t": "bm", "op": "favorite", "ids": [a.uuidString], "on": 1],
            ["t": "bm", "op": "edit", "id": a.uuidString, "url": "https://n.example/", "app": 1],
            ["t": "bm", "op": "favorite", "ids": [a.uuidString]],
            ["t": "bm", "op": "add", "url": ""],
            ["t": "bm", "op": "add", "url": 5],
            ["t": "bm", "op": "add", "url": "x", "title": String(repeating: "t", count: 201)],
            ["t": "bm", "op": "edit", "id": a.uuidString],
            ["t": "bm", "op": "edit", "id": a.uuidString, "url": ""],
            ["t": "bm", "op": "edit", "id": a.uuidString, "url": 5, "title": "x"],
            ["t": "bm", "op": "edit", "id": a.uuidString, "title": 5],
            ["t": "bm", "op": "edit", "id": "x", "title": "x", "url": "https://a.example"],
            ["t": "bm", "op": "deleteAll"],
            ["t": "bm", "op": "deleteAll", "scope": "everything"],
            ["t": "bm", "op": "burn"],
        ] {
            #expect(command(message) == nil, "\(message)")
        }
        // The largest list fits one phone message, as the panel sends it (16 KB at most).
        let largest = (0..<LibraryCommand.maxIDs).map { _ in UUID().uuidString }
        let message: [String: Any] = [
            "t": "bm", "op": "delete", "ids": largest, "ch": String(repeating: "c", count: 24), "n": 1e9,
        ]
        let bytes = (try? JSONSerialization.data(withJSONObject: message).count) ?? .max
        #expect(bytes + 40 < WebSocket.maxClientPayload, "\(bytes) bytes")
        #expect(command(["t": "bm", "op": "delete", "ids": largest]) != nil)
    }

    @Test("History edits: chosen entries, an entry's whole site, and the four ranges Clear offers")
    func historyEdits() {
        #expect(command(["t": "hist", "op": "delete", "ids": [a.uuidString]]) == .deleteHistory([a]))
        #expect(command(["t": "hist", "op": "site", "id": b.uuidString]) == .deleteHistorySite(b))
        for range in LibraryCommand.HistoryRange.allCases {
            #expect(command(["t": "hist", "op": "clear", "range": range.rawValue]) == .clearHistory(range))
        }
        #expect(command(["t": "hist", "op": "clear", "range": "week"]) == nil)
        #expect(command(["t": "hist", "op": "clear"]) == nil)
        #expect(command(["t": "hist", "op": "site", "site": "example.com"]) == nil, "a site is named by an entry's id")
    }

    @Test("The protocol's ranges are BrowserCore's, by name")
    func rangesMatchBrowserCore() {
        #expect(LibraryCommand.HistoryRange.allCases.map(\.rawValue) == HistoryClearRange.allCases.map(\.rawValue))
    }

    @Test("Website resets: whole sites, or one setting of one site; hosts are lowercased and checked")
    func websiteResets() {
        #expect(
            command(["t": "web", "op": "reset", "sites": ["Example.com", "news.example", "example.com"]])
                == .resetSites(["example.com", "news.example"]))
        #expect(
            command(["t": "web", "op": "reset", "site": "example.com", "kind": "zoom"])
                == .resetSetting(site: "example.com", kind: "zoom"))
        for message: [String: Any] in [
            ["t": "web", "op": "reset", "sites": []],
            ["t": "web", "op": "reset", "sites": ["a b"]],
            ["t": "web", "op": "reset", "sites": ["example.com/path"]],
            ["t": "web", "op": "reset", "sites": ["exämple.com"]],
            ["t": "web", "op": "reset", "sites": ["a.example"], "kind": "zoom"],
            ["t": "web", "op": "reset", "site": "a.example", "kind": "zoom!"],
            ["t": "web", "op": "reset", "site": "a.example"],
            ["t": "web", "op": "reset", "site": String(repeating: "a", count: 254), "kind": "zoom"],
            ["t": "web", "op": "clear", "sites": ["a.example"]],
        ] {
            #expect(command(message) == nil, "\(message)")
        }
    }

    @Test("Every kind of Website Settings the phone can reset passes the command's check")
    func everyKindParses() {
        for kind in WebsiteSettingsIndex.Kind.allCases {
            #expect(command(["t": "web", "op": "reset", "site": "a.example", "kind": kind.rawValue]) != nil, "\(kind)")
        }
    }

    @Test("A locked session reads and edits none of the Library (SessionLocks)")
    func lockedSession() {
        for library: LibraryCommand in [
            .bookmarks, .history(query: "", from: 0, count: 50), .websites, .deleteBookmarks([a]), .sortFavorites,
            .clearHistory(.all), .resetSites(["a.example"]),
        ] {
            #expect(SessionLocks.gate(.library(library)) == nil, "\(library)")
        }
    }

    @Test("The revisions in the state are numbers only, and absent unless the TV sets them")
    func revisionsInState() throws {
        var state = RemoteState.make(tabs: [], selected: nil, favorites: [], prompt: nil, media: nil)
        #expect(state.message["library"] == nil)
        state.library = LibraryRevisions(bookmarks: 3, history: 4, websites: 5, addOns: 6, saved: 7)
        let library = try #require(state.message["library"] as? [String: any Sendable])
        #expect(Set(library.keys) == ["bookmarks", "history", "websites", "addOns", "saved"])
        #expect(library["saved"] as? Int == 7)
        #expect(library["addOns"] as? Int == 6)
        #expect(library["history"] as? Int == 4)
    }
}
