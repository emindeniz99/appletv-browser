//
//  PageVideo.swift
//  BrowserCore
//
//  A `<video>` on a web page, as the page script reports it, and the rules for moving its
//  playback into the native player and back. WebKit's own video full screen fails on tvOS, so
//  the browser plays the video's source in AVPlayer and hands the position back afterwards.
//

import Foundation

/// What the page script reads from one `<video>` element.
public struct PageVideo: Decodable, Equatable, Sendable {
    /// The element's id in the page script's registry, used to find it again for the handback.
    public var id: String
    /// `currentSrc`, or `src` when the element has not picked a source yet.
    public var src: String
    /// The `src` of each `<source>` child, in document order.
    public var sources: [String]
    /// `currentTime` in seconds.
    public var time: Double
    /// `duration` in seconds, or the length the native player found where the element has none
    /// (`lengths`); nil while unknown or for a live stream.
    public var duration: Double?
    public var paused: Bool
    /// `playbackRate`, 1 when the page did not say.
    public var rate: Double
    /// The page's title, shown in the player's info panel.
    public var title: String
    /// The element's text tracks: `<track>` children and tracks the page added from script.
    public var tracks: [PageTextTrack]
    /// The `preload` attribute as the element reports it: "none", "metadata", "auto" or "".
    public var preload: String
    /// The page's own captions button shows captions as on (`pageCaptionsSelector`): a player
    /// that hides the video's text tracks and draws the cues itself.
    public var pageCaptionsOn: Bool
    /// The page set up Encrypted Media Extensions for the video (`mediaKeys`, WebKit's older
    /// `webkitKeys`, or an `encrypted` or `webkitneedkey` event seen on it): FairPlay content
    /// whose keys come from the page's own key server, which only WebKit's player can ask.
    public var isEncrypted: Bool
    /// Subtitle files the script of the video's frame fetched and read (`FetchedSubtitles`), the
    /// newest last: a player that draws its own subtitles from a file.
    public var fetchedFiles: [FetchedSubtitles.File]
    /// The subtitle files in the list of the page's player around the video (`PlayerCaptions`):
    /// JW Player, video.js or PlayerJS, which draw their subtitles themselves and give the video
    /// no track for the languages the viewer has not picked.
    public var playerTracks: [PlayerCaptions.Track]

    /// What marks a player's captions as on when the player draws them itself: a captions
    /// button whose class says so, or YouTube's pressed subtitles button. After Nebula's
    /// BrowserWebView.m.
    public static let pageCaptionsSelector =
        #"[class*="subtitles-button--enabled"],[class*="subtitles--on"],[class*="subtitles-on"],"#
        + #"[class*="captions-on"],.ytp-subtitles-button[aria-pressed="true"]"#

    public init(
        id: String, src: String, sources: [String] = [], time: Double = 0, duration: Double? = nil,
        paused: Bool = true, rate: Double = 1, title: String = "", tracks: [PageTextTrack] = [], preload: String = "",
        pageCaptionsOn: Bool = false, isEncrypted: Bool = false, fetchedFiles: [FetchedSubtitles.File] = [],
        playerTracks: [PlayerCaptions.Track] = []
    ) {
        self.id = id
        self.src = src
        self.sources = sources
        self.time = time
        self.duration = duration
        self.paused = paused
        self.rate = rate
        self.title = title
        self.tracks = tracks
        self.preload = preload
        self.pageCaptionsOn = pageCaptionsOn
        self.isEncrypted = isEncrypted
        self.fetchedFiles = fetchedFiles
        self.playerTracks = playerTracks
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        src = try container.decodeIfPresent(String.self, forKey: .src) ?? ""
        sources = try container.decodeIfPresent([String].self, forKey: .sources) ?? []
        time = try container.decodeIfPresent(Double.self, forKey: .time) ?? 0
        // JSON has no NaN or Infinity; the script sends -1 for an unknown or live duration.
        let duration = try container.decodeIfPresent(Double.self, forKey: .duration)
        self.duration = duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        paused = try container.decodeIfPresent(Bool.self, forKey: .paused) ?? true
        let rate = try container.decodeIfPresent(Double.self, forKey: .rate)
        self.rate = rate.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 1
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        tracks = try container.decodeIfPresent([PageTextTrack].self, forKey: .tracks) ?? []
        preload = try container.decodeIfPresent(String.self, forKey: .preload) ?? ""
        pageCaptionsOn = try container.decodeIfPresent(Bool.self, forKey: .pageCaptionsOn) ?? false
        isEncrypted = try container.decodeIfPresent(Bool.self, forKey: .isEncrypted) ?? false
        fetchedFiles = try container.decodeIfPresent([FetchedSubtitles.File].self, forKey: .fetchedFiles) ?? []
        playerTracks = Array(
            (try container.decodeIfPresent([PlayerCaptions.Track].self, forKey: .playerTracks) ?? [])
                .prefix(PlayerCaptions.maximumTracks))
    }

