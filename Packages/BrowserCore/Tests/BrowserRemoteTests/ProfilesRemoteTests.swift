import BrowserRemote
import Foundation
import Testing

/// Profiles on the phone (docs/design/profiles.md, From the phone; docs/remote.md, Protocol). A
/// paired phone drives whichever profile is active and can switch, but "the phone never learns
/// whether a profile has a PIN until the TV asks", never sees a digit of one, and sees nothing of
/// a profile's pages while that profile is locked behind its PIN.
@Suite struct ProfilesRemoteStateTests {
    let tab = UUID()

    private var tabs: [RemoteState.TabInput] {
        [
            .init(
                id: tab, title: "Bank", url: URL(string: "https://bank.example/account"), isPrivate: false,
                letter: "B", color: "#33C773", darkInk: false)
        ]
    }

    private let me = RemoteState.Profile(id: "default", name: "Me", symbol: "person.fill", color: "#1F5FBF")
    private let kids = RemoteState.Profile(id: "0a1b2c3d", name: "Kids", symbol: "star.fill", color: "#B3261E")
    private var guest: RemoteState.Profile { .guest(id: "guest", name: "Misafir") }

    private func json(_ state: RemoteState) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
    }

    @Test("A profile goes out as its id, name and picture only: adding a field here could tell the phone it has a PIN")
    func profileKeys() throws {
        let state = RemoteState.make(
            tabs: tabs, selected: tab, favorites: [], prompt: nil, media: nil, profile: kids,
            profiles: [me, kids, guest])
        let object = try json(state)
        let active = try #require(object["profile"] as? [String: Any])
        #expect(Set(active.keys) == ["id", "name", "symbol", "color"])
        #expect(active["symbol"] as? String == "star.fill" && active["color"] as? String == "#B3261E")
        let listed = try #require(object["profiles"] as? [[String: Any]])
        #expect(listed.map { $0["id"] as? String } == ["default", "0a1b2c3d", "guest"])
        for entry in listed {
            #expect(Set(entry.keys).isSubset(of: ["id", "name", "symbol", "color", "guest"]), "\(entry.keys)")
        }
    }

    @Test("Guest is marked as Guest, named in the TV's language, with no picture of its own")
    func guestProfile() throws {
        let state = RemoteState.make(
            tabs: [], selected: nil, favorites: [], prompt: nil, media: nil, profile: guest, profiles: [me, guest])
        let active = try #require(try json(state)["profile"] as? [String: Any])
        #expect(active["guest"] as? Bool == true && active["name"] as? String == "Misafir")
        #expect(active["symbol"] == nil && active["color"] == nil)
        let first = try #require((try json(state)["profiles"] as? [[String: Any]])?.first)
        #expect(first["guest"] == nil, "only Guest carries the flag")
    }

    @Test("The PIN pad goes out as whose PIN and how many digits, never which ones")
    func pinPad() throws {
        let pad = RemoteState.PinPad(profile: "Kids", digits: 2, step: .current)
        let state = RemoteState.make(
            tabs: tabs, selected: tab, favorites: [], prompt: nil, media: nil, profile: me, profiles: [me, kids],
            pin: pad)
        let pin = try #require(try json(state)["pin"] as? [String: Any])
        #expect(Set(pin.keys) == ["profile", "digits", "step"], "\(pin.keys)")
        #expect(pin["profile"] as? String == "Kids" && pin["digits"] as? Int == 2)
        #expect(pin["step"] as? String == "current")
        var wrong = pad
        wrong.digits = 0
        wrong.msg = .wrong
        let after = RemoteState.make(
            tabs: tabs, selected: tab, favorites: [], prompt: nil, media: nil, profile: me, pin: wrong)
        #expect((try json(after)["pin"] as? [String: Any])?["msg"] as? String == "wrong")
        let none = RemoteState.make(tabs: tabs, selected: tab, favorites: [], prompt: nil, media: nil, profile: me)
        #expect(try json(none)["pin"] == nil, "no pad, no `pin`")
    }

    @Test("While a profile is locked behind its PIN, nothing of its pages, tabs or favourites goes out")
    func locked() throws {
        let media = RemoteState.Media(title: "Film", playing: true, time: 3, duration: 10, rate: 1, native: false)
        let site = RemoteState.Site(name: "bank.example", isPrivate: false, zoom: 1, settings: [], actions: [:])
        let state = RemoteState.make(
            tabs: tabs, selected: tab,
            favorites: [
                .init(
                    id: UUID(), title: "Mail", url: URL(string: "https://mail.example")!, letter: "M", color: "#33C773",
                    darkInk: false)
            ],
            prompt: .init(title: "Password", secure: true), media: media, site: site, profile: kids,
            profiles: [me, kids], pin: .init(profile: "Kids", digits: 1, step: .current), locked: true)
        #expect(state.page == nil && state.tabs.isEmpty && state.favorites.isEmpty)
        #expect(state.prompt == nil && state.media == nil && state.site == nil)
        #expect(state.profile == kids && state.profiles.count == 2 && state.pin?.digits == 1, "the way back in stays")
        let text = String(decoding: try JSONEncoder().encode(state), as: UTF8.self)
        for leak in ["bank.example", "Bank", "mail.example", "Film", "Password"] {
            #expect(!text.contains(leak), "\(leak)")
        }
    }

    @Test("A pattern's pad says so and how many dots, and still never which steps; a PIN's says neither")
    func patternPad() throws {
        let pad = RemoteState.PinPad(profile: "Kids", digits: 3, step: .current, pattern: 5)
        let state = RemoteState.make(
            tabs: tabs, selected: tab, favorites: [], prompt: nil, media: nil, profile: me, pin: pad)
        let pin = try #require(try json(state)["pin"] as? [String: Any])
        #expect(Set(pin.keys) == ["profile", "digits", "step", "kind", "of"], "\(pin.keys)")
        #expect(pin["kind"] as? String == "pattern" && pin["of"] as? Int == 5 && pin["digits"] as? Int == 3)
        let digits = RemoteState.PinPad(profile: "Kids", digits: 3, step: .current)
        #expect(digits.kind == nil && digits.of == nil, "a PIN's pad keeps the keys it had")
    }

    @Test("A state without profiles still encodes the lists the panel expects")
    func withoutProfiles() throws {
        let object = try json(RemoteState.make(tabs: [], selected: nil, favorites: [], prompt: nil, media: nil))
        #expect(object["profile"] == nil && (object["profiles"] as? [Any])?.isEmpty == true)
    }
}

