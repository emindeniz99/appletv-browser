//
//  RemoteCommand.swift
//  BrowserRemote
//
//  What the phone can ask for, read from an opened message. Everything is checked here: numbers
//  must be finite and are clamped, text has a length limit, ids must be UUIDs. A message that is
//  not one of these is ignored.
//
//  The agent commands (`ui`, `press`, `key`) are read only when the server was started with agent
//  access (`-WBAgentAccess YES` with a test secret, docs/remote.md); otherwise they are unknown.
//  The distribution build has none (docs/testing.md, The distribution build).
//

import Foundation

public enum RemoteCommand: Sendable, Equatable {
    /// Moves the pointer by (dx, dy) screen points.
    case move(dx: Double, dy: Double)
    /// Scrolls the page by (dx, dy) points.
    case scroll(dx: Double, dy: Double)
    case click
    /// The second click of a double click (the page gets `detail` 2).
    case doubleClick
    /// Opens `text` (an address, or words to search for) in the tab on screen or a new tab.
    /// `isFromLibrary`: a page the TV keeps already, opened from the phone's Library, so the start
    /// page does not list it as sent from the phone (`SentPages`).
    case open(text: String, newTab: Bool, isFromLibrary: Bool = false)
    /// A link from Open on TV (`open` with `share: true`), checked, with the phone that shared it.
    case share(SharedLink)
    /// Fills the prompt on the TV with `text`, and submits it when `submit` is true.
    case type(text: String, submit: Bool)
    case selectTab(UUID)
    case closeTab(UUID)
    case newTab
    case openFavorite(UUID)
    /// Changes the favourites (`fav` with `op`; docs/remote.md, Bookmarks on the phone).
    case favorite(FavoriteEdit)
    /// Bookmark import and export (`import`, `export`).
    case bookmarks(BookmarkTransfer)
    /// The Library: what the phone reads and the edits of bookmarks, history and Website Settings
    /// (`lib`, `bm`, `hist`, `web`; `LibraryCommand`).
    case library(LibraryCommand)
    /// Back Up and Restore (`backup`, `restore`; `BackupTransfer`).
    case backup(BackupTransfer)
    /// The Settings page: the description, a setting's new value, the search engines (`set`,
    /// `engine`; `SettingsCommand`).
    case settings(SettingsCommand)
    /// My Filters and the lists added by address (`filters`; `FiltersCommand`).
    case filters(FiltersCommand)
    /// Add-ons on the phone (`addons`, `addon`; `AddOnCommand`).
    case addOns(AddOnCommand)
    case media(Media)
    /// A subtitle file for the native player and its controls (`sub`; `SubtitleTransfer`).
    case subtitles(SubtitleTransfer)
    /// The TV's diagnostics log for this phone, and Clear Log (`diag`; `DiagnosticsCommand`).
    case diagnostics(DiagnosticsCommand)
    /// Keeps the connection open; does nothing in the app. One with a probe (`p`) is answered by
    /// the server at once (`keepAliveEcho`).
    case keepAlive
    /// A Siri Remote button (`btn`).
    case button(Button)
    /// The zoom of the page on screen (`zoom`).
    case zoom(Zoom)
    /// One of This Site's choices for the page's site (`site` with `key` and `value`); a nil value
    /// is Default.
    case siteSetting(SiteSetting, value: String?)
    /// One of This Site's buttons (`site` with `op`).
    case siteAction(SiteAction)
    /// Presses control `index` of the listed screen `screen` (`ctl`, `RemoteScreen`).
    case control(screen: Int, index: Int)
    /// A key of the PIN pad on the TV (`pin`), only while one is up.
    case pin(PinKey)
    /// A PIN key from a session that is locked (`SessionLocks`): it goes to that session's own
    /// pad, never the TV's. Only the server makes it; no message parses to it.
    case sessionPIN(PinKey)
    /// Switches to profile `id` (`profile`): at once, or after its PIN on the TV's pad.
    case profile(String)
    /// Creates, edits, deletes or copies profiles (`prof`; `ProfileCommand`).
    case profiles(ProfileCommand)
    #if !DISTRIBUTION
        /// A test agent's request (`AgentRequest`); only with agent access, which the distribution
        /// build has none of.
        case agent(AgentRequest)
    #endif

