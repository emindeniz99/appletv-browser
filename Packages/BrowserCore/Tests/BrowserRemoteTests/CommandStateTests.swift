import BrowserRemote
import Foundation
import Testing

@Suite struct RemoteCommandTests {
    let id = UUID()

    @Test("Each command the panel sends is understood")
    func parses() {
        #expect(RemoteCommand(["t": "m", "dx": 3, "dy": -2.5]) == .move(dx: 3, dy: -2.5))
        #expect(RemoteCommand(["t": "s", "dx": 0, "dy": 40]) == .scroll(dx: 0, dy: 40))
        #expect(RemoteCommand(["t": "c"]) == .click)
        #expect(RemoteCommand(["t": "d"]) == .doubleClick)
        #expect(RemoteCommand(["t": "k"]) == .keepAlive)
        #expect(
            RemoteCommand(["t": "open", "text": "apple.com", "newTab": true]) == .open(text: "apple.com", newTab: true))
        // A page of the phone's Library is the TV's own, not one the phone sent.
        #expect(
            RemoteCommand(["t": "open", "text": "apple.com", "newTab": true, "library": true])
                == .open(text: "apple.com", newTab: true, isFromLibrary: true))
        #expect(RemoteCommand(["t": "type", "text": "hi", "submit": true]) == .type(text: "hi", submit: true))
        #expect(RemoteCommand(["t": "tab", "op": "new"]) == .newTab)
        #expect(RemoteCommand(["t": "tab", "op": "select", "id": id.uuidString]) == .selectTab(id))
        #expect(RemoteCommand(["t": "tab", "op": "close", "id": id.uuidString]) == .closeTab(id))
        #expect(RemoteCommand(["t": "fav", "id": id.uuidString]) == .openFavorite(id))
        #expect(RemoteCommand(["t": "media", "op": "toggle"]) == .media(.toggle))
        #expect(RemoteCommand(["t": "media", "op": "skip", "by": -10]) == .media(.skip(-10)))
        #expect(RemoteCommand(["t": "media", "op": "seek", "to": 61.5]) == .media(.seek(61.5)))
    }

    @Test("Play Stream Address takes only a web address, so a pasted script or file never reaches the player")
    func parsesStreamAddress() {
        let address = "https://cdn.example/hls/master.m3u8?token=abc"
        #expect(RemoteCommand(["t": "media", "op": "play", "url": address]) == .media(.play(URL(string: address)!)))
        for url: Any in [
            "javascript:alert(1)", "file:///etc/hosts", "https://", "cdn.example/v.m3u8", "https://a.example/a b.mp4",
            "https://a.example/" + String(repeating: "a", count: 2_048), 7,
        ] {
            #expect(RemoteCommand(["t": "media", "op": "play", "url": url]) == nil, "\(url)")
        }
        #expect(RemoteCommand(["t": "media", "op": "play"]) == nil)
    }

    @Test("Huge numbers are clamped, so one message cannot fling the pointer or the playhead")
    func clamps() {
        #expect(RemoteCommand(["t": "m", "dx": 1e9, "dy": -1e9]) == .move(dx: 500, dy: -500))
        #expect(RemoteCommand(["t": "media", "op": "skip", "by": 99_999]) == .media(.skip(600)))
    }

    @Test("Malformed commands are ignored rather than guessed at")
    func refuses() {
        let bad: [[String: Any]] = [
            [:], ["t": "zap"], ["t": "m", "dx": "1", "dy": 1], ["t": "m", "dx": true, "dy": 1], ["t": "m", "dx": 1],
            ["t": "open", "text": ""], ["t": "open", "text": String(repeating: "a", count: 2_049)],
            ["t": "tab", "op": "select", "id": "nope"], ["t": "tab", "op": "burn"], ["t": "fav"],
            ["t": "media", "op": "seek", "to": -1], ["t": "media", "op": "skip"],
        ]
        for message in bad { #expect(RemoteCommand(message) == nil, "\(message)") }
    }

    @Test("Round 2's commands: the remote's buttons, zoom, This Site and a listed control")
    func parsesRoundTwo() {
        #expect(RemoteCommand(["t": "btn", "b": "back"]) == .button(.back))
        #expect(RemoteCommand(["t": "btn", "b": "menu"]) == .button(.menu))
        #expect(RemoteCommand(["t": "btn", "b": "home"]) == .button(.home))
        #expect(RemoteCommand(["t": "btn", "b": "select"]) == .button(.select))
        #expect(RemoteCommand(["t": "zoom", "op": "in"]) == .zoom(.zoomIn))
        #expect(RemoteCommand(["t": "zoom", "op": "out"]) == .zoom(.zoomOut))
        #expect(RemoteCommand(["t": "zoom", "op": "reset"]) == .zoom(.reset))
        #expect(
            RemoteCommand(["t": "site", "key": "requestAs", "value": "desktop"])
                == .siteSetting(.requestAs, value: "desktop"))
        #expect(RemoteCommand(["t": "site", "key": "dark", "value": NSNull()]) == .siteSetting(.dark, value: nil))
        #expect(RemoteCommand(["t": "site", "key": "javaScript"]) == .siteSetting(.javaScript, value: nil))
        #expect(
            RemoteCommand(["t": "site", "key": "blocking", "value": "off"]) == .siteSetting(.blocking, value: "off"))
        #expect(RemoteCommand(["t": "site", "op": "clear"]) == .siteAction(.clearData))
        #expect(RemoteCommand(["t": "site", "op": "reset"]) == .siteAction(.reset))
        #expect(RemoteCommand(["t": "site", "op": "fit"]) == .siteAction(.fitToWidth))
        #expect(RemoteCommand(["t": "site", "op": "home"]) == .siteAction(.setHomePage))
        #expect(
            RemoteCommand(["t": "site", "key": "textSize", "value": "75"]) == .siteSetting(.textSize, value: "75"))
        #expect(
            RemoteCommand(["t": "site", "key": "boldText", "value": NSNull()]) == .siteSetting(.boldText, value: nil))
        #expect(
            RemoteCommand(["t": "site", "key": "minimumFontSize", "value": "0"])
                == .siteSetting(.minimumFontSize, value: "0"))
        #expect(RemoteCommand(["t": "ctl", "id": 7, "i": 3]) == .control(screen: 7, index: 3))
    }

    @Test("The phone's held Back asks for Tab History as `history`; a name the TV does not know does nothing")
    func parsesTabHistoryButton() {
        #expect(RemoteCommand(["t": "btn", "b": "history"]) == .button(.tabHistory))
        #expect(RemoteCommand(["t": "btn", "b": "tabHistory"]) == nil, "the wire name, not the Swift case's")
        #expect(RemoteCommand(["t": "btn", "b": "History"]) == nil)
        #expect(RemoteCommand(["t": "btn", "b": "power"]) == nil)
    }

    @Test("The held Play/Pause is its own button: a tap's Menu pauses what the menu covers, a hold does not")
    func parsesMenuHoldButton() {
        #expect(RemoteCommand(["t": "btn", "b": "menuhold"]) == .button(.menuHold))
        #expect(RemoteCommand(["t": "btn", "b": "menu"]) != .button(.menuHold))
        #expect(RemoteCommand(["t": "btn", "b": "menuHold"]) == nil, "the wire name, not the Swift case's")
    }

    @Test("The button names are protocol the phone sends (docs/remote.md): renaming one breaks paired phones")
    func buttonWireNames() {
        #expect(
            RemoteCommand.Button.allCases.map(\.rawValue) == ["back", "menu", "home", "select", "history", "menuhold"])
    }

    @Test(
        "A site choice outside its own values (a number is held to the TV's list in PhonePage), a switch set to Default, or a bad index is refused"
    )
    func refusesRoundTwo() {
        let bad: [[String: Any]] = [
            ["t": "btn"], ["t": "btn", "b": "power"], ["t": "zoom", "op": "max"],
            ["t": "site", "key": "requestAs", "value": "fridge"], ["t": "site", "key": "javaScript", "value": "on"],
            ["t": "site", "key": "blocking"], ["t": "site", "key": "secret", "value": "on"],
            ["t": "site", "op": "burn"],
            ["t": "site", "key": "textSize", "value": "12345"], ["t": "site", "key": "minimumFontSize", "value": "-1"],
            ["t": "site", "key": "textSize", "value": "big"], ["t": "site", "key": "textSize", "value": "٣٠٠"],
            ["t": "ctl", "id": 1, "i": -1], ["t": "ctl", "id": 1, "i": 200], ["t": "ctl", "id": 1, "i": 1.5],
            ["t": "ctl", "i": 1], ["t": "ctl", "id": "1", "i": 1],
        ]
        for message in bad { #expect(RemoteCommand(message) == nil, "\(message)") }
    }

    @Test("The agent's raw commands stay agent-only, round 2 or not")
    func agentStaysAgentOnly() {
        #expect(RemoteCommand(["t": "press", "id": "sidebar.settings"]) == nil)
        #expect(RemoteCommand(["t": "key", "key": "menu"]) == nil)
        #expect(RemoteCommand(["t": "ui"]) == nil)
    }

    @Test("Control characters are stripped from typed text")
    func stripsControls() {
        #expect(RemoteCommand(["t": "type", "text": "a\u{0}b\nc\td"]) == .type(text: "abc\td", submit: false))
    }
}