@Suite struct ProfilesRemoteCommandTests {
    @Test("The PIN pad's keys from the phone: a digit, delete and cancel")
    func pinKeys() {
        for digit in 0...9 { #expect(RemoteCommand(["t": "pin", "digit": digit]) == .pin(.digit(digit))) }
        #expect(RemoteCommand(["t": "pin", "delete": true]) == .pin(.delete))
        #expect(RemoteCommand(["t": "pin", "cancel": true]) == .pin(.cancel))
    }

    @Test("A pattern's step from the phone is one of U, D, L and R, one per message")
    func patternKeys() {
        for step in ["U", "D", "L", "R"] { #expect(RemoteCommand(["t": "pin", "dir": step]) == .pin(.step(step))) }
        let bad: [[String: Any]] = [
            ["t": "pin", "dir": "u"], ["t": "pin", "dir": "UD"], ["t": "pin", "dir": "X"], ["t": "pin", "dir": 1],
            ["t": "pin", "dir": "U", "digit": 1], ["t": "pin", "dir": "U", "delete": true], ["t": "pin", "dir": ""],
        ]
        for message in bad { #expect(RemoteCommand(message) == nil, "\(message)") }
    }

    @Test("Anything but one digit 0-9 or one key is refused, so a message cannot type two digits or a guess at one")
    func pinRefuses() {
        let bad: [[String: Any]] = [
            ["t": "pin"], ["t": "pin", "digit": 10], ["t": "pin", "digit": -1], ["t": "pin", "digit": 7.5],
            ["t": "pin", "digit": "7"], ["t": "pin", "digit": true], ["t": "pin", "digit": [1, 2]],
            ["t": "pin", "delete": false], ["t": "pin", "delete": 1], ["t": "pin", "cancel": "yes"],
            ["t": "pin", "digit": 1, "cancel": true], ["t": "pin", "delete": true, "cancel": true],
            ["t": "pin", "digits": "1234"],
        ]
        for message in bad { #expect(RemoteCommand(message) == nil, "\(message)") }
    }

    @Test("A switch names the profile by id; anything that cannot be one of the TV's ids is refused")
    func profile() {
        #expect(RemoteCommand(["t": "profile", "id": "default"]) == .profile("default"))
        #expect(RemoteCommand(["t": "profile", "id": "guest"]) == .profile("guest"))
        #expect(RemoteCommand(["t": "profile", "id": "0a1b2c3d"]) == .profile("0a1b2c3d"))
        let bad: [[String: Any]] = [
            ["t": "profile"], ["t": "profile", "id": ""], ["t": "profile", "id": 7],
            ["t": "profile", "id": "../default"], ["t": "profile", "id": "a b"],
            ["t": "profile", "id": String(repeating: "a", count: 17)], ["t": "profile", "id": "défault"],
        ]
        for message in bad { #expect(RemoteCommand(message) == nil, "\(message)") }
    }

    @Test("Neither command carries anything but its key or id: a PIN never travels whole")
    func noWholePIN() {
        #expect(RemoteCommand(["t": "profile", "id": "0a1b2c3d", "pin": "1234"]) == .profile("0a1b2c3d"))
        #expect(RemoteCommand(["t": "pin", "digit": 1234]) == nil)
    }
}