    private enum CodingKeys: String, CodingKey {
        case id, src, sources, time, duration, paused, rate, title, tracks, preload, pageCaptionsOn
        case isEncrypted = "encrypted"
        case fetchedFiles = "fetched"
        case playerTracks = "player"
    }

    /// The first source AVPlayer can open. Only http(s) URLs qualify: a `blob:` source is a
    /// Media Source stream that exists only inside the page, and `data:` or `mediastream:`
    /// sources have no URL to fetch.
    public var playableURL: URL? {
        ([src] + sources).lazy.compactMap(Self.playable).first
    }

    /// Where the video can play when the user asks for it full screen.
    public enum Playback: Equatable, Sendable {
        /// In the native player, from this URL.
        case native(URL)
        /// Only in the page: its source is a `blob:` URL that AVPlayer cannot open (a file the
        /// page fetched, or a Media Source stream), or its content is protected (`isEncrypted`),
        /// so the page's own element is enlarged.
        case inPage
        /// Nowhere: the video has no source yet, or one of a kind nothing here can play.
        case unavailable
    }

    public var playback: Playback {
        if isEncrypted { return .inPage }
        if let url = playableURL { return .native(url) }
        if ([src] + sources).contains(where: { $0.lowercased().hasPrefix("blob:") }) { return .inPage }
        return .unavailable
    }

    static func playable(_ string: String) -> URL? {
        guard let url = URL(string: string), let scheme = url.scheme?.lowercased(),
            scheme == "http" || scheme == "https", url.host() != nil
        else { return nil }
        return url
    }

    /// The text tracks the native player can show: subtitles and captions with a WebVTT
    /// file to fetch or cues the page has already loaded. Chapters, descriptions and
    /// metadata tracks are not for reading on screen. A track WebKit built from the media itself
    /// (`isFromMedia`) is not the page's: the player has the same rendition from AVFoundation, and
    /// listing it would put the stream's own subtitles behind a page copy whose cues WebKit may or
    /// may not have loaded yet (docs/bugs/2026-12-14-hls-subtitle-race.md).
    ///
    /// After the video's own tracks come those of the page's player's list (`playerTracks`,
    /// `isFromPlayer`), with the player's names, each once: one whose file or whose name a track
    /// of the video's (or an earlier one of the list) already has is left out, since a player that gives the
    /// video a `<track>` for the language shown (Full Screen Like an iPhone) lists it too.
    ///
    /// A video with neither gets the files its frame's script fetched instead (`fetchedFiles`,
    /// `isFetched`), in the order fetched. With a track of its own or a player's list they are
    /// left out: a player that fetches a file and also gives it to the video, as a `<track>` with
    /// the same address or a `blob:` one made from its text, or lists it, would show the same
    /// subtitles twice in the menu.
    public var subtitleTracks: [PageTextTrack] {
        var own = tracks.filter(isSubtitleTrack)
        var files = Set(own.compactMap { $0.url?.absoluteString })
        var names = Set(own.map { $0.label.lowercased() }.filter { !$0.isEmpty })
        for track in playerTracks.compactMap(\.textTrack) {
            let name = track.label.lowercased()
            guard let url = track.url?.absoluteString, !files.contains(url), name.isEmpty || !names.contains(name)
            else { continue }
            files.insert(url)
            if !name.isEmpty { names.insert(name) }
            own.append(track)
        }
        guard own.isEmpty else { return own }
        var seen: Set<String> = []
        return fetchedFiles.compactMap { file in
            guard let url = PageVideo.playable(file.src), seen.insert(url.absoluteString).inserted else { return nil }
            return PageTextTrack(
                kind: "subtitles", language: FetchedSubtitles.language(of: url), src: file.src, isFetched: true)
        }
    }

