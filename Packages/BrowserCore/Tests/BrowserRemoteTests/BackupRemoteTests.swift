import BrowserCore
import Foundation
import Testing

@testable import BrowserRemote

/// Back Up and Restore on the phone (docs/remote.md): what the panel sends is read strictly, a file
/// to restore arrives in parts the server checked, and the server's limit is BrowserCore's.
@Suite struct BackupCommandTests {
    @Test("Each backup and restore message the panel sends is understood")
    func parses() {
        #expect(RemoteCommand(["t": "backup", "op": "info"]) == .backup(.info))
        #expect(
            RemoteCommand(["t": "backup", "op": "make", "id": "m1", "sections": ["settings", "bookmarks", "settings"]])
                == .backup(.make(id: "m1", sections: ["settings", "bookmarks"])))
        #expect(
            RemoteCommand(["t": "restore", "id": "b_1", "seq": 3, "data": "{}", "last": true])
                == .backup(.part(.init(id: "b_1", seq: 3, data: "{}", last: true))))
        #expect(
            RemoteCommand(["t": "restore", "id": "b1", "seq": 0, "data": "{"])
                == .backup(.part(.init(id: "b1", seq: 0, data: "{", last: false))))
        #expect(
            RemoteCommand(["t": "restore", "op": "apply", "id": "b1", "sections": ["history"], "mode": "replace"])
                == .backup(.apply(id: "b1", sections: ["history"], replace: true)))
        #expect(
            RemoteCommand(["t": "restore", "op": "apply", "id": "b1", "sections": ["addOns"], "mode": "merge"])
                == .backup(.apply(id: "b1", sections: ["addOns"], replace: false)))
        #expect(RemoteCommand(["t": "restore", "op": "cancel", "id": "b1"]) == .backup(.cancel(id: "b1")))
    }

    @Test("Malformed ones are refused: no id, no sections, odd names, no mode, a bad part")
    func refuses() {
        let bad: [[String: Any]] = [
            ["t": "backup"],
            ["t": "backup", "op": "everything"],
            ["t": "backup", "op": "make", "sections": ["settings"]],
            ["t": "backup", "op": "make", "id": "m1"],
            ["t": "backup", "op": "make", "id": "m1", "sections": []],
            ["t": "backup", "op": "make", "id": "m1", "sections": "settings"],
            ["t": "backup", "op": "make", "id": "m1", "sections": ["../cookies"]],
            ["t": "backup", "op": "make", "id": "m1", "sections": [String(repeating: "a", count: 25)]],
            ["t": "backup", "op": "make", "id": "m1", "sections": Array(repeating: "a", count: 17)],
            ["t": "restore", "seq": 0, "data": "{}"],
            ["t": "restore", "id": "has space", "seq": 0, "data": "{}"],
            ["t": "restore", "id": "b1", "seq": -1, "data": "{}"],
            ["t": "restore", "id": "b1", "seq": 0.5, "data": "{}"],
            ["t": "restore", "id": "b1", "seq": true, "data": "{}"],
            ["t": "restore", "id": "b1", "seq": 0],
            ["t": "restore", "id": "b1", "op": "apply", "sections": ["settings"]],
            ["t": "restore", "id": "b1", "op": "apply", "sections": ["settings"], "mode": "overwrite"],
            ["t": "restore", "id": "b1", "op": "apply", "mode": "merge"],
            ["t": "restore", "id": "b1", "op": "file", "text": "{}"],
        ]
        for message in bad { #expect(RemoteCommand(message) == nil, "\(message)") }
    }

    @Test("A locked session may neither back up nor restore (SessionLocks)")
    func lockedSession() {
        for command: RemoteCommand in [
            .backup(.info), .backup(.make(id: "m", sections: ["settings"])),
            .backup(.part(.init(id: "b", seq: 0, data: "{}", last: true))),
            .backup(.apply(id: "b", sections: ["settings"], replace: false)), .backup(.cancel(id: "b")),
        ] {
            #expect(SessionLocks.gate(command) == nil, "\(command)")
        }
    }

    @Test("The server holds an upload to the size BrowserCore reads, and refuses the first part past it")
    func limit() {
        #expect(BackupTransfer.maxBytes == ProfileBackup.maxFileBytes)
        var uploads = BookmarkUploads(BackupTransfer.uploads)
        let part = String(repeating: "a", count: 12_000)
        var outcome = BookmarkUploads.Outcome.waiting
        var seq = 0
        while outcome == .waiting, seq < 3_000 {
            outcome = uploads.receive(.init(id: "b", seq: seq, data: part, last: false), from: 1, now: 0)
            seq += 1
        }
        #expect(outcome == .failed(BackupNotice.tooLarge))
        #expect(seq == BackupTransfer.maxBytes / 12_000 + 1)
        // A bookmark file keeps its own, smaller limit.
        #expect(BookmarkUploads().kind.maxBytes == BookmarkUploads.maxBytes)
    }

    @Test("Every refusal BrowserCore gives a file has a code the panel knows")
    func problemCodes() {
        for problem in BackupProblem.allCases { #expect(BackupNotice.all.contains(problem.rawValue), "\(problem)") }
    }
}
