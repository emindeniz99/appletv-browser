//
//  RemoteState.swift
//  BrowserRemote
//
//  What the TV tells the phone. It is built here from plain descriptions of the tabs, so the
//  privacy rule lives in one tested place: a private tab is never in it (not its title, address
//  or existence in the list), nothing about the page on screen is in it while that page is a
//  private tab's, and a prompt is announced with its label at most, never with what it holds.
//  Over a private tab the Page tab gets no site name, and no value for a choice it cannot change.
//
//  Profiles (docs/design/profiles.md, Paired phones, option A): the phone sees the active profile
//  and the ones it can switch to by name and picture, never whether one has a PIN; it learns that
//  only when the TV shows the PIN pad, and then only how many digits are typed. While a profile
//  is locked (the picker over its pages, waiting for its PIN) nothing of its pages is in it.
//

import Foundation

public struct RemoteState: Codable, Sendable, Equatable {
    public struct Page: Codable, Sendable, Equatable {
        public var title: String
        public var url: String

        public init(title: String, url: String) {
            self.title = title
            self.url = url
        }
    }

    /// A tab, with the tile the TV draws for its site without an icon, as for a favourite: absent
    /// (no `color`) for a tab on the start page, which the TV draws as a house.
    public struct Tab: Codable, Sendable, Equatable {
        public var id: String
        public var title: String
        public var url: String
        public var active: Bool
        public var letter: String?
        public var color: String?
        public var darkInk: Bool
    }

    /// A favourite as the TV's start page shows it: the tile's title, and the tile the TV draws
    /// without an icon (`SiteMonogram.phoneTile`): its letter (absent for the globe), its colour as
    /// `#RRGGBB` and whether the letter is black.
    public struct Favorite: Codable, Sendable, Equatable {
        public var id: String
        public var title: String
        public var url: String
        public var letter: String?
        public var color: String
        public var darkInk: Bool

        public init(id: UUID, title: String, url: URL, letter: String?, color: String, darkInk: Bool) {
            self.id = id.uuidString
            self.title = title
            self.url = url.absoluteString
            self.letter = letter
            self.color = color
            self.darkInk = darkInk
        }
    }

    /// The TV is asking for text. `title` is nil in a private tab, and for the search screen.
    public struct Prompt: Codable, Sendable, Equatable {
        public var title: String?
        public var secure: Bool
        /// The TV's search screen, not a page's field (C61); nil for a page's field.
        public var search: Bool?

        public init(title: String?, secure: Bool, search: Bool? = nil) {
            self.title = title
            self.secure = secure
            self.search = search
        }
    }

    public struct Media: Codable, Sendable, Equatable {
        /// Nil in a private tab.
        public var title: String?
        public var playing: Bool
        /// Seconds when the state was made; the phone moves it on at `rate` while playing.
        public var time: Double
        /// Nil for a live stream.
        public var duration: Double?
        public var rate: Double
        /// The native player, or the page's own video.
        public var native: Bool
        /// The subtitle file from the phone the native player has (`SubtitleTransfer`); nil
        /// without one.
        public var subtitle: Subtitle? = nil

        /// A subtitle file from the phone in the native player: its name (nil in a private tab:
        /// a film's file names the film), how many cues it has, whether it shows, and the
        /// player's Subtitle Delay in seconds.
        public struct Subtitle: Codable, Sendable, Equatable {
            public var name: String?
            public var cues: Int
            public var on: Bool
            public var delay: Double

            public init(name: String?, cues: Int, on: Bool, delay: Double) {
                self.name = name
                self.cues = cues
                self.on = on
                self.delay = delay
            }
        }

        public init(title: String?, playing: Bool, time: Double, duration: Double?, rate: Double, native: Bool) {
            self.title = title
            self.playing = playing
            self.time = time
            self.duration = duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            self.rate = rate.isFinite ? rate : 1
            self.native = native
        }
    }

    /// The page on screen as the phone's Page tab shows it: its zoom, and This Site's choices
    /// for its site (docs/remote.md). Nil without a page (the start page).
    public struct Site: Codable, Sendable, Equatable {
        public struct Setting: Codable, Sendable, Equatable {
            /// A `SiteSetting`'s name.
            public var key: String
            /// The site's own choice (`SiteSetting.choices`); nil is Default.
            public var value: String?
            /// What Default means here ("on", "iPad", …), for the label; nil when it says nothing.
            public var fallback: String?
            /// False where This Site dims it.
            public var enabled: Bool
            /// The values the TV offers for a number (Minimum Font Size, Text Size), so the
            /// panel holds no list of its own; nil for the settings whose values the panel knows.
            public var choices: [String]?