    private func isSubtitleTrack(_ track: PageTextTrack) -> Bool {
        guard !track.isFromMedia else { return false }
        let kind = track.kind.lowercased()
        guard kind == "subtitles" || kind == "captions" else { return false }
        return track.url != nil || !(track.cues ?? []).isEmpty
    }

    /// The subtitle track to start with: the one the page is showing, so captions the user
    /// turned on in the page stay on. Nil starts with subtitles off.
    public var initialSubtitleIndex: Int? {
        subtitleTracks.firstIndex { $0.showing }
    }

    /// The subtitle track the native player starts with (an index into `subtitleTracks`), or nil
    /// for off. A track the page shows always wins. Then a player that draws its own captions and
    /// shows them as on (`pageCaptionsOn`) starts with the first track. Otherwise, with the system's "Closed Captions
    /// and SDH" on (`captionsAlwaysOn`), a track starts on anyway: the first in one of the user's
    /// caption languages (`preferredLanguages`, matched on the language alone, so "en" takes
    /// "en-GB"), else the page's default track (`<track default>`), else the first. Without the
    /// setting, the page's default track starts, as HTML shows a default track: WebKit on a fresh
    /// tvOS left it disabled, so the page did not show it and the player started with Off
    /// (first-time walkthrough, 2026-12-16).
    public func startingSubtitleIndex(captionsAlwaysOn: Bool, preferredLanguages: [String]) -> Int? {
        if let showing = initialSubtitleIndex { return showing }
        let tracks = subtitleTracks
        if pageCaptionsOn, !tracks.isEmpty { return 0 }
        guard !tracks.isEmpty else { return nil }
        guard captionsAlwaysOn else { return tracks.firstIndex { $0.isDefault } }
        func base(_ code: String) -> String {
            String(code.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? "")
        }
        for language in preferredLanguages.map(base) where !language.isEmpty {
            if let match = tracks.firstIndex(where: { base($0.language) == language }) { return match }
        }
        return tracks.firstIndex { $0.isDefault } ?? 0
    }

    /// The subtitle track the native player starts with, everything weighed (an index into
    /// `subtitleTracks`, nil for off). A track the page shows, or its own captions shown as on,
    /// win as in `startingSubtitleIndex`: the viewer turned them on in the page. Then the
    /// remembered choice (`remembered`, from `PlayerChoices.subtitleStart`): an Off the viewer
    /// picked keeps subtitles off until they turn them on (owner, 2026-12-17). Then a track the
    /// page switched to `showing` when it was told its video went full screen (`shownOnBegin`,
    /// each of `tracks`' modes after `webkitbeginfullscreen`, Full Screen Like an iPhone): the
    /// page's own default for its full-screen player, as on an iPhone. Then the language the
    /// page's player shows (`isPlayerChoice`), then the newest file the page fetched and drew
    /// itself (`isFetched`). Then the system's captions setting.
    /// `shownOnBegin` counts only while it lists as many tracks as `tracks`: a page that added or
    /// removed one in between gives indexes that no longer match.
    public func startingSubtitles(
        captionsAlwaysOn: Bool, preferredLanguages: [String], remembered: PlayerChoices.SubtitleStart?,
        shownOnBegin: [Bool]?
    ) -> Int? {
        startingSubtitlesRule(
            captionsAlwaysOn: captionsAlwaysOn, preferredLanguages: preferredLanguages, remembered: remembered,
            shownOnBegin: shownOnBegin
        ).index
    }

    /// Which rule of `startingSubtitles` decided, for the log: what it names, in its order.
    public enum SubtitleStartRule: String, Sendable {
        case pageShows = "the page shows it"
        case pageCaptions = "the page's captions are on"
        case rememberedOff = "remembered Off"
        case rememberedLanguage = "remembered language"
        case shownOnBegin = "shown on begin"
        case playerShows = "the page's player shows it"
        case fetched = "the file the page drew"
        case system = "the system's captions setting"
    }

