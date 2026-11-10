import BrowserCore
import Foundation
import Testing

@testable import BrowserRemote

/// My Filters on the phone (docs/remote.md, My Filters on the phone): what a message may carry is
/// checked before the app sees it. The rules arrive only in parts the server puts together, held
/// to the size the TV keeps, so a phone cannot make the TV hold more than one profile's share;
/// the TV then checks the text, the address and the name as its own Settings screen does.
@Suite struct FiltersCommandTests {
    private func command(_ message: [String: Any]) -> FiltersCommand? {
        guard case .filters(let command) = RemoteCommand(message) else { return nil }
        return command
    }

    @Test("Reading, the switch and the lists' commands parse with their own fields only")
    func commands() {
        #expect(command(["t": "filters", "op": "get"]) == .read)
        #expect(command(["t": "filters", "op": "on", "value": false]) == .enable(false))
        #expect(
            command(["t": "filters", "op": "add", "url": "https://lists.example/a.txt", "name": "A"])
                == .addList(url: "https://lists.example/a.txt", name: "A"))
        #expect(
            command(["t": "filters", "op": "add", "url": "https://lists.example/a.txt"])
                == .addList(url: "https://lists.example/a.txt", name: ""), "the name is optional")
        #expect(
            command(["t": "filters", "op": "list", "id": "custom-0123456789ab", "value": true])
                == .setList(id: "custom-0123456789ab", on: true))
        #expect(
            command(["t": "filters", "op": "remove", "id": "custom-0123456789ab"])
                == .removeList(id: "custom-0123456789ab"))
    }

    @Test("A switch takes a JSON boolean; ids are a list's own; an address and a name are one short line")
    func refused() {
        for message: [String: Any] in [
            ["t": "filters"],
            ["t": "filters", "op": "on", "value": 1],
            ["t": "filters", "op": "on", "value": "true"],
            ["t": "filters", "op": "list", "id": "easylist", "value": true],
            ["t": "filters", "op": "list", "id": "custom-ZZ", "value": true],
            ["t": "filters", "op": "remove", "id": "custom-../../x"],
            ["t": "filters", "op": "add"],
            ["t": "filters", "op": "add", "url": String(repeating: "a", count: FiltersCommand.maxAddress + 1)],
            ["t": "filters", "op": "add", "url": "https://lists.example/a.txt\nx"],
            [
                "t": "filters", "op": "add", "url": "https://lists.example/a.txt",
                "name": String(repeating: "n", count: 61),
            ],
            ["t": "filters", "op": "add", "url": "https://lists.example/a.txt", "name": 7],
            ["t": "filters", "op": "save", "text": "||ads.example^"],
            ["t": "filters", "op": "delete"],
        ] {
            #expect(command(message) == nil, "\(message)")
        }
    }

    @Test("The rules come in parts; no message carries the whole text, whatever it says")
    func parts() {
        #expect(
            command(["t": "filters", "id": "abc123", "seq": 0, "data": "||ads.example^", "last": true])
                == .part(BookmarkUploads.Part(id: "abc123", seq: 0, data: "||ads.example^", last: true)))
        #expect(command(["t": "filters", "id": "abc123", "seq": -1, "data": "x"]) == nil)
        #expect(command(["t": "filters", "id": "abc123", "seq": true, "data": "x"]) == nil)
        #expect(command(["t": "filters", "id": "a/b", "seq": 0, "data": "x"]) == nil)
        #expect(command(["t": "filters", "id": "abc123", "seq": 0, "text": "x"]) == nil)
    }

    @Test("The server holds the rules to the TV's own limit, and a text past it fails as too large")
    func uploadLimit() {
        #expect(FiltersCommand.maxBytes == MyFilters.maxTextBytes)
        var uploads = BookmarkUploads(FiltersCommand.uploads)
        let chunk = String(repeating: "x", count: 10_000)
        var outcome = BookmarkUploads.Outcome.waiting
        for seq in 0..<4 where outcome == .waiting {
            outcome = uploads.receive(.init(id: "big", seq: seq, data: chunk, last: seq == 3), from: 1, now: 0)
        }
        #expect(outcome == .failed(FiltersNotice.tooLarge))
        let small = uploads.receive(.init(id: "ok", seq: 0, data: "||ads.example^", last: true), from: 1, now: 1)
        #expect(small == .complete("||ads.example^"))
    }

    @Test("Each refusal BrowserCore can give a list has its notice, and the address and name limits match")
    func refusalsMatch() {
        #expect(FiltersNotice.listRefusals == CustomBlocklists.Refusal.allCases.map(\.rawValue))
        #expect(FiltersCommand.maxAddress == CustomBlocklists.maxAddress)
        #expect(FiltersCommand.maxName == CustomBlocklists.maxName)
        for failure in [
            MyFiltersFailure.tooLarge(bytes: 0), .badRule(MyFiltersProblem(line: 1, text: "", reason: ""), more: 0),
            .notConverted(.converterFailed("")),
        ] {
            #expect(FiltersNotice.all.contains(failure.code))
        }
    }

    @Test("The state carries the number of My Filters only when there is one")
    func revisionInState() throws {
        var state = RemoteState.make(tabs: [], selected: nil, favorites: [], prompt: nil, media: nil)
        #expect(state.message["filters"] == nil)
        state.filters = 42
        #expect(state.message["filters"] as? Int == 42)
    }
}