@Suite struct RemoteStateTests {
    let normal = UUID()
    let secret = UUID()

    private var tabs: [RemoteState.TabInput] {
        [
            .init(
                id: normal, title: "News", url: URL(string: "https://news.example/a"), isPrivate: false, letter: "N",
                color: "#33C773", darkInk: false),
            .init(
                id: secret, title: "Private thing", url: URL(string: "https://private.example/x"), isPrivate: true,
                letter: "P", color: "#FAC733", darkInk: true),
        ]
    }

    @Test("Private tabs are never published: not in the list, and not as the page on screen")
    func privateTabs() throws {
        let media = RemoteState.Media(title: "Clip", playing: true, time: 3, duration: 10, rate: 1, native: false)
        let state = RemoteState.make(
            tabs: tabs, selected: secret, favorites: [], prompt: .init(title: "Card number", secure: false),
            media: media)
        #expect(state.tabs.map(\.id) == [normal.uuidString])
        #expect(state.page == nil)
        #expect(state.prompt == .init(title: nil, secure: false), "a prompt is announced, without its label")
        #expect(state.media?.title == nil)
        let json = String(decoding: try JSONEncoder().encode(state), as: UTF8.self)
        #expect(!json.contains("private.example") && !json.contains("Private thing") && !json.contains("Card number"))
        #expect(!json.contains(secret.uuidString))
    }