    /// The PIN pad's keys: one digit (0–9), one pattern step (`U`, `D`, `L` or `R`), delete the
    /// last one, or cancel the pad.
    public enum PinKey: Sendable, Equatable {
        case digit(Int)
        case step(String)
        case delete
        case cancel
    }

    /// A change to the favourites, each naming the favourite by its id, so a list the phone has
    /// not refreshed yet cannot change the wrong one.
    public enum FavoriteEdit: Sendable, Equatable {
        /// The page on screen becomes a favourite.
        case addPage
        case rename(UUID, title: String)
        /// To place `to` among the favourites (the TV clamps it to the list).
        case move(UUID, to: Int)
        case delete(UUID)
    }

    public enum BookmarkTransfer: Sendable, Equatable {
        /// One part of a file (`import` with `seq` and `data`). The server puts the parts together
        /// (`BookmarkUploads`); the app gets only `file`.
        case part(BookmarkUploads.Part)
        /// A whole file from the phone. Only the server makes it; no message parses to it.
        case file(id: String, text: String)
        /// Add what the preview of file `id` listed.
        case add(id: String)
        /// Forget file `id` without adding anything.
        case cancel(id: String)
        /// The active profile's bookmarks as a bookmark file, for this phone.
        case export
    }

    /// A favourite's title from the phone: one line, at most this many characters.
    public static let maxTitle = 200
    /// The farthest place a move may name; the TV keeps at most 1,500 bookmarks.
    public static let maxPlace = 10_000

    /// The longest profile id the TV makes is 8 characters ("default", "guest", 8 hex digits).
    public static let maxProfileID = 16

    /// The Siri Remote's buttons, as the phone has them. Menu is Play/Pause, which opens the
    /// browser's menu; Home is the start page, not the TV's Home Screen. Tab History is the
    /// phone's held Back: the menu's Tab History for the tab on screen. Menu Hold is the held
    /// Play/Pause: the menu, with the media playing on under it.
    public enum Button: String, Sendable, CaseIterable {
        case back, menu, home, select
        case tabHistory = "history"
        case menuHold = "menuhold"
    }

    public enum Zoom: String, Sendable, CaseIterable {
        case zoomOut = "out"
        case zoomIn = "in"
        case reset
    }

    public enum SiteAction: String, Sendable, CaseIterable {
        case fitToWidth = "fit"
        case clearData = "clear"
        case reset
        /// Set Current Page as Home Page, as in Settings.
        case setHomePage = "home"
    }

    public enum Media: Sendable, Equatable {
        case toggle
        /// Seconds forward (or back, when negative).
        case skip(Double)
        /// Seconds from the start.
        case seek(Double)
        /// Play Stream Address (C22): a stream address pasted on the phone, for the TV's player,
        /// checked as a shared link is (`SharedLink.url`: http or https, a host, no spaces).
        case play(URL)
    }

    public static let maxDelta = 500.0
    public static let maxText = 2_048
    public static let maxSkip = 600.0

