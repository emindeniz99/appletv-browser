//
//  PageOffers.swift
//  BrowserCore
//
//  What the page on screen offers right now, as rows at the top of the page menu above Zoom:
//  the site's own Skip Intro, Skip Recap, Skip Ad or Next Episode control (C23), Open in YouTube
//  on a YouTube video, Open in Infuse for a video the player can open (C21), a redirect the
//  browser stopped (C55), and Allow This Website over a page a block list stopped (C25). They come
//  and go with the page; the menu's own eleven rows keep their places under them.
//

import Foundation

/// One row the page offers in the page menu.
public enum PageOffer: Hashable, Sendable {
    /// Clicks the site's own control of this kind.
    case pageControl(PageControl.Kind)
    /// Opens the YouTube app at the page's video (`YouTubeLink`).
    case openInYouTube
    /// Opens the page's video in Infuse (`InfuseLink`).
    case openInInfuse
    /// Opens the redirect the browser stopped, once.
    case allowRedirect
    /// Sets the site's Automatic Redirects to Allow and opens the stopped redirect.
    case alwaysAllowRedirects
    /// Turns blocking off for the site of the page a block list stopped and loads it (C25).
    case allowBlockedSite

    /// A stable name for UI tests and the phone's screen list (`page.offer.<name>`).
    public var identifier: String {
        switch self {
        case .pageControl(let kind): "offer.\(kind.rawValue)"
        case .openInYouTube: "offer.openInYouTube"
        case .openInInfuse: "offer.openInInfuse"
        case .allowRedirect: "offer.allowRedirect"
        case .alwaysAllowRedirects: "offer.alwaysAllowRedirects"
        case .allowBlockedSite: "offer.allowBlockedSite"
        }
    }

    /// The order the rows are listed in: what is gone in seconds first (a Skip Intro shows for a
    /// few seconds), then the redirect and the blocked page, then the other apps.
    public static func ordered(_ offers: [PageOffer]) -> [PageOffer] {
        func rank(_ offer: PageOffer) -> Int {
            switch offer {
            case .pageControl(let kind): PageControl.Kind.allCases.firstIndex(of: kind) ?? 0
            case .allowRedirect: 10
            case .alwaysAllowRedirects: 11
            case .allowBlockedSite: 12
            case .openInYouTube: 20
            case .openInInfuse: 21
            }
        }
        var seen = Set<PageOffer>()
        return offers.filter { seen.insert($0).inserted }.sorted { rank($0) < rank($1) }
    }
}

/// A site's own player control the page menu can press for the viewer: Skip Intro, Skip Recap,
/// Skip Ad or Next Episode, found by its name in English or Turkish among what smart focus can
/// reach (`PageFunctions.linkTargets`: drawn, on screen, not covered, not disabled).
public struct PageControl: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case skipIntro, skipRecap, skipAd, nextEpisode
    }

    public var kind: Kind
    /// Where to click it: its middle, in page coordinates (CSS pixels from the page's top left).
    public var point: CGPoint

    public init(kind: Kind, point: CGPoint) {
        self.kind = kind
        self.point = point
    }

    /// The longest name taken: a control's label is a few words; a paragraph that happens to
    /// begin with "Next episode" is not one.
    public static let maxNameLength = 40

    /// The phrases, folded (`fold`), each kind's in English and Turkish. Bare "Skip" or "Atla" is
    /// left out: it names no kind, and an ad's own "Skip" is the commonest fake.
    static let phrases: [(Kind, [String])] = [
        (
            .skipIntro,
            [
                "skip intro", "skip the intro", "skip opening", "skip credits intro", "introyu atla", "intro atla",
                "girisi atla", "jenerigi atla", "acilisi atla",
            ]
        ),
        (.skipRecap, ["skip recap", "skip the recap", "skip summary", "ozeti atla", "ozet atla", "tekrari atla"]),
        (
            .skipAd,
            ["skip ad", "skip ads", "skip advert", "reklami atla", "reklam atla", "reklamlari atla", "reklami gec"]
        ),
        (
            .nextEpisode,
            [
                "next episode", "play next episode", "watch next episode", "sonraki bolum", "sonraki bolume gec",
                "siradaki bolum", "sonraki bolumu izle",
            ]
        ),
    ]

    /// The kind a control's name (its `aria-label`, text or title, `PageFunctions.linkName`)
    /// means, or nil. The name must be the phrase, followed at most by a countdown ("Skip Ad in
    /// 5", "Next episode 10s", "Sonraki bölüm 5 sn"), so a heading or a sentence that only
    /// mentions it is not pressed.
    public static func kind(named name: String) -> Kind? {
        guard name.count <= maxNameLength else { return nil }
        let folded = fold(name)
        for (kind, list) in phrases {
            for phrase in list where folded == phrase || folded.hasPrefix(phrase + " ") {
                if isCountdown(String(folded.dropFirst(phrase.count))) { return kind }
            }
        }
        return nil
    }

    /// Whether the control's frame may be pressed: the page's own frames and frames of the
    /// page's site. A frame from another site is where an ad's creative runs, with its own
    /// "Skip" that opens the ad.
    public static func accepts(frameHost: String?, pageHost: String?) -> Bool {
        guard let frameHost else { return true }
        guard let pageHost else { return false }
        return MediaRequest.site(of: frameHost) == MediaRequest.site(of: pageHost)
    }

    /// Whether a control that is a link may be pressed: a link that leaves the page's site is an
    /// ad's click-through dressed as a player control.
    public static func accepts(link: URL?, pageHost: String?) -> Bool {
        guard let link, let scheme = link.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = link.host(percentEncoded: false)
        else { return true }
        guard let pageHost else { return false }
        return MediaRequest.site(of: host) == MediaRequest.site(of: pageHost)
    }

    /// Lowercased, without accents, with the Turkish dotted and dotless i read as i and every
    /// run of other characters as one space.
    static func fold(_ text: String) -> String {
        let mapped = text.replacingOccurrences(of: "İ", with: "i").replacingOccurrences(of: "I", with: "i")
            .replacingOccurrences(of: "ı", with: "i").replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
        let plain = mapped.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        var out = ""
        var space = false
        for scalar in plain.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                if space, !out.isEmpty { out.append(" ") }
                out.unicodeScalars.append(scalar)
                space = false
            } else {
                space = true
            }
        }
        return out
    }

    /// Empty, or a countdown: "in 5", "5", "5s", "5 sec", "5 seconds", "5 sn", "5 saniye".
    private static func isCountdown(_ rest: String) -> Bool {
        let words = rest.split(separator: " ").map(String.init)
        guard !words.isEmpty else { return true }
        var index = 0
        if words[index] == "in" { index += 1 }
        guard index < words.count else { return false }
        var number = words[index]
        for unit in ["seconds", "second", "sec", "s", "sn", "saniye"] where number.hasSuffix(unit) {
            number.removeLast(unit.count)
            break
        }
        guard !number.isEmpty, number.allSatisfy(\.isNumber) else { return false }
        index += 1
        if index < words.count, ["s", "sec", "secs", "seconds", "sn", "saniye", "saniyede"].contains(words[index]) {
            index += 1
        }
        return index == words.count
    }
}

