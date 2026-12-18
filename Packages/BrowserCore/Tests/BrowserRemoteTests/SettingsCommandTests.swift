import BrowserCore
import Foundation
import Testing

@testable import BrowserRemote

/// The Settings page on the phone (docs/remote.md, Settings on the phone): what a message may carry
/// is checked here, before the app sees it. The TV then holds the id and the value to its own
/// description, so these only pin down the shape: a switch takes a JSON boolean and nothing that
/// merely looks like one, ids are plain ASCII, an engine's edit names only what changed.
@Suite struct SettingsCommandTests {
    private func command(_ message: [String: Any]) -> SettingsCommand? {
        guard case .settings(let command) = RemoteCommand(message) else { return nil }
        return command
    }

    @Test("The description is read with set get; the transport's counter and challenge mean nothing")
    func read() {
        #expect(command(["t": "set", "op": "get"]) == .read)
        #expect(command(["t": "set", "op": "get", "n": 4, "ch": "x"]) == .read)
        #expect(command(["t": "set"]) == nil)
        #expect(command(["t": "set", "op": "reset"]) == nil)
    }

    @Test("A change carries a switch's boolean or a string, by an id of the description")
    func changes() {
        #expect(
            command(["t": "set", "op": "set", "id": "boldText", "value": true])
                == .change(id: "boldText", value: .toggle(true)))
        #expect(
            command(["t": "set", "op": "set", "id": "cursorSpeed", "value": "2.2"])
                == .change(id: "cursorSpeed", value: .text("2.2")))
        #expect(
            command(["t": "set", "op": "set", "id": "blocklist.adguard-122", "value": false])
                == .change(id: "blocklist.adguard-122", value: .toggle(false)))
        #expect(
            command(["t": "set", "op": "set", "id": "homePage", "value": "https://home.example/\u{7}\tx"])
                == .change(id: "homePage", value: .text("https://home.example/ x")), "one line, control characters gone"
        )
        #expect(
            command(["t": "set", "op": "set", "id": "homePage", "value": ""])
                == .change(id: "homePage", value: .text("")))
    }

    @Test("A change with a number for a switch, no value, a list, or a bad id is refused")
    func badChanges() {
        for message: [String: Any] in [
            ["t": "set", "op": "set", "id": "boldText", "value": 1],
            ["t": "set", "op": "set", "id": "boldText", "value": 2.2],
            ["t": "set", "op": "set", "id": "boldText"],
            ["t": "set", "op": "set", "id": "boldText", "value": ["on"]],
            ["t": "set", "op": "set", "id": "boldText", "value": NSNull()],
            ["t": "set", "op": "set", "value": true],
            ["t": "set", "op": "set", "id": "", "value": true],
            ["t": "set", "op": "set", "id": "dark pages", "value": true],
            ["t": "set", "op": "set", "id": "../settings", "value": true],
            ["t": "set", "op": "set", "id": "ŞAPKA", "value": true],
            ["t": "set", "op": "set", "id": String(repeating: "a", count: 65), "value": true],
            ["t": "set", "op": "set", "id": "homePage", "value": String(repeating: "h", count: 2_049)],
        ] {
            #expect(command(message) == nil, "\(message)")
        }
    }

    @Test("Engines: add with name, address and keyword; edit what changed of an engine; delete")
    func engines() {
        #expect(
            command(["t": "engine", "op": "add", "name": "Films", "url": "https://films.example/?q=%s", "keyword": "f"])
                == .addEngine(name: "Films", template: "https://films.example/?q=%s", keyword: "f"))
        #expect(
            command(["t": "engine", "op": "add", "name": "Films", "url": "https://films.example/?q=%s"])
                == .addEngine(name: "Films", template: "https://films.example/?q=%s", keyword: ""),
            "the keyword may be left out")
        #expect(
            command([
                "t": "engine", "op": "edit", "id": "custom-0a1b2c3d", "name": "F", "url": "https://f.example/%s",
                "keyword": "",
            ])
                == .editEngine(id: "custom-0a1b2c3d", name: "F", template: "https://f.example/%s", keyword: ""))
        #expect(
            command(["t": "engine", "op": "edit", "id": "google", "keyword": "gg"])
                == .editEngine(id: "google", name: nil, template: nil, keyword: "gg"))
        // The phone sends only what it changed; the rest stays as the TV has it, so an engine
        // another phone changed meanwhile keeps that change.
        #expect(
            command(["t": "engine", "op": "edit", "id": "custom-0a1b2c3d", "name": "F"])
                == .editEngine(id: "custom-0a1b2c3d", name: "F", template: nil, keyword: nil))
        #expect(
            command(["t": "engine", "op": "edit", "id": "custom-0a1b2c3d", "url": "https://f.example/%s"])
                == .editEngine(id: "custom-0a1b2c3d", name: nil, template: "https://f.example/%s", keyword: nil))
        #expect(
            command(["t": "engine", "op": "delete", "id": "custom-0a1b2c3d"]) == .deleteEngine(id: "custom-0a1b2c3d"))
    }

    @Test("An engine edit of nothing, with a field that is no text, or a bad id is refused")
    func badEngines() {
        for message: [String: Any] in [
            ["t": "engine", "op": "edit", "id": "custom-0a1b2c3d"],
            ["t": "engine", "op": "edit", "id": "custom-0a1b2c3d", "name": 5],
            ["t": "engine", "op": "edit", "id": "custom-0a1b2c3d", "url": "https://f.example/%s", "keyword": 7],
            ["t": "engine", "op": "edit", "id": "custom/0a1b", "keyword": "x"],
            ["t": "engine", "op": "edit", "keyword": "x"],
            ["t": "engine", "op": "add", "url": "https://f.example/%s"],
            ["t": "engine", "op": "add", "name": "F"],
            ["t": "engine", "op": "add", "name": "F", "url": "https://f.example/%s", "keyword": 7],
            ["t": "engine", "op": "delete"],
            ["t": "engine", "op": "default", "id": "bing"],
            ["t": "engine"],
        ] {
            #expect(command(message) == nil, "\(message)")
        }
    }

    @Test("Each engine refusal BrowserCore can give has its notice, and the panel a sentence for it")
    func refusalsMatch() {
        #expect(SettingsNotice.engineRefusals == SearchEngines.Refusal.allCases.map(\.rawValue))
        for refusal in SearchEngines.Refusal.allCases {
            #expect(SettingsNotice.all.contains(SettingsNotice.engine(refusal.rawValue)))
        }
    }

    @Test("The state carries the description's number only when there is one")
    func revisionInState() throws {
        var state = RemoteState.make(tabs: [], selected: nil, favorites: [], prompt: nil, media: nil)
        #expect(state.message["settings"] == nil)
        state.settings = 42
        #expect(state.message["settings"] as? Int == 42)
        let locked = RemoteState.make(tabs: [], selected: nil, favorites: [], prompt: nil, media: nil, locked: true)
        #expect(locked.settings == nil, "a locked profile's state says nothing of its settings")
    }
}