    /// `startingSubtitles` with the rule that decided it.
    public func startingSubtitlesRule(
        captionsAlwaysOn: Bool, preferredLanguages: [String], remembered: PlayerChoices.SubtitleStart?,
        shownOnBegin: [Bool]?
    ) -> (index: Int?, rule: SubtitleStartRule) {
        if let showing = initialSubtitleIndex { return (showing, .pageShows) }
        if pageCaptionsOn, !subtitleTracks.isEmpty { return (0, .pageCaptions) }
        switch remembered {
        case .off?: return (nil, .rememberedOff)
        case .track(let index)?: return (index, .rememberedLanguage)
        case nil: break
        }
        if let shownOnBegin, shownOnBegin.count == tracks.count {
            let subtitles = tracks.indices.filter { isSubtitleTrack(tracks[$0]) }
            if let index = subtitles.firstIndex(where: { shownOnBegin[$0] }) { return (index, .shownOnBegin) }
        }
        // The language the page's own player shows: the viewer's choice there, or the player's.
        if let shown = subtitleTracks.firstIndex(where: \.isPlayerChoice) { return (shown, .playerShows) }
        // A file the page fetched was fetched to be drawn: players fetch a file when its subtitles
        // are turned on, so the newest is the one the page showed.
        if let fetched = subtitleTracks.lastIndex(where: \.isFetched) { return (fetched, .fetched) }
        let system = startingSubtitleIndex(captionsAlwaysOn: captionsAlwaysOn, preferredLanguages: preferredLanguages)
        return (system, .system)
    }

    /// The furthest second a page's video can stand at, a week in: the longest film and a live
    /// stream left on for days are within it. A script may set `currentTime` to any number on a
    /// video that has loaded nothing, and gets it back
    /// (docs/bugs/2026-12-22-numbers-from-outside-stop-native-player.md).
    public static let longestPosition: Double = 7 * 24 * 3600

    /// `function() -> {tell(v, seconds), of(v)}`: how long the page's videos are, for `duration`.
    /// A video WebKit cannot open (a DASH manifest) never learns its length, though the native
    /// player plays it and knows. `tell` keeps what the player said as it handed the video back,
    /// and `of` answers it while the element has no length of its own; without it a film that
    /// had ended looked stopped at its last second, and playing it again ended it at once
    /// (docs/bugs/2026-12-23-dash-film-ends-at-once-when-played-again.md). A length counts for the
    /// source it was told for only: a page plays its next film in the same element. -1 is unknown,
    /// or live.
    public static let lengths = """
        function() {
          var told = new WeakMap();
          // Not `currentSrc`, which a reload of a video that will not open takes through its sources.
          function source(v) {
            var all = [v.src || ''], list = v.querySelectorAll('source');
            for (var i = 0; i < list.length; i++) { all.push(list[i].src || ''); }
            return JSON.stringify(all);
          }
          return {
            tell: function(v, seconds) { if (seconds > 0) { told.set(v, {source: source(v), seconds: seconds}); } },
            of: function(v) {
              if (isFinite(v.duration)) { return v.duration; }
              var known = v.duration === Infinity ? null : told.get(v);
              return known && known.source === source(v) ? known.seconds : -1;
            }
          };
        }
        """

    /// Where the native player starts: where the page video is, except that a video that
    /// played to its end starts over, as a play button on an ended video does, and so does one
    /// that says it is past `longestPosition`.
    public var startTime: Double {
        guard time > 0, time <= Self.longestPosition else { return 0 }
        if let duration, time >= duration - 1 { return 0 }
        return time
    }
}

/// One text track of a page video.
public struct PageTextTrack: Decodable, Equatable, Sendable {
    /// `subtitles`, `captions`, `chapters`, `descriptions` or `metadata`.
    public var kind: String
    public var label: String
    /// The BCP 47 language (`srclang`).
    public var language: String
    /// The `<track>` element's resolved `src`, for tracks that have one.
    public var src: String?
    /// True when the page shows this track (`mode == "showing"`).
    public var showing: Bool
    /// True for a `<track default>`: the page's own choice when the user wants captions.
    public var isDefault: Bool
    /// Cues WebKit has loaded for the track: a track the page built in script, or a `<track>`
    /// whose file is in (`collect`).
    public var cues: [SubtitleCue]?
    /// Reading the cues stopped at `cueBudget`, so `cues` holds only the first ones, or none.
    public var cut: Bool
    /// WebKit built the track from the media's own text rendition (an HLS stream's subtitle
    /// rendition, an MP4's text track), not the page: no `<track>` owns it, and it has the numeric
    /// `id` WebKit gives an in-band track, where a track a script added with `addTextTrack` has
    /// none. The native player gets the same rendition from AVFoundation.
    public var isFromMedia: Bool
    /// A file the page's script fetched and drew itself (`PageVideo.fetchedFiles`), not a track
    /// of the video: no label, perhaps SubRip, and never set by the page script's JSON.
    public var isFetched: Bool
    /// A file in the list of the page's player (`PageVideo.playerTracks`), not a track of the
    /// video: named by the player, perhaps SubRip, and never set by the page script's JSON.
    public var isFromPlayer: Bool
    /// The one of the player's list the player shows now (`PlayerCaptions.Track.active`).
    public var isPlayerChoice: Bool