/// One frame's answer to the page control scan (`PageScripts.pageControls`): the controls whose
/// names may be one of `PageControl.Kind` (the script's loose first pass; `PageControl.kind(named:)`
/// decides), with their middles in that frame's viewport, and the frames from other origins in it.
public struct PageControlScan: Equatable, Sendable {
    public struct Found: Equatable, Sendable {
        public var name: String
        /// The control's middle, in the answering frame's viewport CSS pixels.
        public var point: CGPoint
        /// Where it goes, for a link.
        public var link: URL?
    }

    public var viewportWidth: Double
    public var scroll: CGPoint
    public var found: [Found]
    public var frames: [LinkTargets.Frame]

    /// Parses `{vw, sx, sy, items: [{n, x, y, h}], frames: [{path, l, t, w, h}]}`; nil for anything
    /// else, a `wrongFrame` answer included.
    public init?(json: String?) {
        guard let data = json?.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let width = Self.number(object["vw"]), width > 0, let items = object["items"] as? [[String: Any]]
        else { return nil }
        viewportWidth = width
        scroll = CGPoint(x: Self.number(object["sx"]) ?? 0, y: Self.number(object["sy"]) ?? 0)
        found = items.compactMap { raw in
            guard let name = raw["n"] as? String, let x = Self.number(raw["x"]), let y = Self.number(raw["y"]) else {
                return nil
            }
            let link = (raw["h"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
            return Found(name: name, point: CGPoint(x: x, y: y), link: link)
        }
        frames = (object["frames"] as? [[String: Any]] ?? []).compactMap { raw in
            guard let path = raw["path"] as? String, FrameClickTarget.isPath(path),
                let left = Self.number(raw["l"]), let top = Self.number(raw["t"]),
                let width = Self.number(raw["w"]), let height = Self.number(raw["h"]), width > 0, height > 0
            else { return nil }
            return LinkTargets.Frame(path: path, box: CGRect(x: left, y: top, width: width, height: height))
        }
    }

    /// The controls this answer holds that the page menu may press, in page coordinates of the
    /// main frame: `box` is the answering frame's content box in the main viewport (nil for the
    /// main frame), `mainScroll` the main frame's scroll position. Each kind once, the first.
    public func controls(pageHost: String?, box: CGRect? = nil, mainScroll: CGPoint) -> [PageControl] {
        var kinds = Set<PageControl.Kind>()
        return found.compactMap { item in
            guard let kind = PageControl.kind(named: item.name),
                PageControl.accepts(link: item.link, pageHost: pageHost),
                kinds.insert(kind).inserted
            else { return nil }
            var point = item.point
            if let box {
                let scale = viewportWidth > 0 && box.width > 0 ? box.width / viewportWidth : 1
                point = CGPoint(x: box.minX + point.x * scale, y: box.minY + point.y * scale)
            }
            return PageControl(kind: kind, point: CGPoint(x: point.x + mainScroll.x, y: point.y + mainScroll.y))
        }
    }

    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, number.doubleValue.isFinite else { return nil }
        return number.doubleValue
    }
}
