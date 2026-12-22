//
//  PageOffers.swift
//  BrowserCore
//
//  What the page on screen offers right now, as rows at the top of the page menu above Zoom:
//  the site's own Skip Intro, Skip Recap, Skip Ad or Next Episode control (C23), a redirect the
//  browser stopped (C55), Allow This Website over a page a block list stopped (C25), and the
//  site's feed in Reader (C49). Each acts on the page itself. They come and go with the page; the menu's own twelve rows keep their places
//  under them. Opening the page in another app (Infuse, YouTube) is Share's Open In group
//  (`ShareMenu`), not an offer.
//

import Foundation

/// One row the page offers in the page menu.
public enum PageOffer: Hashable, Sendable {
    /// Takes back the last Skip Sponsored Segments skip in the page's player (`PageSponsorSkipper`).
    case undoSkip
    /// Clicks the site's own control of this kind.
    case pageControl(PageControl.Kind)
    /// Opens the redirect the browser stopped, once.
    case allowRedirect
    /// Sets the site's Automatic Redirects to Allow and opens the stopped redirect.
    case alwaysAllowRedirects
    /// Turns blocking off for the site of the page a block list stopped and loads it (C25).
    case allowBlockedSite
    /// Video Streams: the streams the page loaded, to pick the film over an ad (`StreamChooser`).
    case chooseStream
    /// Latest from This Site: the feed the page advertises, its items in Reader (`FeedDiscovery`).
    case showFeed

    /// A stable name for UI tests and the phone's screen list (`page.offer.<name>`).
    public var identifier: String {
        switch self {
        case .undoSkip: "offer.undoSkip"
        case .pageControl(let kind): "offer.\(kind.rawValue)"
        case .allowRedirect: "offer.allowRedirect"
        case .alwaysAllowRedirects: "offer.alwaysAllowRedirects"
        case .allowBlockedSite: "offer.allowBlockedSite"
        case .chooseStream: "offer.chooseStream"
        case .showFeed: "offer.showFeed"
        }
    }

    /// Where the row is listed: what is gone in seconds first (a Skip Intro shows for a few
    /// seconds), then the redirect and the blocked page. A new offer takes a rank of its own here;
    /// ranks leave gaps so one fits between two others.
    var rank: Int {
        switch self {
        case .undoSkip: -1
        case .pageControl(let kind): PageControl.Kind.allCases.firstIndex(of: kind) ?? 0
        case .allowRedirect: 10
        case .alwaysAllowRedirects: 11
        case .allowBlockedSite: 12
        // Stays while the page does, after the site's own buttons, before the redirect rows.
        case .chooseStream: 8
        // Stays while the page does and is the least pressing: last.
        case .showFeed: 20
        }
    }

    /// The rows in the order they are listed (`rank`), each once.
    public static func ordered(_ offers: [PageOffer]) -> [PageOffer] {
        var seen = Set<PageOffer>()
        return offers.filter { seen.insert($0).inserted }.sorted { $0.rank < $1.rank }
    }
}