    @Test("A normal tab on screen is published with its prompt label, never a value")
    func normalTab() {
        let state = RemoteState.make(
            tabs: tabs, selected: normal,
            favorites: [
                .init(
                    id: UUID(), title: "Fav", url: URL(string: "https://fav.example")!, letter: "F", color: "#FAC733",
                    darkInk: true)
            ],
            prompt: .init(title: "Search", secure: true), media: nil)
        #expect(state.page == .init(title: "News", url: "https://news.example/a"))
        #expect(state.tabs.first?.active == true)
        #expect(state.prompt == .init(title: "Search", secure: true))
        #expect(state.favorites.count == 1)
        #expect(state.message["t"] as? String == "state")
    }

    // The search screen told the user to type on the phone while the phone showed no prompt (new-user
    // walkthrough, 2026-12-17, finding 7; C61). The phone must learn that it is open, in a private
    // tab too, and nothing more: no label, never what the field holds.
    @Test("The search screen goes out as a search prompt, with no title in either kind of tab")
    func searchPrompt() throws {
        let search = RemoteState.Prompt(title: nil, secure: false, search: true)
        for selected in [normal, secret] {
            let state = RemoteState.make(tabs: tabs, selected: selected, favorites: [], prompt: search, media: nil)
            #expect(state.prompt == search)
            let object = try #require(
                JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
            let prompt = try #require(object["prompt"] as? [String: Any])
            #expect(prompt["search"] as? Bool == true && prompt["title"] == nil)
            #expect(Set(prompt.keys) == ["secure", "search"])
        }
        // A page's field says nothing about search, so the phone shows its label as before.
        let field = RemoteState.make(
            tabs: tabs, selected: normal, favorites: [], prompt: .init(title: "Name", secure: false), media: nil)
        let json = String(decoding: try JSONEncoder().encode(field), as: UTF8.self)
        #expect(!json.contains("\"search\""))
    }

    // The phone drew favourites with its own letters and colours (first-time walkthrough,
    // 2026-12-16, finding 14): the TV now sends the tile it draws, and the phone draws only that.
    @Test("A favourite goes out with the TV's tile: its letter, colour and ink; the globe has no letter")
    func favoriteTile() throws {
        let favorites: [RemoteState.Favorite] = [
            .init(
                id: UUID(), title: "Example", url: URL(string: "https://example.com")!, letter: "E", color: "#33C773",
                darkInk: false),
            .init(
                id: UUID(), title: "Router", url: URL(string: "http://192.0.2.1")!, letter: nil, color: "#48484A",
                darkInk: false),
        ]
        let state = RemoteState.make(tabs: [], selected: nil, favorites: favorites, prompt: nil, media: nil)
        let sent = try #require(state.message["favorites"] as? [[String: Any]])
        #expect(sent.map { $0["title"] as? String } == ["Example", "Router"], "in the TV's order")
        #expect(sent[0]["letter"] as? String == "E" && sent[0]["color"] as? String == "#33C773")
        #expect(sent[0]["darkInk"] as? Bool == false)
        #expect(sent[1]["letter"] == nil && sent[1]["color"] as? String == "#48484A", "the globe")
    }

