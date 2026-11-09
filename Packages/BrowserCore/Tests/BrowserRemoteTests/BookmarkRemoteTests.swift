import Foundation
import Testing

@testable import BrowserRemote

/// Bookmarks on the phone (docs/remote.md): favourites edited by id, and a bookmark file sent in
/// parts that the server puts together before the app sees any of it.
@Suite struct BookmarkCommandTests {
    let id = UUID()

    @Test("Each favourite edit and transfer the panel sends is understood")
    func parses() {
        #expect(RemoteCommand(["t": "fav", "op": "add"]) == .favorite(.addPage))
        #expect(
            RemoteCommand(["t": "fav", "op": "rename", "id": id.uuidString, "title": "  News\n  at ten "])
                == .favorite(.rename(id, title: "News at ten")))
        #expect(RemoteCommand(["t": "fav", "op": "move", "id": id.uuidString, "to": 3]) == .favorite(.move(id, to: 3)))
        #expect(RemoteCommand(["t": "fav", "op": "delete", "id": id.uuidString]) == .favorite(.delete(id)))
        #expect(RemoteCommand(["t": "fav", "id": id.uuidString]) == .openFavorite(id), "opening is unchanged")
        #expect(RemoteCommand(["t": "export"]) == .bookmarks(.export))
        #expect(
            RemoteCommand(["t": "import", "id": "a1-B_", "seq": 0, "data": "<DL>", "last": true])
                == .bookmarks(.part(.init(id: "a1-B_", seq: 0, data: "<DL>", last: true))))
        #expect(RemoteCommand(["t": "import", "id": "a1", "op": "add"]) == .bookmarks(.add(id: "a1")))
        #expect(RemoteCommand(["t": "import", "id": "a1", "op": "cancel"]) == .bookmarks(.cancel(id: "a1")))
    }

    @Test("Malformed edits are refused: no id, an empty or too long title, a bad place, an unknown op")
    func refuses() {
        let bad: [[String: Any]] = [
            ["t": "fav", "op": "rename", "title": "x"],
            ["t": "fav", "op": "rename", "id": id.uuidString, "title": " \n\t "],
            ["t": "fav", "op": "rename", "id": id.uuidString, "title": String(repeating: "a", count: 201)],
            ["t": "fav", "op": "rename", "id": id.uuidString, "title": 7],
            ["t": "fav", "op": "move", "id": id.uuidString, "to": -1],
            ["t": "fav", "op": "move", "id": id.uuidString, "to": 1.5],
            ["t": "fav", "op": "move", "id": id.uuidString, "to": 10_001],
            ["t": "fav", "op": "move", "id": id.uuidString],
            ["t": "fav", "op": "delete", "id": "not-a-uuid"],
            ["t": "fav", "op": "burn", "id": id.uuidString],
            ["t": "fav", "op": 1, "id": id.uuidString],
            ["t": "import", "seq": 0, "data": "x"],
            ["t": "import", "id": "has space", "seq": 0, "data": "x"],
            ["t": "import", "id": String(repeating: "a", count: 33), "seq": 0, "data": "x"],
            ["t": "import", "id": "a", "seq": -1, "data": "x"],
            ["t": "import", "id": "a", "seq": 0],
            ["t": "import", "id": "a", "seq": 0, "data": 5],
            ["t": "import", "id": "a", "op": "merge"],
        ]
        for message in bad { #expect(RemoteCommand(message) == nil, "\(message)") }
    }

    @Test("No message parses to a whole file: only the server makes one, from parts it checked")
    func noFileFromThePhone() {
        #expect(RemoteCommand(["t": "import", "id": "a", "op": "file", "text": "<DL>"]) == nil)
        #expect(RemoteCommand(["t": "file", "id": "a", "text": "<DL>"]) == nil)
    }

    @Test("A locked session may neither edit, import nor export (SessionLocks)")
    func lockedSession() {
        for command: RemoteCommand in [
            .favorite(.addPage), .favorite(.delete(id)), .favorite(.rename(id, title: "x")),
            .favorite(.move(id, to: 0)),
            .bookmarks(.export), .bookmarks(.add(id: "a")),
            .bookmarks(.part(.init(id: "a", seq: 0, data: "", last: true))),
        ] {
            #expect(SessionLocks.gate(command) == nil, "\(command)")
        }
    }
}