    public init(
        kind: String, label: String = "", language: String = "", src: String? = nil, showing: Bool = false,
        isDefault: Bool = false, cues: [SubtitleCue]? = nil, cut: Bool = false, isFromMedia: Bool = false,
        isFetched: Bool = false, isFromPlayer: Bool = false, isPlayerChoice: Bool = false
    ) {
        self.kind = kind
        self.label = label
        self.language = language
        self.src = src
        self.showing = showing
        self.isDefault = isDefault
        self.cues = cues
        self.cut = cut
        self.isFromMedia = isFromMedia
        self.isFetched = isFetched
        self.isFromPlayer = isFromPlayer
        self.isPlayerChoice = isPlayerChoice
    }

    /// How long the page script may spend reading cues, in milliseconds, for all of a video's
    /// tracks together. Play Video waits for its answer, and a page with many long tracks, or
    /// cues whose text is slow to read, would hold it up; past the budget the remaining cues are
    /// left out (`cut`).
    public static let cueBudget = 250

    /// The most cues read from one track.
    public static let maximumCues = 5000

    /// `function(v, now, budget) -> [track]`: the text tracks of video `v` as `PageTextTrack`
    /// reads them. `now` is the clock (`Date.now`), `budget` the milliseconds it may spend.
    ///
    /// The cues are read from what WebKit has loaded: a track built in script, and a `<track>`
    /// whose file is in (its `readyState` 2). That covers a file the browser cannot fetch on its
    /// own, such as a `blob:` address the page made, or one only the page's session can read. A
    /// disabled track has no cues to read; its file, when it is http(s), is fetched instead. A
    /// track WebKit built from the media (`fromMedia`) is listed without its cues: the player
    /// does not use them, and reading them would spend the budget.
    public static let collect = """
        function(v, now, budget) {
          var out = [], elements = v.querySelectorAll('track'), list = v.textTracks || [], start = now(), spent = false;
          for (var i = 0; i < list.length; i++) {
            var t = list[i], el = null;
            for (var j = 0; j < elements.length; j++) { if (elements[j].track === t) { el = elements[j]; } }
            var item = {kind: t.kind || '', label: t.label || '', language: t.language || '',
                        src: el ? (el.src || null) : null, showing: t.mode === 'showing', isDefault: !!(el && el.default),
                        fromMedia: !el && t.id != null && t.id !== ''};
            var cues = item.fromMedia ? null : !el || el.readyState === 2 ? t.cues : null;
            if (cues && cues.length) {
              if (spent) { item.cut = true; }
              else {
                item.cues = [];
                for (var k = 0; k < cues.length && k < \(maximumCues); k++) {
                  if (k % 50 === 0 && now() - start > budget) { spent = true; item.cut = true; break; }
                  var c = cues[k];
                  item.cues.push({start: c.startTime, end: c.endTime, text: c.text || ''});
                }
              }
            }
            out.push(item);
          }
          return out;
        }
        """

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decodeIfPresent(String.self, forKey: .kind) ?? ""
        label = try container.decodeIfPresent(String.self, forKey: .label) ?? ""
        language = try container.decodeIfPresent(String.self, forKey: .language) ?? ""
        src = try container.decodeIfPresent(String.self, forKey: .src)
        showing = try container.decodeIfPresent(Bool.self, forKey: .showing) ?? false
        isDefault = try container.decodeIfPresent(Bool.self, forKey: .isDefault) ?? false
        cues = try container.decodeIfPresent([SubtitleCue].self, forKey: .cues)
        cut = try container.decodeIfPresent(Bool.self, forKey: .cut) ?? false
        isFromMedia = try container.decodeIfPresent(Bool.self, forKey: .isFromMedia) ?? false
        isFetched = false
        isFromPlayer = false
        isPlayerChoice = false
    }

    private enum CodingKeys: String, CodingKey {
        case kind, label, language, src, showing, isDefault, cues, cut
        case isFromMedia = "fromMedia"
    }

    /// The WebVTT file to fetch, when it is an http(s) URL.
    public var url: URL? { src.flatMap(PageVideo.playable) }

    /// The cues the page already holds, as plain text, to show instead of fetching the track's
    /// file: WebKit has them for a track built in script and for a `<track>` whose file loaded,
    /// a `blob:` one included. Nil when there are none, and when reading them was cut short for
    /// a track whose file can be fetched whole. WebVTT markup in cue text is removed as for a
    /// fetched file.
    public var inlineTimeline: SubtitleTimeline? {
        guard let cues, !cues.isEmpty, !(cut && url != nil) else { return nil }
        return SubtitleTimeline(
            cues: cues.compactMap { cue in
                let text = WebVTT.plainText(cue.text)
                guard cue.end > cue.start, !text.isEmpty else { return nil }
                return SubtitleCue(start: cue.start, end: cue.end, text: text)
            })
    }

    /// The name shown in the player's subtitle menu.
    public var displayName: String {
        if !label.isEmpty { return label }
        if !language.isEmpty {
            return Locale.current.localizedString(forIdentifier: language) ?? language
        }
        return kind.capitalized
    }
}

