import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// When You Start a Video (owner, 2026-11-15): on film sites the owner always wants the native
/// player, so a video they start there opens in it at once. Only a start that follows the
/// browser's click counts, or any script could take over the screen; previews, ads and small
/// players stay in the page, or the player would open over every hover preview a click set off.
@Suite struct VideoStartTests {
    private let click = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let film = StartedVideo(id: "3", width: 960, height: 540)

    private func skip(_ video: StartedVideo, _ choice: VideoStart = .native, after seconds: TimeInterval = 0.4)
        -> NativeOnPlay.Skip?
    {
        NativeOnPlay.skip(video, choice: choice, at: click.addingTimeInterval(seconds), lastClick: click)
    }

    @Test("A film started by the browser's click opens the native player when the site asks for it")
    func filmOpens() {
        #expect(skip(film) == nil)
        // A player that buffers first starts a few seconds after the click: still the viewer's.
        #expect(skip(film, after: 4.5) == nil)
    }

    @Test("Play in the Page, the default, leaves every start in the page")
    func pageChoice() {
        #expect(skip(film, .page) == .setting)
    }

    @Test("A start with no click before it, or one long after, is the page's own and stays in the page")
    func noClick() {
        #expect(NativeOnPlay.skip(film, choice: .native, at: click, lastClick: nil) == .noClick)
        #expect(skip(film, after: NativePlayback.pageRequestWindow + 1) == .noClick)
        // A clock that went back is no evidence of a click either.
        #expect(skip(film, after: -1) == .noClick)
    }

    @Test("Small players and muted loops are previews, as Play Video's choice treats them")
    func previews() {
        #expect(skip(StartedVideo(id: "1", width: 199, height: 300)) == .small)
        #expect(skip(StartedVideo(id: "1", width: 300, height: 111)) == .small)
        #expect(skip(StartedVideo(id: "1", width: 200, height: 112)) == nil, "the limits are the smallest player")
        #expect(skip(StartedVideo(id: "1", width: 960, height: 540, muted: true, loop: true)) == .mutedLoop)
        // Muted alone, or a loop with sound, is a player the viewer may want: it opens.
        #expect(skip(StartedVideo(id: "1", width: 960, height: 540, muted: true)) == nil)
        #expect(skip(StartedVideo(id: "1", width: 960, height: 540, loop: true)) == nil)
    }

    @Test("A video named like an ad stays in the page, so the film after it is not lost to the ad's player")
    func ads() {
        #expect(skip(StartedVideo(id: "1", width: 960, height: 540, ad: true)) == .ad)
    }

    @Test("Only a source the player can open uses the click; a blob: video with no stream stays in the page")
    func sources() throws {
        let file = try #require(URL(string: "https://media.example/film.mp4"))
        let blob = PageVideo(id: "1", src: "blob:https://films.example/1")
        let stream = CapturedStream(
            url: try #require(URL(string: "https://media.example/film.m3u8")), kind: .manifest, date: Date())
        #expect(
            NativeOnPlay.opens(StreamCapture.source(for: PageVideo(id: "1", src: file.absoluteString), captured: nil)))
        #expect(!NativeOnPlay.opens(StreamCapture.source(for: blob, captured: nil)))
        // Play Video's captured stream serves a blob: player too.
        #expect(NativeOnPlay.opens(StreamCapture.source(for: blob, captured: stream)))
        #expect(!NativeOnPlay.opens(StreamCapture.source(for: PageVideo(id: "1", src: ""), captured: nil)))
    }

    @Test("A video that opens because it started plays in the native player, as it did in the page")
    func playsOn() {
        #expect(NativePlayback.autoplays(trigger: .pagePlay, pageWasPaused: true))
        #expect(NativePlayback.autoplays(trigger: .pagePlay, pageWasPaused: false))
    }