            public init(key: String, value: String?, fallback: String? = nil, enabled: Bool, choices: [String]? = nil) {
                self.choices = choices
                self.key = key
                self.value = value
                self.fallback = fallback
                self.enabled = enabled
            }
        }

        /// The site ("example.com"); nil in a private tab, or for a page without one.
        public var name: String?
        public var isPrivate: Bool
        /// The page's zoom, 1 being 100%.
        public var zoom: Double
        /// Empty for a page without a site.
        public var settings: [Setting]
        /// This Site's buttons (`RemoteCommand.SiteAction` names) and whether each is enabled.
        public var actions: [String: Bool]

        public init(name: String?, isPrivate: Bool, zoom: Double, settings: [Setting], actions: [String: Bool]) {
            self.name = name
            self.isPrivate = isPrivate
            self.zoom = zoom
            self.settings = settings
            self.actions = actions
        }
    }

    /// A profile as the phone sees it: its name and picture. There is deliberately no field saying
    /// whether it has a PIN (`ProfilesRemoteTests` holds the keys to this list).
    public struct Profile: Codable, Sendable, Equatable {
        public var id: String
        public var name: String
        /// An SF Symbols name (the panel draws its own icon for it); nil for Guest.
        public var symbol: String?
        /// `#rrggbb`; nil for Guest.
        public var color: String?
        /// True for Guest (private browsing, no picture of its own); absent otherwise.
        public var guest: Bool?

        public init(id: String, name: String, symbol: String, color: String) {
            self.id = id
            self.name = name
            self.symbol = symbol
            self.color = color
        }

        /// Guest, named in the TV's language.
        public static func guest(id: String, name: String) -> Profile {
            var guest = Profile(id: id, name: name, symbol: "", color: "")
            guest.symbol = nil
            guest.color = nil
            guest.guest = true
            return guest
        }
    }

    /// The PIN pad on the TV: whose PIN it asks for and how many digits are typed, never the
    /// digits themselves.
    public struct PinPad: Codable, Sendable, Equatable {
        /// The profile's PIN, a new PIN, or the new PIN again (`PinPadModel.Step`).
        public enum Step: String, Codable, Sendable {
            case current, new, confirm
        }

        /// The line under the dots: a wrong PIN, two new PINs that differed, or the wait after
        /// too many wrong ones (the phone gets no countdown; the line goes when the wait ends).
        public enum Message: String, Codable, Sendable {
            case wrong, mismatch, wait
        }

        public var profile: String
        /// Digits or pattern steps entered, never which.
        public var digits: Int
        public var step: Step
        public var msg: Message?
        /// `pattern` for a direction pattern, whose pad has arrows; absent for a PIN.
        public var kind: String?
        /// A pattern's length, the dots to draw (4 to 6); absent for a PIN, which has 4.
        public var of: Int?

        public init(
            profile: String, digits: Int, step: Step, msg: Message? = nil, pattern length: Int? = nil
        ) {
            self.profile = profile
            self.digits = digits
            self.step = step
            self.msg = msg
            self.kind = length == nil ? nil : "pattern"
            self.of = length
        }
    }

    public var page: Page?
    public var tabs: [Tab]
    public var favorites: [Favorite]
    public var prompt: Prompt?
    public var media: Media?
    public var site: Site?
    /// The screen's controls, while the pointer is not up (`RemoteScreen`).
    public var screen: RemoteScreen?
    /// The active profile.
    public var profile: Profile?
    /// The profiles the phone can switch to, Guest last.
    public var profiles: [Profile]
    /// The PIN pad, while the TV shows one.
    public var pin: PinPad?
    /// This Network's choice on the TV, `home` or `shared` (`PhoneRemoteNetwork`): the panel shows
    /// its dismissed "Not protected" banner again when the TV goes back to Home from Shared.
    public var network: String? = nil
    /// This phone's session waits for the active profile's PIN (`SessionLocks`); absent otherwise.
    public var phoneLocked: Bool? = nil
    /// When the Library's lists last changed on the TV (`LibraryRevisions`); absent in Guest and
    /// while the profile is locked.
    public var library: LibraryRevisions? = nil
    /// When the description of the settings last changed on the TV (a value, what is dimmed, the
    /// engines, the profile), so an open Settings page asks again; absent while the profile is
    /// locked. Says nothing about the values.
    public var settings: Int? = nil
    /// When My Filters or the lists added by address last changed on the TV (the rules, a switch,
    /// a conversion that ended, a list fetched), so an open My Filters page asks again; absent
    /// while the profile is locked.
    public var filters: Int? = nil