    /// The message's command. Agent commands need `agentAccess`; without it they are unknown. A
    /// share needs `phone`, the paired phone the message came from.
    public init?(_ message: [String: Any], agentAccess: Bool = false, phone: String? = nil) {
        guard let kind = message["t"] as? String else { return nil }
        #if !DISTRIBUTION
            if AgentRequest.kinds.contains(kind) {
                guard agentAccess, let request = AgentRequest(message) else { return nil }
                self = .agent(request)
                return
            }
        #endif
        switch kind {
        case "m", "s":
            guard let dx = Self.number(message["dx"]), let dy = Self.number(message["dy"]) else { return nil }
            let clamped = (Self.clamp(dx, Self.maxDelta), Self.clamp(dy, Self.maxDelta))
            self = kind == "m" ? .move(dx: clamped.0, dy: clamped.1) : .scroll(dx: clamped.0, dy: clamped.1)
        case "c": self = .click
        case "d": self = .doubleClick
        case "k": self = .keepAlive
        case "open" where message["share"] as? Bool == true:
            guard let phone,
                let link = SharedLink(message["text"], newTab: message["newTab"] as? Bool ?? true, phone: phone)
            else { return nil }
            self = .share(link)
        case "open":
            guard let text = Self.text(message["text"]), !text.isEmpty else { return nil }
            self = .open(
                text: text, newTab: message["newTab"] as? Bool ?? false,
                isFromLibrary: message["library"] as? Bool ?? false)
        case "type":
            guard let text = Self.text(message["text"]) else { return nil }
            self = .type(text: text, submit: message["submit"] as? Bool ?? false)
        case "tab":
            switch message["op"] as? String {
            case "new": self = .newTab
            case "select":
                guard let id = Self.uuid(message["id"]) else { return nil }
                self = .selectTab(id)
            case "close":
                guard let id = Self.uuid(message["id"]) else { return nil }
                self = .closeTab(id)
            default: return nil
            }
        case "fav":
            guard let op = message["op"] else {
                guard let id = Self.uuid(message["id"]) else { return nil }
                self = .openFavorite(id)
                return
            }
            guard let edit = Self.favoriteEdit(op as? String, message) else { return nil }
            self = .favorite(edit)
        case "import":
            guard let transfer = Self.importMessage(message) else { return nil }
            self = .bookmarks(transfer)
        case "export":
            self = .bookmarks(.export)
        case "lib", "bm", "saved", "hist", "web":
            guard let command = LibraryCommand(message) else { return nil }
            self = .library(command)
        case "backup", "restore":
            guard let transfer = BackupTransfer(message) else { return nil }
            self = .backup(transfer)
        case "set", "engine":
            guard let command = SettingsCommand(message) else { return nil }
            self = .settings(command)
        case "filters":
            guard let command = FiltersCommand(message) else { return nil }
            self = .filters(command)
        case "addons", "addon":
            guard let command = AddOnCommand(message) else { return nil }
            self = .addOns(command)
        case "sub":
            guard let transfer = SubtitleTransfer(message) else { return nil }
            self = .subtitles(transfer)
        case "diag":
            guard let command = DiagnosticsCommand(message) else { return nil }
            self = .diagnostics(command)
        case "btn":
            guard let button = (message["b"] as? String).flatMap(Button.init(rawValue:)) else { return nil }
            self = .button(button)
        case "zoom":
            guard let zoom = (message["op"] as? String).flatMap(Zoom.init(rawValue:)) else { return nil }
            self = .zoom(zoom)
        case "site":
            if let action = (message["op"] as? String).flatMap(SiteAction.init(rawValue:)) {
                self = .siteAction(action)
                return
            }
            guard let setting = (message["key"] as? String).flatMap(SiteSetting.init(rawValue:)) else { return nil }
            let value = message["value"]
            if value == nil || value is NSNull {
                guard !setting.isSwitch else { return nil }
                self = .siteSetting(setting, value: nil)
            } else {
                guard let value = value as? String, setting.accepts(value) else { return nil }
                self = .siteSetting(setting, value: value)
            }
        case "pin":
            // Exactly one key per message: a digit, a pattern step (`dir`), `delete: true` or
            // `cancel: true`.
            let digit = message["digit"]
            let step = message["dir"]
            let keys = [digit != nil, step != nil, message["delete"] != nil, message["cancel"] != nil]
                .filter { $0 }.count
            guard keys == 1 else { return nil }
            if digit != nil {
                guard let digit = Self.integer(digit), (0...9).contains(digit) else { return nil }
                self = .pin(.digit(digit))
            } else if step != nil {
                guard let step = step as? String, ["U", "D", "L", "R"].contains(step) else { return nil }
                self = .pin(.step(step))
            } else if Self.isTrue(message["delete"]) {
                self = .pin(.delete)
            } else if Self.isTrue(message["cancel"]) {
                self = .pin(.cancel)
            } else {
                return nil
            }
        case "profile":
            guard let id = message["id"] as? String, (1...Self.maxProfileID).contains(id.count),
                id.unicodeScalars.allSatisfy({ $0.isASCII && CharacterSet.alphanumerics.contains($0) })
            else { return nil }
            self = .profile(id)
        case "prof":
            guard let command = ProfileCommand(message) else { return nil }
            self = .profiles(command)
        case "ctl":
            guard let screen = Self.integer(message["id"]), let index = Self.integer(message["i"]),
                (0..<RemoteScreen.maxControls).contains(index)
            else { return nil }
            self = .control(screen: screen, index: index)
        case "media":
            switch message["op"] as? String {
            case "toggle": self = .media(.toggle)
            case "skip":
                guard let seconds = Self.number(message["by"]) else { return nil }
                self = .media(.skip(Self.clamp(seconds, Self.maxSkip)))
            case "seek":
                guard let seconds = Self.number(message["to"]), seconds >= 0 else { return nil }
                self = .media(.seek(seconds))
            case "play":
                guard let text = message["url"] as? String, let url = SharedLink.url(text) else { return nil }
                self = .media(.play(url))
            default: return nil
            }
        default:
            return nil
        }
    }

