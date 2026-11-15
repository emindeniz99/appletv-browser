//
//  PlayerChoices.swift
//  BrowserCore
//
//  Remembered player choices (C15): the native player keeps the subtitle language and the audio
//  language the viewer chose last, for the profile, and the speed, for the site (or for every
//  site), and starts the next video with them when it has that language or speed. Each one is a
//  setting (owner, 2026-11-15): Remember Subtitle Language and Remember Audio Language, on by
//  default, and Remember Speed, Per Site by default, All Sites or Off. A private tab applies what
//  was remembered and stores nothing. Clear History forgets them all; Clear Site Data forgets the
//  site's speed. The model is the Subtitle Delay's (docs/engine.md): a choice is written when the
//  player closes, only when the viewer changed it there.
//

import Foundation

/// Settings' Remember Speed.
public enum RememberSpeed: String, CaseIterable, Codable, Sendable {
    /// Each site keeps the last speed chosen on it.
    case perSite
    /// The last speed chosen anywhere applies everywhere.
    case allSites
    /// Every video starts at the page's own speed.
    case off
}

/// What the player learned, for one profile. Stored small: a language is a BCP 47 tag ("en",
/// "pt-BR"), a speed one of `PlaybackSpeed.rates`.
public struct PlayerChoices: Codable, Equatable, Sendable {
    /// The subtitles the viewer chose last.
    public enum Subtitles: Equatable, Sendable {
        case off
        case language(String)
    }

    /// One site's speed.
    public struct SiteSpeed: Codable, Equatable, Sendable {
        public var site: String
        public var rate: Double

        private enum CodingKeys: String, CodingKey {
            case site = "s"
            case rate = "r"
        }
    }

    /// How many sites keep a speed: the oldest goes past it.
    public static let maxSites = 60

    /// "off", or the language of the subtitles chosen last.
    private var subtitleChoice: String?
    public private(set) var audio: String?
    /// The speed for every site (Remember Speed: All Sites).
    public private(set) var speed: Double?
    /// Per Site's speeds, the one chosen most recently first.
    public private(set) var sites: [SiteSpeed]

    private enum CodingKeys: String, CodingKey {
        case subtitleChoice = "t"
        case audio = "a"
        case speed = "r"
        case sites = "p"
    }

    public init() {
        sites = []
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        subtitleChoice = try? c.decodeIfPresent(String.self, forKey: .subtitleChoice)
        audio = try? c.decodeIfPresent(String.self, forKey: .audio)
        speed = (try? c.decodeIfPresent(Double.self, forKey: .speed)).flatMap { $0 }
        sites = ((try? c.decodeIfPresent([SiteSpeed].self, forKey: .sites)) ?? nil) ?? []
    }

    public var isEmpty: Bool { subtitleChoice == nil && audio == nil && speed == nil && sites.isEmpty }

    public var subtitles: Subtitles? {
        guard let subtitleChoice else { return nil }
        return subtitleChoice == "off" ? .off : .language(subtitleChoice)
    }

    // MARK: Writing

    /// The viewer chose `subtitles` in the player.
    public mutating func choose(subtitles: Subtitles) {
        switch subtitles {
        case .off: subtitleChoice = "off"
        case .language(let language):
            guard let tag = Self.tag(language) else { return }
            subtitleChoice = tag
        }
    }

    /// The viewer chose the audio in `language`.
    public mutating func choose(audio language: String) {
        guard let tag = Self.tag(language) else { return }
        audio = tag
    }

    /// The viewer chose `rate` on a page of `site`, under Remember Speed `mode`. Normal speed on
    /// a site forgets the site's speed, so the list holds only sites that differ.
    public mutating func choose(speed rate: Double, site: String?, mode: RememberSpeed) {
        guard PlaybackSpeed.rates.contains(Float(rate)) else { return }
        switch mode {
        case .off:
            return
        case .allSites:
            speed = rate == 1 ? nil : rate
        case .perSite:
            guard let site = site?.lowercased(), !site.isEmpty else { return }
            sites.removeAll { $0.site == site }
            if rate != 1 { sites.insert(SiteSpeed(site: site, rate: rate), at: 0) }
            if sites.count > Self.maxSites { sites.removeLast(sites.count - Self.maxSites) }
        }
    }

    /// Clear Site Data: `site`'s speed goes, its subdomains' too.
    public mutating func forget(site: String) {
        let site = site.lowercased()
        sites.removeAll { $0.site == site || $0.site.hasSuffix("." + site) }
    }

    // MARK: Applying

    /// The speed to start a video on `site` at, under `mode`: the site's own (or a parent
    /// site's), or the All Sites one; nil for none, which keeps the page's speed.
    public func startSpeed(site: String?, mode: RememberSpeed) -> Double? {
        switch mode {
        case .off: return nil
        case .allSites: return speed
        case .perSite:
            guard let site = site?.lowercased(), !site.isEmpty else { return nil }
            return sites.filter { site == $0.site || site.hasSuffix("." + $0.site) }
                .max { $0.site.count < $1.site.count }?.rate
        }
    }

    /// Where the remembered subtitles put a video whose tracks are in `languages` (the tracks'
    /// own tags, "" for none): `.off`, a track's index, or nil to keep the video's own start
    /// (nothing remembered, or no track in that language).
    public static func subtitleStart(remembered: Subtitles?, languages: [String]) -> SubtitleStart? {
        switch remembered {
        case nil: return nil
        case .off: return .off
        case .language(let language):
            return match(language, in: languages).map(SubtitleStart.track)
        }
    }

    public enum SubtitleStart: Equatable, Sendable {
        case off
        case track(Int)
    }

    /// The index of the language in `languages` that `wanted` names: the same tag first
    /// ("pt-BR"), else the same language ("pt" for "pt-BR", "en-US" for "en"). Nil when none.
    public static func match(_ wanted: String, in languages: [String]) -> Int? {
        guard let wanted = tag(wanted) else { return nil }
        let tags = languages.map { tag($0) }
        if let exact = tags.firstIndex(where: { $0 == wanted }) { return exact }
        let base = primary(wanted)
        return tags.firstIndex { $0.map(primary) == base }
    }

    /// The speed a remembered `rate` starts at, when the player offers it.
    public static func offered(_ rate: Double?) -> Float? {
        guard let rate, PlaybackSpeed.rates.contains(Float(rate)) else { return nil }
        return Float(rate)
    }

    /// A language tag as stored: lowercased language, "-" as separator, region kept
    /// ("en_US" and "EN-us" are "en-us"); nil for no language ("", "und", "zxx").
    static func tag(_ language: String) -> String? {
        let tag = language.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "_", with: "-").lowercased()
        guard !tag.isEmpty, !["und", "zxx", "mul", "mis"].contains(primary(tag)) else { return nil }
        return tag
    }

    private static func primary(_ tag: String) -> String {
        String(tag.split(separator: "-").first ?? "")
    }
}