    @Test("The script's start message is told apart from a full-screen request")
    func message() throws {
        let json =
            #"{"via":"play","id":"7","event":"playing","width":640,"height":360,"muted":true,"loop":false,"ad":false,"duration":30}"#
        let started = try #require(StartedVideo.of(message: json))
        #expect(started == StartedVideo(id: "7", event: "playing", width: 640, height: 360, muted: true, duration: 30))
        // A length the video does not know yet arrives as null, a live one as `live`.
        let unknown = try #require(StartedVideo.of(message: #"{"via":"play","id":"7","duration":null}"#))
        #expect(unknown.duration == nil && !unknown.live)
        let live = try #require(StartedVideo.of(message: #"{"via":"play","id":"7","duration":null,"live":true}"#))
        #expect(live.duration == nil && live.live)
        #expect(StartedVideo.of(message: #"{"id":"1","src":"a.mp4","via":"element"}"#) == nil)
        #expect(StartedVideo.of(message: #"{"id":"1","via":"video"}"#) == nil)
        #expect(StartedVideo.of(message: #"{"id":"1"}"#) == nil)
        #expect(StartedVideo.of(message: "not json") == nil)
    }

    @Test("Play in the Page is the default, and a site that chose nothing follows Settings")
    func resolution() {
        #expect(SitePreferences(site: "example.com").videoStart(settings: .page) == .page)
        #expect(SitePreferences(site: "example.com").videoStart(settings: .native) == .native)
        #expect(SitePreferences(site: "example.com", videoStart: .native).videoStart(settings: .page) == .native)
        #expect(SitePreferences(site: "example.com", videoStart: .page).videoStart(settings: .native) == .page)
    }

    @Test("A film site's choice covers its subdomains, a subdomain's own choice wins, other sites follow Settings")
    func perSite() {
        var list = SitePreferenceList()
        list.set(SitePreferences(site: "films.example", videoStart: .native))
        list.set(SitePreferences(site: "news.films.example", videoStart: .page))
        let page = { (address: String) in list.resolved(for: URL(string: address)).videoStart(settings: .page) }
        #expect(page("https://www.films.example/watch/1") == .native)
        #expect(page("https://player.films.example/") == .native)
        #expect(page("https://news.films.example/") == .page)
        #expect(page("https://other.example/") == .page)
    }

