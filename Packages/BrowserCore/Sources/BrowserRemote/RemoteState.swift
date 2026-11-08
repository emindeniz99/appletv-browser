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

    public struct Tab: Codable, Sendable, Equatable {
        public var id: String
        public var title: String
        public var url: String
        public var active: Bool
    }

    public struct Favorite: Codable, Sendable, Equatable {
        public var id: String
        public var title: String
        public var url: String
    }

    /// The TV is asking for text. `title` is nil in a private tab.
    public struct Prompt: Codable, Sendable, Equatable {
        public var title: String?
        public var secure: Bool

        public init(title: String?, secure: Bool) {
            self.title = title
            self.secure = secure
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

    public var page: Page?
    public var tabs: [Tab]
    public var favorites: [Favorite]
    public var prompt: Prompt?
    public var media: Media?
    public var site: Site?
    /// The screen's controls, while the pointer is not up (`RemoteScreen`).
    public var screen: RemoteScreen?
    /// This Network's choice on the TV, `home` or `shared` (`PhoneRemoteNetwork`): the panel shows
    /// its dismissed "Not protected" banner again when the TV goes back to Home from Shared.
    public var network: String? = nil

    /// A tab as the browser knows it.
    public struct TabInput: Sendable {
        public var id: UUID
        public var title: String
        public var url: URL?
        public var isPrivate: Bool

        public init(id: UUID, title: String, url: URL?, isPrivate: Bool) {
            self.id = id
            self.title = title
            self.url = url
            self.isPrivate = isPrivate
        }
    }

    /// The state for `tabs`, the one shown being `selected`. `promptTitle` is the open prompt's
    /// label, if a prompt is open; `media` what plays; `site` the Page tab's; `screen` the
    /// controls listed (already filtered by `RemoteScreen.listing`).
    public static func make(
        tabs: [TabInput], selected: UUID?, favorites: [(id: UUID, title: String, url: URL)],
        prompt: (title: String, secure: Bool)?, media: Media?, site: Site? = nil, screen: RemoteScreen? = nil
    ) -> RemoteState {
        let shown = tabs.first { $0.id == selected }
        let shownIsPrivate = shown?.isPrivate ?? false
        let page = shown.flatMap { tab -> Page? in
            guard !tab.isPrivate, let url = tab.url else { return nil }
            return Page(title: tab.title, url: url.absoluteString)
        }
        var media = media
        if shownIsPrivate { media?.title = nil }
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
                Tab(id: $0.id.uuidString, title: $0.title, url: $0.url?.absoluteString ?? "", active: $0.id == selected)
            },
            favorites: favorites.map { Favorite(id: $0.id.uuidString, title: $0.title, url: $0.url.absoluteString) },
            prompt: prompt.map { Prompt(title: shownIsPrivate ? nil : $0.title, secure: $0.secure) },
            media: media, site: site, screen: screen)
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
            || sent.duration != current.duration || sent.native != current.native
        {
            return true
        }
        let guess = sent.time + (sent.playing ? (now - sentAt) * sent.rate : 0)
        return abs(guess - current.time) > tolerance
    }
}
