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
        #expect(RemoteCommand(["t": "type", "text": "hi", "submit": true]) == .type(text: "hi", submit: true))
        #expect(RemoteCommand(["t": "tab", "op": "new"]) == .newTab)
        #expect(RemoteCommand(["t": "tab", "op": "select", "id": id.uuidString]) == .selectTab(id))
        #expect(RemoteCommand(["t": "tab", "op": "close", "id": id.uuidString]) == .closeTab(id))
        #expect(RemoteCommand(["t": "fav", "id": id.uuidString]) == .openFavorite(id))
        #expect(RemoteCommand(["t": "media", "op": "toggle"]) == .media(.toggle))
        #expect(RemoteCommand(["t": "media", "op": "skip", "by": -10]) == .media(.skip(-10)))
        #expect(RemoteCommand(["t": "media", "op": "seek", "to": 61.5]) == .media(.seek(61.5)))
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
            .init(id: normal, title: "News", url: URL(string: "https://news.example/a"), isPrivate: false),
            .init(id: secret, title: "Private thing", url: URL(string: "https://private.example/x"), isPrivate: true),
        ]
    }

    @Test("Private tabs are never published: not in the list, and not as the page on screen")
    func privateTabs() throws {
        let media = RemoteState.Media(title: "Clip", playing: true, time: 3, duration: 10, rate: 1, native: false)
        let state = RemoteState.make(
            tabs: tabs, selected: secret, favorites: [], prompt: (title: "Card number", secure: false), media: media)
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
            tabs: tabs, selected: normal, favorites: [(UUID(), "Fav", URL(string: "https://fav.example")!)],
            prompt: (title: "Search", secure: true), media: nil)
        #expect(state.page == .init(title: "News", url: "https://news.example/a"))
        #expect(state.tabs.first?.active == true)
        #expect(state.prompt == .init(title: "Search", secure: true))
        #expect(state.favorites.count == 1)
        #expect(state.message["t"] as? String == "state")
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
}