/// Getting a source out of a video that has none yet, before Play Video gives up on it: many
/// players set the source only once their own play button is pressed, or once the video starts.
/// After Nebula's `primedVideoInfoAtDOMPoint` and `activateVideoTargetAtDOMPoint`.
public enum VideoActivation {
    /// How long to wait for a source after play-then-pause on a `preload=none` video.
    public static let primeWait: TimeInterval = 0.75
    /// How long to wait for a source after clicking the play overlay or the element under the pointer.
    public static let activationWait: TimeInterval = 1.5
    /// How often the page is asked again while waiting.
    public static let pollInterval: TimeInterval = 0.1

    public enum Step: Equatable, Sendable {
        /// The video has something to play (its own source, or a `blob:` one).
        case play
        /// Play it and pause it again, so a `preload=none` video picks its source.
        case prime
        /// Click its play overlay, or what is under the pointer, as a person would.
        case activate
        /// Nothing more to try.
        case giveUp
    }

    /// The next thing to try for `video`, given what was tried already: a video with a source
    /// plays; one without is primed first when it is `preload=none`, then activated once.
    public static func next(for video: PageVideo, primed: Bool, activated: Bool) -> Step {
        guard video.playback == .unavailable else { return .play }
        if !primed && video.preload.lowercased() == "none" { return .prime }
        return activated ? .giveUp : .activate
    }
}

/// What asked for the native player.
public enum NativePlaybackTrigger: Equatable, Sendable {
    /// The page's own full-screen button (`webkitEnterFullscreen`).
    case pageFullScreen
    /// The user chose Play Video or held Play/Pause.
    case userRequest
    /// A video the viewer started began playing, on a site whose videos open in the native
    /// player (`VideoStart`, `NativeOnPlay`).
    case pagePlay
}

public enum NativePlayback {
    /// How long after the browser clicks into a page that page may still open the native
    /// player. A page's full-screen request normally follows the click on its button within a
    /// moment; without the limit, any script (an ad in a frame, say) could take over the screen.
    public static let pageRequestWindow: TimeInterval = 5

    /// Whether a full-screen request from the page counts as the user's.
    public static func acceptsPageRequest(at date: Date, lastClick: Date?) -> Bool {
        guard let lastClick else { return false }
        let elapsed = date.timeIntervalSince(lastClick)
        return elapsed >= 0 && elapsed <= pageRequestWindow
    }

    /// Whether the native player starts playing. Asking for the player is asking to watch,
    /// so it plays, as does a video that opens because it started playing; the page's
    /// full-screen button keeps the state the video had, because a paused video that goes full
    /// screen stays paused in every browser.
    public static func autoplays(trigger: NativePlaybackTrigger, pageWasPaused: Bool) -> Bool {
        switch trigger {
        case .userRequest, .pagePlay: true
        case .pageFullScreen: !pageWasPaused
        }
    }

    /// The position written back into the page video when the native player closes, or nil
    /// to leave the page video where it was (the player never learned a usable time).
    public static func handbackTime(nativeTime: Double, duration: Double?) -> Double? {
        guard nativeTime.isFinite, nativeTime >= 0 else { return nil }
        guard let duration, duration.isFinite, duration > 0 else { return nativeTime }
        return min(nativeTime, duration)
    }
}
