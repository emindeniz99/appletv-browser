import BrowserCore
import Foundation
import Testing

@testable import BrowserRemote

/// Add-ons on the phone (docs/remote.md): what the panel sends is read strictly, since some of it
/// opens the TV's install sheet or changes what pages run; a file arrives in parts the server
/// checked, within the TV's own limit for an extension.
@Suite struct AddOnCommandTests {
    private let site = UUID()

    @Test("Each add-on message the panel sends is understood")
    func parses() {
        let id = "8D7F2B1A-0000-4000-8000-000000000001"
        let ext = String(repeating: "a", count: 32)
        let cases: [([String: Any], AddOnCommand)] = [
            (["op": "list"], .list),
            (["op": "template"], .template),
            (["op": "switch", "kind": "script", "id": id, "on": false], .setEnabled(.script, id: id, on: false)),
            (["op": "switch", "kind": "ext", "id": ext, "priv": true], .setPrivate(.ext, id: ext, on: true)),
            (
                ["op": "switch", "kind": "script", "id": "builtin.popup-blocker", "on": true],
                .setEnabled(.script, id: "builtin.popup-blocker", on: true)
            ),
            (["op": "delete", "kind": "ext", "id": ext], .delete(.ext, id: ext)),
            (
                ["op": "update", "kind": "script", "id": id, "request": "r1"],
                .checkUpdate(.script, id: id, request: "r1")
            ),
            (["op": "page", "id": ext, "page": "options"], .openPage(id: ext, page: .options)),
            (
                ["op": "install", "id": "r2", "url": "  http://127.0.0.1:8200/addons/phone.user.js "],
                .install(address: "http://127.0.0.1:8200/addons/phone.user.js", request: "r2")
            ),
            (["op": "code", "id": id], .code(id: id)),
            (
                ["op": "begin", "id": "u1", "purpose": "file", "name": "dark.crx", "base64": true],
                .begin(upload: "u1", purpose: .install(fileName: "dark.crx", base64: true))
            ),
            (
                ["op": "begin", "id": "u2", "purpose": "save", "script": id],
                .begin(upload: "u2", purpose: .save(script: id))
            ),
            (["op": "begin", "id": "u3", "purpose": "new"], .begin(upload: "u3", purpose: .create)),
            (
                ["op": "css", "site": "Example.com", "css": "body { color: red }"],
                .css(site: "example.com", css: "body { color: red }")
            ),
            (["op": "css", "site": "example.com", "css": ""], .css(site: "example.com", css: "")),
            (["op": "unhide", "site": "example.com", "all": true], .unhide(site: "example.com", ids: nil)),
            (
                ["op": "unhide", "site": "example.com", "ids": [site.uuidString, site.uuidString]],
                .unhide(site: "example.com", ids: [site])
            ),
        ]
        for (fields, command) in cases {
            var message = fields
            message["t"] = "addons"
            #expect(RemoteCommand(message) == .addOns(command), "\(fields)")
        }
        #expect(
            RemoteCommand(["t": "addon", "id": "u1", "seq": 2, "data": "abc", "last": true])
                == .addOns(.part(.init(id: "u1", seq: 2, data: "abc", last: true))))
    }

    @Test("Malformed ones are refused: odd ids and kinds, both switches at once, a site with a path, too much")
    func refuses() {
        let bad: [[String: Any]] = [
            ["op": "everything"],
            ["op": "switch", "kind": "script", "id": "a"],
            ["op": "switch", "kind": "script", "id": "a", "on": 1],
            ["op": "switch", "kind": "script", "id": "a", "on": true, "priv": true],
            ["op": "switch", "kind": "theme", "id": "a", "on": true],
            ["op": "delete", "kind": "script", "id": "../../Cookies"],
            ["op": "delete", "kind": "script", "id": "a b"],
            ["op": "delete", "kind": "script", "id": String(repeating: "a", count: 65)],
            ["op": "update", "kind": "script", "id": "a"],
            ["op": "page", "id": "a", "page": "background"],
            ["op": "install", "id": "r1"],
            ["op": "install", "url": "https://a.example/x.user.js"],
            ["op": "install", "id": "r1", "url": "https://a.example/x.user.js https://b.example/y.user.js"],
            ["op": "install", "id": "r1", "url": "   "],
            ["op": "install", "id": "r1", "url": "https://a.example/" + String(repeating: "a", count: 2_100)],
            ["op": "begin", "id": "u1", "purpose": "file", "name": "a.crx"],
            ["op": "begin", "id": "u1", "purpose": "file", "name": "a\n.crx", "base64": true],
            ["op": "begin", "id": "u1", "purpose": "file", "name": "", "base64": true],
            ["op": "begin", "id": "u1", "purpose": "save"],
            ["op": "begin", "id": "u1", "purpose": "run"],
            ["op": "begin", "purpose": "new"],
            ["op": "css", "site": "example.com/path", "css": "a{}"],
            ["op": "css", "site": "example.com", "css": String(repeating: "a", count: AddOnCommand.maxCSS + 1)],
            ["op": "css", "site": "example.com"],
            ["op": "unhide", "site": "example.com"],
            ["op": "unhide", "site": "example.com", "ids": []],
            ["op": "unhide", "site": "example.com", "ids": ["not-a-uuid"]],
            ["op": "unhide", "site": "example.com", "all": true, "ids": [UUID().uuidString]],
            ["op": "unhide", "site": "example.com", "ids": (0...AddOnCommand.maxIDs).map { _ in UUID().uuidString }],
        ]
        for fields in bad {
            var message = fields
            message["t"] = "addons"
            #expect(RemoteCommand(message) == nil, "\(fields)")
        }
        #expect(RemoteCommand(["t": "addon", "id": "u1", "seq": -1, "data": "a"]) == nil)
        #expect(RemoteCommand(["t": "addon", "id": "u1", "seq": 0]) == nil)
        #expect(
            RemoteCommand(["t": "addons", "op": "file", "id": "u1", "text": "x"]) == nil, "only the server makes a file"
        )
    }

    @Test("A locked session reaches none of it (SessionLocks)")
    func lockedSession() {
        for command: AddOnCommand in [
            .list, .install(address: "https://a.example/x.user.js", request: "r"), .css(site: "a.example", css: ""),
            .begin(upload: "u", purpose: .create), .unhide(site: "a.example", ids: nil),
        ] {
            #expect(SessionLocks.gate(.addOns(command)) == nil, "\(command)")
        }
    }

    @Test("The upload limit is the TV's own for an extension, as base64, and a userscript fits it")
    func limits() {
        #expect(AddOnUploads.maxFileBytes == ExtensionArchive.maxFileBytes)
        #expect(AddOnUploads.maxTextBytes == Data(count: AddOnUploads.maxFileBytes).base64EncodedString().utf8.count)
        #expect(UserscriptEdit.maxBytes < AddOnUploads.maxTextBytes)
        // A site's whole style sheet fits a message: the panel sends it as one command.
        #expect(AddOnCommand.maxCSS < LoaderProtocol.maxIncoming)
    }

    @Test("An upload goes together in order, and past its limit it fails once with the add-on code")
    func uploads() {
        var uploads = BookmarkUploads(AddOnUploads.kind)
        #expect(uploads.receive(.init(id: "u", seq: 0, data: "ab", last: false), from: 1, now: 0) == .waiting)
        #expect(uploads.receive(.init(id: "u", seq: 1, data: "cd", last: true), from: 1, now: 1) == .complete("abcd"))
        #expect(
            uploads.receive(.init(id: "v", seq: 1, data: "x", last: true), from: 1, now: 2)
                == .failed(AddOnNotice.broken))
        let small = BookmarkUploads.Kind(maxBytes: 3, tooLarge: AddOnNotice.tooLarge, broken: AddOnNotice.broken)
        var limited = BookmarkUploads(small)
        #expect(
            limited.receive(.init(id: "w", seq: 0, data: "abcd", last: true), from: 1, now: 0)
                == .failed(AddOnNotice.tooLarge))
    }
}