    // The phone drew tab tiles from its own eight colours after the favourites had moved to the
    // TV's (walkthrough follow-up, 2026-12-17): a site's tile differed between the two lists.
    @Test("A tab goes out with the TV's tile, as a favourite does; a tab on the start page has none")
    func tabTile() throws {
        let start = UUID()
        let input =
            tabs + [
                .init(id: start, title: "", url: nil, isPrivate: false, letter: nil, color: nil, darkInk: false)
            ]
        let state = RemoteState.make(tabs: input, selected: normal, favorites: [], prompt: nil, media: nil)
        let sent = try #require(state.message["tabs"] as? [[String: Any]])
        #expect(sent.count == 2, "the private tab stays off the phone, tile and all")
        #expect(sent[0]["letter"] as? String == "N" && sent[0]["color"] as? String == "#33C773")
        #expect(sent[0]["darkInk"] as? Bool == false)
        #expect(sent[1]["color"] == nil && sent[1]["letter"] == nil, "the start page: the phone draws the house")
    }

    @Test("Over a private tab the Page tab has no site name and no value for what it cannot change")
    func privateSite() throws {
        let site = RemoteState.Site(
            name: "private.example", isPrivate: false, zoom: 1.25,
            settings: [
                .init(key: "requestAs", value: "desktop", fallback: "appleTV", enabled: false),
                .init(key: "cookieBanners", value: "on", enabled: true),
            ], actions: ["clear": true, "reset": false])
        let state = RemoteState.make(tabs: tabs, selected: secret, favorites: [], prompt: nil, media: nil, site: site)
        #expect(state.site?.name == nil && state.site?.isPrivate == true && state.site?.zoom == 1.25)
        #expect(state.site?.settings.first == .init(key: "requestAs", value: nil, fallback: nil, enabled: false))
        #expect(state.site?.settings.last?.value == "on", "a switch This Site leaves on in a private tab")
        let json = String(decoding: try JSONEncoder().encode(state), as: UTF8.self)
        #expect(!json.contains("private.example") && !json.contains("desktop"))

        let normalState = RemoteState.make(
            tabs: tabs, selected: normal, favorites: [], prompt: nil, media: nil,
            site: .init(name: "news.example", isPrivate: false, zoom: 1, settings: site.settings, actions: [:]))
        #expect(normalState.site?.name == "news.example" && normalState.site?.settings.first?.value == "desktop")
    }

    @Test("The playhead is resent only when the phone's own guess would be off")
    func mediaClock() {
        let playing = RemoteState.Media(title: "v", playing: true, time: 10, duration: 100, rate: 1, native: true)
        var later = playing
        later.time = 15.3
        #expect(!MediaClock.needsUpdate(sent: playing, sentAt: 0, current: later, now: 5))
        later.time = 40
        #expect(MediaClock.needsUpdate(sent: playing, sentAt: 0, current: later, now: 5), "a seek")
        var paused = playing
        paused.playing = false
        #expect(MediaClock.needsUpdate(sent: playing, sentAt: 0, current: paused, now: 0))
        #expect(MediaClock.needsUpdate(sent: nil, sentAt: 0, current: playing, now: 0))
        #expect(MediaClock.needsUpdate(sent: playing, sentAt: 0, current: nil, now: 0))
        #expect(!MediaClock.needsUpdate(sent: nil, sentAt: 0, current: nil, now: 0))
        #expect(
            RemoteState.Media(title: nil, playing: true, time: 0, duration: .infinity, rate: 1, native: true).duration
                == nil)
    }

    @Test("The state names the TV's network choice, so the phone shows its banner again on a switch to Home")
    func networkChoice() {
        var state = RemoteState.make(tabs: [], selected: nil, favorites: [], prompt: nil, media: nil)
        #expect(state.message["network"] == nil, "nothing is sent until the TV sets it")
        state.network = "home"
        #expect(state.message["network"] as? String == "home")
        state.network = "shared"
        #expect(state.message["network"] as? String == "shared")
    }
}