@Suite struct BookmarkUploadsTests {
    private func part(_ seq: Int, _ data: String, last: Bool = false, id: String = "f1") -> BookmarkUploads.Part {
        .init(id: id, seq: seq, data: data, last: last)
    }

    @Test("Parts in order make the file, handed over once the last one is in")
    func complete() {
        var uploads = BookmarkUploads()
        #expect(uploads.receive(part(0, "<DL>"), from: 1, now: 0) == .waiting)
        #expect(uploads.receive(part(1, "<A HREF=x>"), from: 1, now: 1) == .waiting)
        #expect(uploads.receive(part(2, "</DL>", last: true), from: 1, now: 2) == .complete("<DL><A HREF=x></DL>"))
        #expect(uploads.count == 0, "nothing is kept once the file is handed over")
    }

    @Test("A part out of order or from another upload ends it, and the phone hears so once")
    func broken() {
        var uploads = BookmarkUploads()
        _ = uploads.receive(part(0, "a"), from: 1, now: 0)
        #expect(uploads.receive(part(2, "c"), from: 1, now: 1) == .failed(BookmarkUploads.Failure.broken))
        #expect(
            uploads.receive(part(3, "d", last: true), from: 1, now: 1) == .waiting, "the rest of it is dropped quietly")
        #expect(uploads.receive(part(5, "x", id: "other"), from: 1, now: 1) == .failed(BookmarkUploads.Failure.broken))
        #expect(uploads.receive(part(0, "again"), from: 1, now: 2) == .waiting, "the phone may start again")
        #expect(uploads.receive(part(1, "!", last: true), from: 1, now: 3) == .complete("again!"))
    }

    @Test("A file over 1 MB is refused part way, without keeping the rest")
    func tooLarge() {
        var uploads = BookmarkUploads()
        let chunk = String(repeating: "x", count: 12_000)
        var outcome = BookmarkUploads.Outcome.waiting
        var seq = 0
        while outcome == .waiting, seq < 200 {
            outcome = uploads.receive(part(seq, chunk), from: 1, now: Double(seq) / 10)
            seq += 1
        }
        #expect(outcome == .failed(BookmarkUploads.Failure.tooLarge))
        #expect(seq == BookmarkUploads.maxBytes / 12_000 + 1, "refused at the first part past the limit")
        #expect(uploads.count == 0)
    }

    @Test("Two sessions upload at once at most; a pause of 30 s ends an upload and frees its place")
    func bounded() {
        var uploads = BookmarkUploads()
        _ = uploads.receive(part(0, "a"), from: 1, now: 0)
        _ = uploads.receive(part(0, "b"), from: 2, now: 0)
        #expect(uploads.receive(part(0, "c"), from: 3, now: 1) == .failed(BookmarkUploads.Failure.busy))
        #expect(uploads.receive(part(0, "c"), from: 3, now: 31) == .waiting, "the other two went quiet")
        #expect(uploads.receive(part(1, "late"), from: 1, now: 32) == .failed(BookmarkUploads.Failure.broken))
    }

    @Test("A closed session's upload is gone")
    func forget() {
        var uploads = BookmarkUploads()
        _ = uploads.receive(part(0, "a"), from: 1, now: 0)
        uploads.forget(1)
        #expect(uploads.count == 0)
        #expect(uploads.receive(part(1, "b", last: true), from: 1, now: 1) == .failed(BookmarkUploads.Failure.broken))
    }
}