    /// A tab as the browser knows it, and the tile the TV draws for its site
    /// (`SiteMonogram.phoneTile`): its letter (nil for the globe), its colour as `#RRGGBB` (nil on
    /// the start page) and whether the letter is black.
    public struct TabInput: Sendable {
        public var id: UUID
        public var title: String
        public var url: URL?
        public var isPrivate: Bool
        public var letter: String?
        public var color: String?
        public var darkInk: Bool

        public init(
            id: UUID, title: String, url: URL?, isPrivate: Bool, letter: String?, color: String?, darkInk: Bool
        ) {
            self.id = id
            self.title = title
            self.url = url
            self.isPrivate = isPrivate
            self.letter = letter
            self.color = color
            self.darkInk = darkInk
        }
    }

    /// The state for `tabs`, the one shown being `selected`. `prompt` is the open prompt, if any
    /// (its label goes only with a normal tab on screen); `media` what plays; `site` the Page tab's; `screen` the
    /// controls listed (already filtered by `RemoteScreen.listing`). `profile` is the active
    /// profile, `profiles` the ones to switch to, `pin` the PIN pad on screen. While `locked` (the
    /// active profile waits for its PIN) nothing of its pages, tabs or favourites goes out.
    public static func make(
        tabs: [TabInput], selected: UUID?, favorites: [Favorite],
        prompt: Prompt?, media: Media?, site: Site? = nil, screen: RemoteScreen? = nil,
        profile: Profile? = nil, profiles: [Profile] = [], pin: PinPad? = nil, locked: Bool = false
    ) -> RemoteState {
        if locked {
            return RemoteState(
                page: nil, tabs: [], favorites: [], prompt: nil, media: nil, site: nil, screen: screen,
                profile: profile, profiles: profiles, pin: pin)
        }
        let shown = tabs.first { $0.id == selected }
        let shownIsPrivate = shown?.isPrivate ?? false
        let page = shown.flatMap { tab -> Page? in
            guard !tab.isPrivate, let url = tab.url else { return nil }
            return Page(title: tab.title, url: url.absoluteString)
        }
        var media = media
        if shownIsPrivate {
            media?.title = nil
            media?.subtitle?.name = nil
        }
        var site = site
        if var shown = site, shownIsPrivate || shown.isPrivate {
            shown.isPrivate = true
            shown.name = nil
            // What a dimmed choice holds would say something about the site.
            shown.settings = shown.settings.map {
                $0.enabled ? $0 : Site.Setting(key: $0.key, value: nil, fallback: nil, enabled: false)
            }
            site = shown
        }
        return RemoteState(
            page: page,
            tabs: tabs.filter { !$0.isPrivate }.map {
                Tab(
                    id: $0.id.uuidString, title: $0.title, url: $0.url?.absoluteString ?? "", active: $0.id == selected,
                    letter: $0.letter, color: $0.color, darkInk: $0.darkInk)
            },
            favorites: favorites,
            prompt: prompt.map { Prompt(title: shownIsPrivate ? nil : $0.title, secure: $0.secure, search: $0.search) },
            media: media, site: site, screen: screen, profile: profile, profiles: profiles, pin: pin)
    }

    /// The message the server sends: `{"t":"state", ...}`.
    public var message: [String: any Sendable] {
        let data = (try? JSONEncoder().encode(self)) ?? Data("{}".utf8)
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        var message: [String: any Sendable] = ["t": "state"]
        for (key, value) in object { message[key] = Self.sendable(value) }
        return message
    }

    private static func sendable(_ value: Any) -> any Sendable {
        switch value {
        case let value as String: return value
        case let value as NSNumber: return value
        case let value as [Any]: return value.map(sendable)
        case let value as [String: Any]: return value.mapValues(sendable)
        default: return NSNull()
        }
    }
}

/// When the phone needs a new playhead. It moves the time on by itself between messages, so the
/// TV sends one only when that guess would be off: a pause, a seek, a new rate or video.
public enum MediaClock {
    /// How far the guess may drift before the TV corrects it.
    public static let tolerance = 1.0

    public static func needsUpdate(sent: RemoteState.Media?, sentAt: Double, current: RemoteState.Media?, now: Double)
        -> Bool
    {
        guard let sent, let current else { return (sent == nil) != (current == nil) }
        if sent.playing != current.playing || sent.rate != current.rate || sent.title != current.title
            || sent.duration != current.duration || sent.native != current.native || sent.subtitle != current.subtitle
        {
            return true
        }
        let guess = sent.time + (sent.playing ? (now - sentAt) * sent.rate : 0)
        return abs(guess - current.time) > tolerance
    }
}