    /// Moves and scrolls arrive dozens of times a second; the server adds them up between hops to
    /// the main thread.
    public var isCoalescable: Bool {
        switch self {
        case .move, .scroll: true
        default: false
        }
    }

    /// The one command that `self` and then `next` amount to while both wait for the main thread
    /// (`RemoteServer` adds them up there), or nil when they must arrive as two. Only moves or
    /// scrolls that go the same way on both axes add up: the pointer stops at the screen's edge,
    /// the page at its end, and Scroll at Screen Edges reads each move's direction (`EdgePush`), so
    /// a push past an edge and the move back from it summed to a push that never ended.
    public func merged(with next: RemoteCommand) -> RemoteCommand? {
        func sameWay(_ a: Double, _ b: Double) -> Bool { a == 0 || b == 0 || (a < 0) == (b < 0) }
        switch (self, next) {
        case (.move(let x, let y), .move(let dx, let dy)) where sameWay(x, dx) && sameWay(y, dy):
            return .move(dx: x + dx, dy: y + dy)
        case (.scroll(let x, let y), .scroll(let dx, let dy)) where sameWay(x, dx) && sameWay(y, dy):
            return .scroll(dx: x + dx, dy: y + dy)
        default:
            return nil
        }
    }

    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let double = number.doubleValue
        return double.isFinite ? double : nil
    }

    private static func integer(_ value: Any?) -> Int? {
        guard let number = Self.number(value), number == number.rounded(), abs(number) < 1e9 else { return nil }
        return Int(number)
    }

    /// A JSON `true`, not a number that happens to be 1.
    private static func isTrue(_ value: Any?) -> Bool {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return false }
        return number.boolValue
    }

    private static func clamp(_ value: Double, _ limit: Double) -> Double { max(-limit, min(limit, value)) }

    static func text(_ value: Any?) -> String? {
        guard let text = value as? String, text.count <= maxText else { return nil }
        // Control characters other than tab have no business in a typed line.
        return String(text.unicodeScalars.filter { $0 == "\t" || !CharacterSet.controlCharacters.contains($0) })
    }

    private static func uuid(_ value: Any?) -> UUID? { (value as? String).flatMap(UUID.init(uuidString:)) }

    private static func favoriteEdit(_ op: String?, _ message: [String: Any]) -> FavoriteEdit? {
        if op == "add" { return .addPage }
        guard let id = uuid(message["id"]) else { return nil }
        switch op {
        case "rename": return title(message["title"]).map { .rename(id, title: $0) }
        case "move":
            guard let to = integer(message["to"]), (0...maxPlace).contains(to) else { return nil }
            return .move(id, to: to)
        case "delete": return .delete(id)
        default: return nil
        }
    }

    /// A title: control characters and runs of white space become one space, the ends are
    /// trimmed; empty or past `maxTitle` is refused rather than cut, so the phone hears of it.
    static func title(_ value: Any?) -> String? {
        guard let text = value as? String, text.count <= maxTitle * 4 else { return nil }
        let words = text.unicodeScalars.split {
            CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0)
        }
        let clean = words.map { String(String.UnicodeScalarView($0)) }.joined(separator: " ")
        return clean.isEmpty || clean.count > maxTitle ? nil : clean
    }

    private static func importMessage(_ message: [String: Any]) -> BookmarkTransfer? {
        guard let id = BookmarkUploads.id(message["id"]) else { return nil }
        switch message["op"] as? String {
        case "add": return .add(id: id)
        case "cancel": return .cancel(id: id)
        case nil:
            guard let seq = integer(message["seq"]), seq >= 0, let data = message["data"] as? String else { return nil }
            return .part(BookmarkUploads.Part(id: id, seq: seq, data: data, last: isTrue(message["last"])))
        default: return nil
        }
    }
}