    @Test("The choice is kept, listed in Website Settings and on the phone, and Default forgets the record")
    func storage() throws {
        let record = SitePreferences(site: "films.example", videoStart: .native)
        #expect(!record.isEmpty, "a site whose only choice is the native player must be kept")
        let data = try JSONEncoder().encode(record)
        #expect(
            String(decoding: data, as: UTF8.self).contains(#""n":"native""#), "the short key keeps the record small")
        #expect(try JSONDecoder().decode(SitePreferences.self, from: data) == record)
        let items = WebsiteSettingsIndex.items(
            preferences: SitePreferenceList(entries: [record]), zooms: [], blockingOff: [], bannersOff: [],
            parametersKept: [], siteRules: [])
        #expect(items.map(\.kinds) == [[.videoStart]])
        #expect(WebsiteSettingsIndex.Kind.videoStart.isRecordField)
        #expect(WebsiteSettingsIndex.Kind.videoStart.value(in: record) == "native")
        #expect(WebsiteSettingsIndex.Kind.videoStart.cleared(in: record)?.isEmpty == true)
        var list = SitePreferenceList(entries: [record])
        list.set(SitePreferences(site: "films.example", videoStart: nil))
        #expect(list.entries.isEmpty)
        // A value a later version adds reads as Default, and the site's other choices stay.
        let later = #"{"s":"films.example","n":"pictureInPicture","d":true}"#
        let read = try JSONDecoder().decode(SitePreferences.self, from: Data(later.utf8))
        #expect(read.videoStart == nil && read.dark == .on)
    }

    @Test("A private tab's choice stays in private tabs and ends with them; a normal tab keeps the saved one")
    func privateTabs() {
        let saved = SitePreferenceList(entries: [SitePreferences(site: "films.example", videoStart: .page)])
        let page = URL(string: "https://films.example/")
        var choices = PrivateSiteChoices()
        var record = choices.preferences(forSite: "films.example", saved: saved, isPrivate: true)
        record.videoStart = .native
        choices.set(record)
        #expect(choices.resolved(for: page, saved: saved, isPrivate: true).videoStart == .native)
        #expect(choices.resolved(for: page, saved: saved, isPrivate: false).videoStart == .page)
        #expect(saved.preferences(forSite: "films.example").videoStart == .page, "nothing was written")
        choices.end()
        #expect(choices.resolved(for: page, saved: saved, isPrivate: true).videoStart == .page)
    }

    @Test("The setting is one the phone and a backup carry, in General after Full-Screen Player")
    func catalog() {
        #expect(SettingID.videoStart.key == "settings.videoStart")
        #expect(SettingID.videoStart.section == .general)
        #expect(SettingID.videoStart.kind == .choice)
        let general = SettingID.allCases.filter { $0.section == .general }
        #expect(general.firstIndex(of: .videoStart) == general.firstIndex(of: .fullScreenPlayer).map { $0 + 1 })
    }
}

/// The video script's start reports (`PageFunctions.startedVideos`, `looksLikeAdVideo`), run in
/// JavaScriptCore against stand-in elements. The browser can only skip a preview or an ad that
/// the message describes, and must not be sent the video the native player already shows.
@Suite struct StartedVideoScriptTests {
    private func context() throws -> JSContext {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            var listeners = {}, sent = [];
            var doc = {addEventListener: function(type, f, capture) { listeners[type] = f; }};
            function element(tag, id, cls, parent) {
              return {tagName: tag, nodeType: 1, id: id || '', className: cls || '', parentElement: parent || null};
            }
            var body = element('BODY', '', 'has-ads');
            function video(parent, w, h, more) {
              var v = element('VIDEO', '', '', parent);
              v.getBoundingClientRect = function() { return {width: w, height: h}; };
              for (var k in more || {}) { v[k] = more[k]; }
              return v;
            }
            function fire(type, v) { listeners[type]({target: v}); }
            var isAd = \(PageFunctions.looksLikeAdVideo);
            var native = new WeakSet();
            (\(PageFunctions.startedVideos))(doc, function(v) { return 'v' + (v.n || 1); }, isAd,
              function(v) { return native.has(v); }, function(message) { sent.push(JSON.stringify(message)); });
            """)
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return context
    }

    private func run(_ context: JSContext, _ script: String) throws -> JSValue {
        let value = try #require(context.evaluateScript(script))
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return value
    }

    private func sent(_ context: JSContext) throws -> [StartedVideo] {
        let json = try run(context, "JSON.stringify(sent)").toString() ?? "[]"
        return try JSONDecoder().decode([String].self, from: Data(json.utf8)).compactMap(StartedVideo.of(message:))
    }

    @Test("Each start is sent on play and again on playing, with the video's size and preview marks")
    func reports() throws {
        let context = try context()
        _ = try run(
            context,
            """
            var player = element('DIV', 'player', 'film-player', body);
            var v = video(player, 960, 540, {n: 2, duration: NaN});
            fire('play', v); v.duration = 5400; fire('playing', v);
            fire('play', video(player, 320, 180, {n: 3, muted: true, loop: true, duration: 12}));
            fire('play', video(player, 960, 540, {n: 4, duration: Infinity}));
            """)
        let messages = try sent(context)
        #expect(
            messages == [
                StartedVideo(id: "v2", event: "play", width: 960, height: 540, duration: nil),
                StartedVideo(id: "v2", event: "playing", width: 960, height: 540, duration: 5400),
                StartedVideo(id: "v3", width: 320, height: 180, muted: true, loop: true, duration: 12),
                StartedVideo(id: "v4", width: 960, height: 540, duration: nil, live: true),
            ])
        let now = Date()
        // The film's play comes before its length: it waits for its playing, which opens it.
        #expect(NativeOnPlay.skip(messages[0], choice: .native, at: now, lastClick: now) == .waiting)
        #expect(NativeOnPlay.skip(messages[1], choice: .native, at: now, lastClick: now) == nil)
        #expect(NativeOnPlay.skip(messages[2], choice: .native, at: now, lastClick: now) == .mutedLoop)
        #expect(NativeOnPlay.skip(messages[3], choice: .native, at: now, lastClick: now) == nil, "a live stream opens")
    }

    @Test("A video at volume zero counts as muted, so a silent loop is still a preview")
    func volumeZero() throws {
        let context = try context()
        _ = try run(context, "fire('play', video(body, 960, 540, {volume: 0, loop: true}));")
        #expect(try sent(context).map(\.muted) == [true])
    }

    @Test("The video the native player shows, and audio, are not reported")
    func notReported() throws {
        let context = try context()
        _ = try run(
            context,
            """
            var shown = video(body, 960, 540); native.add(shown); fire('play', shown);
            fire('play', element('AUDIO', '', '', body));
            fire('play', null);
            """)
        #expect(try sent(context).isEmpty)
    }

    @Test("Ad players are recognised by their own names, near the video; the body's marks do not count")
    func adNames() throws {
        let context = try context()
        func isAd(_ tree: String) throws -> Bool { try run(context, "isAd(\(tree))").toBool() }
        // video.js with its ads plug-in, JW Player, Google IMA's container, a plain ad slot.
        #expect(try isAd("video(element('DIV', '', 'video-js vjs-ad-playing', body), 960, 540)"))
        #expect(try isAd("video(element('DIV', '', 'jwplayer jw-flag-ads', body), 960, 540)"))
        #expect(try isAd("video(element('DIV', '', '', element('DIV', 'ima-ad-container', '', body)), 960, 540)"))
        #expect(try isAd("video(element('DIV', 'preroll', '', body), 960, 540)"))
        // A film whose page marks the body for ads, or whose names only contain the letters.
        #expect(try !isAd("video(element('DIV', '', 'player', body), 960, 540)"))
        #expect(try !isAd("video(element('DIV', 'header', 'shadow loading', body), 960, 540)"))
        // Too far up: past the player's own few levels, a site's layout wrapper is not the player.
        #expect(
            try !isAd(
                "video(element('DIV','','a',element('DIV','','b',element('DIV','','c',element('DIV','','d',"
                    + "element('DIV','','e',element('DIV','','f',element('DIV','','ads-wrap',body))))))), 960, 540)"))
        _ = try run(context, "fire('play', video(element('DIV', '', 'vjs-ad-playing', body), 960, 540));")
        let ad = try #require(try sent(context).first)
        #expect(ad.ad)
        let now = Date()
        #expect(NativeOnPlay.skip(ad, choice: .native, at: now, lastClick: now) == .ad)
    }
}

/// After the first round the owner asked for two things (2026-11-15): Nebula's speed when the
/// video is ready, and the film after a pre-roll ad. Select on a ready video opens the player
/// before the page gets the click; an ad, named or only short, holds the click's window open in
/// its player until the film starts there, and never opens the player itself.
@Suite struct InstantAndPrerollTests {
    private let click = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let film = PageVideo(id: "1", src: "https://media.example/film.mp4", duration: 5400)

    private func selected(
        _ video: PageVideo, width: Double = 960, height: Double = 540, muted: Bool = false, loop: Bool = false,
        ad: Bool = false
    ) -> SelectedVideo {
        SelectedVideo(video: video, width: width, height: height, muted: muted, loop: loop, ad: ad)
    }

    private func source(_ video: PageVideo, captured: CapturedStream? = nil) -> PlaybackSource {
        StreamCapture.source(for: video, captured: captured)
    }

    @Test("Select on a paused film with an address opens the player at once on a native site only")
    func instant() {
        #expect(NativeOnPlay.opensAtSelect(selected(film), choice: .native, source: source(film)))
        #expect(!NativeOnPlay.opensAtSelect(selected(film), choice: .page, source: source(film)))
    }

    @Test("Without an address the player can open now, Select goes to the page and the start decides")
    func notReady() throws {
        let lazy = PageVideo(id: "1", src: "")
        let blob = PageVideo(id: "1", src: "blob:https://films.example/1")
        #expect(!NativeOnPlay.opensAtSelect(selected(lazy), choice: .native, source: source(lazy)))
        #expect(!NativeOnPlay.opensAtSelect(selected(blob), choice: .native, source: source(blob)))
        // A blob: film whose stream the page already loaded opens at once, as Play Video plays it.
        let stream = CapturedStream(
            url: try #require(URL(string: "https://media.example/film.m3u8")), kind: .manifest, date: click)
        #expect(NativeOnPlay.opensAtSelect(selected(blob), choice: .native, source: source(blob, captured: stream)))
    }

    @Test("Select on a playing video, a preview or an ad is for the page")
    func selectSkips() {
        var playing = film
        playing.paused = false
        #expect(!NativeOnPlay.opensAtSelect(selected(playing), choice: .native, source: source(playing)))
        #expect(
            !NativeOnPlay.opensAtSelect(selected(film, muted: true, loop: true), choice: .native, source: source(film)))
        #expect(
            !NativeOnPlay.opensAtSelect(selected(film, width: 160, height: 90), choice: .native, source: source(film)))
        #expect(!NativeOnPlay.opensAtSelect(selected(film, ad: true), choice: .native, source: source(film)))
        // A short video the viewer points at is what they chose: it opens.
        let clip = PageVideo(id: "2", src: "https://media.example/clip.mp4", duration: 20)
        #expect(NativeOnPlay.opensAtSelect(selected(clip), choice: .native, source: source(clip)))
    }

    @Test("A DASH film the page only names opens once the page did nothing with the click")
    func dashLeftByThePage() throws {
        let address = "https://films.example/film.mpd"
        let named = PageVideo(id: "1", src: address)
        // WebKit skips a <source> of a type it cannot play, so the video has no address of its own.
        let source = PageVideo(id: "1", src: "", sources: [address])
        let element = CapturedStream(url: try #require(URL(string: address)), kind: .element, date: click)
        #expect(NativeOnPlay.opensAfterSelect(selected(named), captured: [element]))
        #expect(NativeOnPlay.opensAfterSelect(selected(source), captured: [element]))
        #expect(!NativeOnPlay.opensAfterSelect(selected(film), captured: []), "WebKit plays an MP4 itself")
        #expect(!NativeOnPlay.opensAfterSelect(selected(named, ad: true), captured: [element]))
    }

    @Test("A page that plays its DASH film itself is left alone, whatever its script has done so far")
    func dashThePagePlays() throws {
        let address = "https://films.example/film.mpd"
        let url = try #require(URL(string: address))
        let element = CapturedStream(url: url, kind: .element, date: click)
        let attached = PageVideo(id: "1", src: "blob:https://films.example/1", sources: [address])
        #expect(!NativeOnPlay.opensAfterSelect(selected(attached), captured: [element]))
        // Its script has only fetched the manifest yet.
        let fetched = CapturedStream(url: url, kind: .dash, date: click)
        let named = PageVideo(id: "1", src: address)
        #expect(!NativeOnPlay.opensAfterSelect(selected(named), captured: [element, fetched]))
        // A stream given as `srcObject` changes no address.
        var stream = selected(PageVideo(id: "1", src: "", sources: [address]))
        stream.loaded = true
        #expect(!NativeOnPlay.opensAfterSelect(stream, captured: [element]))
        // Protected: only the page's player gets the keys.
        #expect(
            !NativeOnPlay.opensAfterSelect(
                selected(PageVideo(id: "1", src: address, isEncrypted: true)), captured: [element]))
    }

    @Test("A short clip after the click may be a pre-roll: it stays in the page and holds for the film")
    func shortClip() {
        let ad = StartedVideo(id: "1", event: "playing", width: 960, height: 540, duration: 6)
        let skip = NativeOnPlay.skip(ad, choice: .native, at: click + 0.5, lastClick: click)
        #expect(skip == .shortClip)
        #expect(skip?.holdsForTheFilm == true)
        #expect(
            NativeOnPlay.skip(
                StartedVideo(id: "1", width: 960, height: 540, duration: 60),
                choice: .native, at: click, lastClick: click) == .shortClip)
        #expect(
            NativeOnPlay.skip(
                StartedVideo(id: "1", width: 960, height: 540, duration: 61),
                choice: .native, at: click, lastClick: click) == nil)
        #expect(NativeOnPlay.Skip.ad.holdsForTheFilm)
        #expect(!NativeOnPlay.Skip.mutedLoop.holdsForTheFilm && !NativeOnPlay.Skip.waiting.holdsForTheFilm)
    }

    @Test("The film after the ad opens past the click's window while the ad's hold covers its player")
    func filmAfterAd() throws {
        let hold = try #require(PrerollHold.after(ad: click + 0.3, in: "main", current: nil, click: click))
        let film = StartedVideo(id: "1", event: "playing", width: 960, height: 540, duration: 5400)
        let at = click + 7
        #expect(NativeOnPlay.skip(film, choice: .native, at: at, lastClick: click) == .noClick, "without the hold")
        #expect(hold.admits(frame: "main", at: at))
        #expect(NativeOnPlay.skip(film, choice: .native, at: at, lastClick: click, held: true) == nil)
        // The hold lets a start through; it does not make an ad or a preview the film.
        let another = StartedVideo(id: "2", width: 960, height: 540, ad: true)
        #expect(NativeOnPlay.skip(another, choice: .native, at: at, lastClick: click, held: true) == .ad)
        #expect(NativeOnPlay.skip(film, choice: .page, at: at, lastClick: click, held: true) == .setting)
    }

    @Test("A film whose play came in time but whose playing came late, from a slow host, still opens")
    func slowFilmStillOpens() throws {
        // A slow host (the test server's `&slow=7`): play at the click, playing 7 s on.
        let play = StartedVideo(id: "1", event: "play", width: 960, height: 540, duration: nil)
        #expect(NativeOnPlay.skip(play, choice: .native, at: click + 0.2, lastClick: click) == .waiting)
        let awaited = AwaitedStart(frame: "main", id: "1", click: click)
        let playing = StartedVideo(id: "1", event: "playing", width: 960, height: 540, duration: 5400)
        let at = click + 7
        #expect(NativeOnPlay.skip(playing, choice: .native, at: at, lastClick: click) == .noClick, "without it")
        #expect(awaited.admits(playing, frame: "main", at: at, lastClick: click))
        #expect(NativeOnPlay.skip(playing, choice: .native, at: at, lastClick: click, held: true) == nil)
        // A short pre-roll that took as long to start is still kept out by its length.
        let ad = StartedVideo(id: "1", event: "playing", width: 960, height: 540, duration: 15)
        #expect(NativeOnPlay.skip(ad, choice: .native, at: at, lastClick: click, held: true) == .shortClip)
    }

    @Test("Only that video's playing, in its frame, after the same unused click and within 30 s, is awaited")
    func awaitedLimits() {
        let awaited = AwaitedStart(frame: "main", id: "1", click: click)
        let playing = StartedVideo(id: "1", event: "playing", width: 960, height: 540)
        let play = StartedVideo(id: "1", width: 960, height: 540)
        let other = StartedVideo(id: "2", event: "playing", width: 960, height: 540)
        #expect(!awaited.admits(play, frame: "main", at: click + 7, lastClick: click), "its play again")
        #expect(!awaited.admits(other, frame: "main", at: click + 7, lastClick: click), "another video")
        #expect(!awaited.admits(playing, frame: "https://player.example/e/1", at: click + 7, lastClick: click))
        #expect(!awaited.admits(playing, frame: "main", at: click + 7, lastClick: click + 3), "a newer click")
        #expect(!awaited.admits(playing, frame: "main", at: click + 7, lastClick: nil), "the click was used")
        #expect(awaited.admits(playing, frame: "main", at: click + 30, lastClick: click))
        #expect(!awaited.admits(playing, frame: "main", at: click + 31, lastClick: click))
    }

    @Test("A hold covers only its player, lasts 90 s after the latest ad and never 180 s past the click")
    func holdLimits() throws {
        let hold = try #require(PrerollHold.after(ad: click + 1, in: "main", current: nil, click: click))
        #expect(!hold.admits(frame: "https://ads.example/frame", at: click + 5), "another frame's start")
        #expect(hold.admits(frame: "main", at: click + 91))
        #expect(!hold.admits(frame: "main", at: click + 92))
        // An ad pod: each ad renews it, up to the cap.
        let second = try #require(PrerollHold.after(ad: click + 60, in: "main", current: hold, click: nil))
        #expect(second.admits(frame: "main", at: click + 150))
        let third = try #require(PrerollHold.after(ad: click + 150, in: "main", current: second, click: nil))
        #expect(third.admits(frame: "main", at: click + 180))
        #expect(!third.admits(frame: "main", at: click + 181))
        // No click and no hold: an ad the page started by itself holds nothing.
        #expect(PrerollHold.after(ad: click, in: "main", current: nil, click: nil) == nil)
    }

    @Test("A frame is named by its document, the main frame by itself")
    func frameKey() {
        #expect(PrerollHold.frameKey(isMainFrame: true, documentURL: URL(string: "https://films.example/")) == "main")
        #expect(
            PrerollHold.frameKey(isMainFrame: false, documentURL: URL(string: "https://player.example/e/1"))
                == "https://player.example/e/1")
    }

    @Test("Select's answer from the page reads as the video and its marks")
    func selectedMessage() throws {
        let json = #"""
            {"how":"control","video":{"id":"1.0:3","src":"https://media.example/film.mp4","paused":true,"duration":5400},
             "width":960,"height":540,"muted":false,"loop":false,"ad":false,"loaded":true}
            """#
        let answer = try JSONDecoder().decode(SelectedVideo.self, from: Data(json.utf8))
        #expect(answer.how == "control" && answer.video.id == "1.0:3" && answer.video.duration == 5400)
        #expect(answer.loaded)
        #expect(NativeOnPlay.opensAtSelect(answer, choice: .native, source: source(answer.video)))
    }
}

/// The page side of Select (`PageFunctions.selectedVideo`), in JavaScriptCore: only the video
/// itself, or a play control clearly its own, counts; anything else leaves the click to the page.
@Suite struct SelectedVideoScriptTests {
    private func run(_ setup: String, _ expression: String) throws -> String? {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            function element(tag, id, cls, parent) {
              var el = {tagName: tag, nodeType: 1, id: id || '', className: cls || '', parentElement: parent || null,
                        kids: [], getAttribute: function() { return null; }};
              if (parent) { parent.kids.push(el); }
              el.querySelectorAll = function(sel) {
                var out = [];
                (function walk(n) { n.kids.forEach(function(k) { if (k.tagName === 'VIDEO') { out.push(k); } walk(k); }); })(el);
                return out;
              };
              return el;
            }
            var looksLikePlay = \(PageFunctions.looksLikePlayControl);
            var pick = \(PageFunctions.selectedVideo);
            function answer(el) { var r = pick(el, looksLikePlay); return r ? r.how + ':' + r.v.id : 'none'; }
            \(setup)
            """)
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return context.evaluateScript(expression)?.toString()
    }

    private let player = """
        var body = element('BODY'), box = element('DIV', 'player', 'player', body);
        var film = element('VIDEO', 'film', '', box), play = element('BUTTON', 'play', '', box);
        var icon = element('SPAN', '', 'icon', play), title = element('H2', '', 'title', box);
        """

    @Test("The video, something inside it, or its play button (or the button's icon) is the film")
    func film() throws {
        #expect(try run(player, "answer(film)") == "video:film")
        #expect(try run(player, "answer(play)") == "control:film")
        #expect(try run(player, "answer(icon)") == "control:film")
    }

    @Test("A title or a bare overlay over the player is not clear enough: the page gets the click")
    func notClear() throws {
        #expect(try run(player, "answer(title)") == "none")
        #expect(try run(player, "answer(box)") == "none")
    }

    @Test("A play button whose container holds two videos does not say which: the page gets the click")
    func twoVideos() throws {
        #expect(try run(player + "element('VIDEO', 'trailer', '', box);", "answer(play)") == "none")
    }

    @Test("A close button is never a play control, even beside the film")
    func close() throws {
        #expect(try run(player + "var close = element('BUTTON', 'close-play', '', box);", "answer(close)") == "none")
    }
}