/// A site's own player control the page menu can press for the viewer: Skip Intro, Skip Recap,
/// Skip Ad or Next Episode, found by its name in any language of `PageWords` among what smart
/// focus can reach (`PageFunctions.linkTargets`: drawn, on screen, not covered, not disabled).
public struct PageControl: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case skipIntro, skipRecap, skipAd, nextEpisode

        /// The kind's names in `PageWords`.
        var names: KeyPath<PageWords, [String]> {
            switch self {
            case .skipIntro: \.skipIntro
            case .skipRecap: \.skipRecap
            case .skipAd: \.skipAd
            case .nextEpisode: \.nextEpisode
            }
        }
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

    /// The phrases, folded (`PageWords.fold`), each kind's in every language at once: a site's
    /// language is not the app's. Bare "Skip" or "Atla" is in no list: it names no kind, and an
    /// ad's own "Skip" is the commonest fake.
    static let phrases: [(Kind, [String])] = Kind.allCases.map { kind in
        (kind, PageWords.union(kind.names).map(PageWords.fold))
    }

    /// A word before a countdown's number ("in 5") and the units after it ("5 s", "5 Sek."),
    /// folded, every language's; the longest unit first, so "seconds" is not read as "s".
    static let countdownBefore = Set(PageWords.union(\.countdownBefore).map(PageWords.fold))
    static let seconds = PageWords.union(\.seconds).map(PageWords.fold).sorted { $0.count > $1.count }

    /// The kind a control's name (its `aria-label`, text or title, `PageFunctions.linkName`)
    /// means, or nil. The name must be the phrase, followed at most by a countdown ("Skip Ad in
    /// 5", "Next episode 10s", "Sonraki bölüm 5 sn"), so a heading or a sentence that only
    /// mentions it is not pressed.
    public static func kind(named name: String) -> Kind? {
        guard name.count <= maxNameLength else { return nil }
        let folded = PageWords.fold(name)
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

    /// Which of a frame's controls the page menu may press.
    public enum FrameAccess: Equatable, Sendable {
        /// None: another site's frame that holds no film.
        case none
        /// Every kind: the page's own frames and frames of its site.
        case all
        /// Another site's frame that holds the page's player (`PageControlScan.holdsPlayer`): a
        /// film site embeds its player from another site, and its Skip Intro and Next Episode
        /// live there (C23, 2026-12-18). Not Skip Ad, which an ad's creative also draws over its
        /// own video, and a link only to the page's site or the frame's.
        case player
    }

    /// `accepts(frameHost:pageHost:)`, and another site's frame that holds a player and is at
    /// least `minimumPlayerFrame` on the page (`frameSize`, CSS pixels of the main frame): an
    /// ad's creative fills its own small frame with its video too (300 by 250, 728 by 90).
    public static func access(
        frameHost: String?, pageHost: String?, holdsPlayer: Bool, frameSize: CGSize
    ) -> FrameAccess {
        if accepts(frameHost: frameHost, pageHost: pageHost) { return .all }
        guard holdsPlayer, pageHost != nil, frameSize.width >= minimumPlayerFrame.width,
            frameSize.height >= minimumPlayerFrame.height
        else { return .none }
        return .player
    }

    /// The smallest player frame from another site whose controls are taken.
    public static let minimumPlayerFrame = CGSize(width: 400, height: 225)

    /// The kinds a player frame from another site may offer.
    public static let playerFrameKinds: Set<Kind> = [.skipIntro, .skipRecap, .nextEpisode]

    /// Whether a control that is a link may be pressed: a link that leaves the page's site is an
    /// ad's click-through dressed as a player control.
    public static func accepts(link: URL?, pageHost: String?) -> Bool {
        guard let link, let scheme = link.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = link.host(percentEncoded: false)
        else { return true }
        guard let pageHost else { return false }
        return MediaRequest.site(of: host) == MediaRequest.site(of: pageHost)
    }

    /// `function(name) -> bool`: whether a control's name may be one of the kinds, the page
    /// control scan's first pass in the page (`PageScripts.pageControls`): its folded name is one
    /// of `phrases` or starts with one and a space. `kind(named:)` decides, the countdown included.
    public static let nameFilter = """
        (function() {
          var fold = \(PageWords.foldScript), phrases = \(PageWords.jsonArray(phrases.flatMap(\.1)));
          return function(name) {
            var f = fold(name);
            for (var i = 0; i < phrases.length; i++) {
              if (f === phrases[i] || f.indexOf(phrases[i] + ' ') === 0) { return true; }
            }
            return false;
          };
        })()
        """

    /// Empty, or a countdown: "in 5", "5", "5s", "5 sec", "5 seconds", "5 sn", "5 Sek.", "5秒",
    /// with any language's word and units (`PageWords.countdownBefore`, `PageWords.seconds`).
    private static func isCountdown(_ rest: String) -> Bool {
        let words = rest.split(separator: " ").map(String.init)
        guard !words.isEmpty else { return true }
        var index = 0
        if countdownBefore.contains(words[index]) { index += 1 }
        guard index < words.count else { return false }
        var number = words[index]
        for unit in seconds where number.hasSuffix(unit) {
            number.removeLast(unit.count)
            break
        }
        guard !number.isEmpty, number.allSatisfy(\.isNumber) else { return false }
        index += 1
        if index < words.count, seconds.contains(words[index]) { index += 1 }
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
    /// The viewport's height in CSS pixels; 0 when the answer gave none.
    public var viewportHeight: Double
    public var scroll: CGPoint
    public var found: [Found]
    public var frames: [LinkTargets.Frame]
    /// The frame holds a film's player: a video with a source, at least `playerShare` of the
    /// frame's viewport, that no ad name marks (`PageFunctions.looksLikeAdVideo`).
    public var holdsPlayer: Bool

    /// How much of a frame's viewport its video covers for the frame to count as a player's.
    public static let playerShare = 0.4

    /// Parses `{vw, vh, sx, sy, player, items: [{n, x, y, h}], frames: [{path, l, t, w, h}]}`; nil for
    /// anything else, a `wrongFrame` answer included.
    public init?(json: String?) {
        guard let data = json?.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let width = Self.number(object["vw"]), width > 0, let items = object["items"] as? [[String: Any]]
        else { return nil }
        viewportWidth = width
        viewportHeight = Self.number(object["vh"]) ?? 0
        holdsPlayer = object["player"] as? Bool ?? false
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

    /// Whether `control` (in page coordinates) lies in this main frame's viewport. A frame checks
    /// only its own viewport, and a frame partly below the main viewport reports a control a
    /// click there cannot reach (2026-12-18). With no height known, every control is in.
    public func shows(_ control: PageControl) -> Bool {
        guard viewportHeight > 0 else { return true }
        let x = control.point.x - scroll.x
        let y = control.point.y - scroll.y
        return x >= 0 && y >= 0 && x <= viewportWidth && y <= viewportHeight
    }

    /// The controls this answer holds that the page menu may press, in page coordinates of the
    /// main frame: `box` is the answering frame's content box in the main viewport (nil for the
    /// main frame), `mainScroll` the main frame's scroll position. Each kind once, the first.
    /// `playerFrameHost` names another site's player frame (`PageControl.FrameAccess.player`):
    /// only `PageControl.playerFrameKinds` count, and a link may go to that frame's site too.
    public func controls(
        pageHost: String?, box: CGRect? = nil, mainScroll: CGPoint, playerFrameHost: String? = nil
    ) -> [PageControl] {
        var kinds = Set<PageControl.Kind>()
        return found.compactMap { item in
            guard let kind = PageControl.kind(named: item.name),
                playerFrameHost == nil || PageControl.playerFrameKinds.contains(kind),
                PageControl.accepts(link: item.link, pageHost: pageHost)
                    || playerFrameHost.map({ PageControl.accepts(link: item.link, pageHost: $0) }) == true,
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