/// This Site's choices the phone can set (docs/remote.md, the Page tab). The values are the
/// protocol's names; the app maps them onto `SitePreferences` and the per-site lists. A choice also
/// takes nil, its Default; a switch is always on or off.
public enum SiteSetting: String, Sendable, CaseIterable {
    case requestAs, dark, pointer, autoplay, popups, javaScript
    case blocking, thirdParty, cookieBanners, trackingParameters
    case minimumFontSize, textSize, boldText, hideStickyBars

    /// The values other than Default. Autoplay and JavaScript have no Default of their own: nil is
    /// Allow and On, as in This Site.
    public var choices: [String] {
        switch self {
        case .requestAs: ["appleTV", "iPhone", "iPad", "desktop"]
        case .dark: ["on", "off", "automatic"]
        case .pointer: ["smartFocus", "pointer", "clicksOnly", "keys"]
        case .autoplay: ["block"]
        case .popups: ["block", "allow"]
        case .javaScript: ["off"]
        // Block, and Block, Allow Video (`ThirdPartyMode`); the site's own allowed hosts stay on the TV.
        case .thirdParty: ["block", "video"]
        case .blocking, .cookieBanners, .trackingParameters: ["on", "off"]
        // CSS pixels (0 being Off) and percent: lists of BrowserCore's `ReadingScale`, which this
        // library does not link. The TV sends them in the state (`RemoteState.Site.Setting.choices`)
        // and PhonePage holds a command's value to them.
        case .minimumFontSize, .textSize: []
        case .boldText, .hideStickyBars: ["on", "off"]
        }
    }

    /// A number whose allowed values the TV owns.
    public var isNumeric: Bool { self == .minimumFontSize || self == .textSize }

    /// Whether `value` is well formed for this setting: one of `choices`, or for a number a few
    /// digits (PhonePage checks it against the list).
    func accepts(_ value: String) -> Bool {
        isNumeric
            ? (value.count <= 4 && value.allSatisfy(\.isASCII) && Int(value).map { $0 >= 0 } == true)
            : choices.contains(value)
    }

    /// A switch with a list of its own: on or off, never Default.
    public var isSwitch: Bool { self == .blocking || self == .cookieBanners || self == .trackingParameters }
}
