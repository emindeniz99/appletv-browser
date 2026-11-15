import BrowserCore
import BrowserRemote
import Foundation
import Testing

/// Profiles on the phone (`prof`, docs/remote.md): the shapes the TV reads, and the refusals the
/// panel has words for held to BrowserCore's.
@Suite struct ProfileCommandTests {
    private func parse(_ message: [String: Any]) -> ProfileCommand? {
        guard case .profiles(let command) = RemoteCommand(message) else { return nil }
        return command
    }

    @Test("A new profile names itself and its picture in the state's own words")
    func add() {
        #expect(
            parse(["t": "prof", "op": "add", "name": "  Kids \n room ", "symbol": "star.fill", "color": "#b3261e"])
                == .add(name: "Kids room", symbol: "star.fill", color: "#B3261E"))
        // An empty name reaches the TV, which says the profile needs one.
        #expect(
            parse(["t": "prof", "op": "add", "name": " ", "symbol": "star.fill", "color": "#B3261E"])
                == .add(
                    name: "", symbol: "star.fill", color: "#B3261E"))
        #expect(parse(["t": "prof", "op": "add", "name": "Kids", "symbol": "star.fill"]) == nil, "no colour")
        #expect(parse(["t": "prof", "op": "add", "name": "Kids", "symbol": "<img>", "color": "#B3261E"]) == nil)
        #expect(parse(["t": "prof", "op": "add", "name": "Kids", "symbol": "star.fill", "color": "red"]) == nil)
        #expect(
            parse([
                "t": "prof", "op": "add", "name": String(repeating: "a", count: 81), "symbol": "star.fill",
                "color": "#B3261E",
            ])
                == nil)
    }

    @Test("An edit changes the fields it names, at least one, each well formed")
    func edit() {
        #expect(
            parse(["t": "prof", "op": "edit", "id": "0a1b2c3d", "name": "Work"])
                == .edit(
                    id: "0a1b2c3d", name: "Work", symbol: nil, color: nil))
        #expect(
            parse(["t": "prof", "op": "edit", "id": "default", "symbol": "moon.fill", "color": "#1F5FBF"])
                == .edit(
                    id: "default", name: nil, symbol: "moon.fill", color: "#1F5FBF"))
        #expect(parse(["t": "prof", "op": "edit", "id": "0a1b2c3d"]) == nil, "nothing to change")
        #expect(parse(["t": "prof", "op": "edit", "id": "0a1b2c3d", "name": "Work", "color": 3]) == nil)
        #expect(parse(["t": "prof", "op": "edit", "id": "../x", "name": "Work"]) == nil)
    }

    @Test("A delete and a preview name profiles by id")
    func deleteAndPreview() {
        #expect(parse(["t": "prof", "op": "delete", "id": "0a1b2c3d"]) == .delete(id: "0a1b2c3d"))
        #expect(parse(["t": "prof", "op": "delete"]) == nil)
        #expect(
            parse(["t": "prof", "op": "preview", "from": "default", "to": "0a1b2c3d"])
                == .preview(
                    from: "default", to: "0a1b2c3d"))
        #expect(parse(["t": "prof", "op": "preview", "from": "default"]) == nil)
    }

    @Test("A copy names its sections and a mode, Merge or Replace")
    func copy() {
        #expect(
            parse([
                "t": "prof", "op": "copy", "from": "default", "to": "0a1b2c3d", "sections": ["bookmarks", "settings"],
                "mode": "merge",
            ])
                == .copy(from: "default", to: "0a1b2c3d", sections: ["bookmarks", "settings"], replace: false))
        #expect(
            parse([
                "t": "prof", "op": "copy", "from": "default", "to": "0a1b2c3d", "sections": ["history"],
                "mode": "replace",
            ])
                == .copy(from: "default", to: "0a1b2c3d", sections: ["history"], replace: true))
        #expect(
            parse(["t": "prof", "op": "copy", "from": "default", "to": "0a1b2c3d", "sections": [], "mode": "merge"])
                == nil)
        #expect(
            parse([
                "t": "prof", "op": "copy", "from": "default", "to": "0a1b2c3d", "sections": ["a b"], "mode": "merge",
            ]) == nil)
        #expect(
            parse(["t": "prof", "op": "copy", "from": "default", "to": "0a1b2c3d", "sections": ["tabs"]]) == nil,
            "no mode")
    }

    @Test("The PIN from the phone's pad is four digits, or a pattern of 4 to 6 of U, D, L and R")
    func unlock() {
        #expect(
            parse(["t": "prof", "op": "unlock", "id": "0a1b2c3d", "pin": "0420"])
                == .unlock(id: "0a1b2c3d", pin: "0420"))
        for pattern in ["UDLR", "UUDDL", "LRLRUD"] {
            #expect(
                parse(["t": "prof", "op": "unlock", "id": "0a1b2c3d", "pin": pattern])
                    == .unlock(id: "0a1b2c3d", pin: pattern))
        }
        for pin: Any in ["042", "04200", "04a0", 420, "٠٤٢٠", "UDL", "UDLRUDL", "udlr", "UD12", "UDLX"] {
            #expect(parse(["t": "prof", "op": "unlock", "id": "0a1b2c3d", "pin": pin]) == nil, "\(pin)")
        }
    }

    @Test("The refusals the panel has words for are BrowserCore's, and the done ones go without a warning")
    func notices() {
        #expect(ProfileNotice.refusals.sorted() == ProfileManagement.Refusal.allCases.map(\.rawValue).sorted())
        #expect(ProfileNotice.done.isSubset(of: Set(ProfileNotice.all)))
        #expect(Set(ProfileNotice.all).count == ProfileNotice.all.count)
    }
}
