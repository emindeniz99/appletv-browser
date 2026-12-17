//
//  IPhoneFullScreenTests.swift
//  BrowserCoreTests
//
//  Full Screen Like an iPhone (docs/engine.md, Video): a film site's player adds its subtitles as a
//  `<track>` only where element full screen is off, as on an iPhone, and shows the track once the
//  video enters full screen (docs/bugs/2026-12-13-script-drawn-subtitles-not-in-native-player.md).
//

import Foundation
import JavaScriptCore
import Testing

@testable import BrowserCore

/// The page-world answer: both getters say false, and only those two change.
@Suite struct IPhoneFullScreenScriptTests {
    private func context(names: [String] = ["fullscreenEnabled", "webkitFullscreenEnabled"]) throws -> JSContext {
        let context = try #require(JSContext())
        let defines = names.map {
            "Object.defineProperty(dp, '\($0)', {get: function() { return true; }, enumerable: true, configurable: true});"
        }.joined(separator: "\n")
        context.evaluateScript(
            """
            var dp = {exitFullscreen: function() { return 'exit'; }};
            \(defines)
            (\(PageFunctions.iPhoneFullScreen))(dp);
            """)
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return context
    }

    private func value(_ context: JSContext, _ script: String) throws -> JSValue {
        let value = try #require(context.evaluateScript(script))
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return value
    }

    @Test("Element full screen answers off, as on an iPhone, so the player takes its iPhone path")
    func answersOff() throws {
        let context = try context()
        #expect(try !value(context, "dp.fullscreenEnabled").toBool())
        #expect(try !value(context, "dp.webkitFullscreenEnabled").toBool())
        // Everything else stays WebKit's: a page that asks for full screen without checking still gets it.
        #expect(try value(context, "dp.exitFullscreen()").toString() == "exit")
    }

    @Test("The getters look like WebKit's attributes and show no source")
    func shapes() throws {
        let context = try context()
        for name in ["fullscreenEnabled", "webkitFullscreenEnabled"] {
            let descriptor = "Object.getOwnPropertyDescriptor(dp, '\(name)')"
            #expect(
                try value(context, "\(descriptor).enumerable && \(descriptor).configurable && !\(descriptor).set")
                    .toBool())
            #expect(try value(context, "\(descriptor).get.name").toString() == "get \(name)")
            #expect(try !value(context, "'prototype' in \(descriptor).get").toBool())
            #expect(
                try value(context, "Function.prototype.toString.call(\(descriptor).get).indexOf('[native code]') > 0")
                    .toBool())
        }
    }

    @Test("A document without one of the names does not get it")
    func addsNothing() throws {
        let context = try context(names: ["fullscreenEnabled"])
        #expect(try !value(context, "dp.fullscreenEnabled").toBool())
        #expect(try !value(context, "'webkitFullscreenEnabled' in dp").toBool())
    }
}

/// The begin and end events around the native player. The end event must never be dispatched at
/// the video itself: WebKit's media element answers one with an exit from video full screen, and
/// in tvOS 27.2 the video then stays undrawn (the bug fixed in dbf03728).
@Suite struct FullScreenEventTests {
    /// Where the video's user agent shadow root is: there from the start (a video that has shown
    /// its controls), made by setting `controls` (one that never has), or not reachable at all.
    enum Root: String { case always, withControls, never }

    /// Answers what `fullscreenEvent` returned, the events dispatched at the video, those
    /// dispatched at its shadow root, and the video's `controls` after the call.
    private func run(_ begin: Bool, root: Root = .always) throws
        -> (answer: String, video: String, root: String, controls: String)
    {
        let context = try #require(JSContext())
        let result = context.evaluateScript(
            """
            var Event = function(type, init) { this.type = type; this.composed = !!(init && init.composed); };
            (function(){
              var atVideo = [], atRoot = [], made = null, how = '\(root.rawValue)';
              function record(list) { return function(e) { list.push(e.type + (e.composed ? '+composed' : '')); return true; }; }
              var video = {dispatchEvent: record(atVideo), _controls: false};
              Object.defineProperty(video, 'controls', {
                get: function() { return this._controls; },
                set: function(on) { this._controls = on; if (on && how === 'withControls') { made = {dispatchEvent: record(atRoot)}; } }
              });
              Object.defineProperty(video, 'shadowRoot', {
                get: function() { return how === 'always' ? (made = made || {dispatchEvent: record(atRoot)}) : made; }
              });
              var answer = (\(PageFunctions.fullscreenEvent))(video, \(begin));
              return [answer, atVideo.join(), atRoot.join(), String(video.controls)].join('|');
            })()
            """)
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        let parts = (result?.toString() ?? "").components(separatedBy: "|")
        try #require(parts.count == 4)
        return (parts[0], parts[1], parts[2], parts[3])
    }

    @Test("Begin goes to the video itself, so the page's listener runs before the player reads its tracks")
    func begin() throws {
        let told = try run(true)
        #expect(told.answer == "video")
        #expect(told.video == "webkitbeginfullscreen")
        #expect(told.root.isEmpty)
    }

    @Test("End goes to the video's shadow root, composed, and never to the video, which would stop drawing")
    func end() throws {
        let told = try run(false)
        #expect(told.answer == "shadow")
        #expect(told.video.isEmpty)
        #expect(told.root == "webkitendfullscreen+composed")
    }

    @Test("A video that never showed its controls gets its root made by setting them, and loses them again")
    func endMakesRoot() throws {
        // Measured in tvOS 27.2's simulator: /fullscreen's videos have no `controls`, and the root
        // was missing until they were set; the video stayed drawn and without controls afterwards.
        let told = try run(false, root: .withControls)
        #expect(told.answer == "controls")
        #expect(told.video.isEmpty)
        #expect(told.root == "webkitendfullscreen+composed")
        #expect(told.controls == "false", "the page's video was left with controls")
    }

    @Test("Without a shadow root this world can read, the page gets no end event at all")
    func endWithoutRoot() throws {
        let told = try run(false, root: .never)
        #expect(told.answer == "none")
        #expect(told.video.isEmpty)
        #expect(told.controls == "false")
    }
}

/// The setting per site: Default follows Settings, a parent site's choice covers its subdomains,
/// and the record keeps it under its own short key.
@Suite struct IPhoneFullScreenPreferenceTests {
    @Test("A site's own choice wins over Settings; nil follows Settings")
    func choice() {
        #expect(SitePreferences(site: "example.com").isLikeIPhone(settings: true))
        #expect(!SitePreferences(site: "example.com").isLikeIPhone(settings: false))
        #expect(!SitePreferences(site: "example.com", likeIPhone: false).isLikeIPhone(settings: true))
        #expect(SitePreferences(site: "example.com", likeIPhone: true).isLikeIPhone(settings: false))
    }

    @Test("Turned off for a site, its subdomains and their frames' page follow it")
    func coversSubdomains() {
        let list = SitePreferenceList(entries: [SitePreferences(site: "games.example", likeIPhone: false)])
        #expect(list.resolved(for: URL(string: "https://play.games.example/level/1")).likeIPhone == false)
        #expect(list.resolved(for: URL(string: "https://film.example/")).likeIPhone == nil)
    }

    @Test("The choice is stored, read back, counted as a choice and listed in Website Settings")
    func stored() throws {
        let record = SitePreferences(site: "games.example", likeIPhone: false)
        let data = try JSONEncoder().encode(record)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["i"] as? Bool == false)
        #expect(try JSONDecoder().decode(SitePreferences.self, from: data) == record)
        #expect(!record.isEmpty)
        let items = WebsiteSettingsIndex.items(
            preferences: SitePreferenceList(entries: [record]), zooms: [], blockingOff: [], bannersOff: [],
            parametersKept: [], siteRules: [])
        #expect(items.map(\.kinds) == [[.likeIPhone]])
    }

    @Test("The phone's Website Settings reads and clears it like the other switches")
    func phone() {
        let record = SitePreferences(site: "games.example", likeIPhone: false)
        #expect(WebsiteSettingsIndex.Kind.likeIPhone.isRecordField)
        #expect(WebsiteSettingsIndex.Kind.likeIPhone.value(in: record) == "off")
        #expect(WebsiteSettingsIndex.Kind.likeIPhone.cleared(in: record)?.isEmpty == true)
    }
}

/// Which subtitle track the native player starts with once the page was told its video went full
/// screen. The page's track shown on `webkitbeginfullscreen` is the page's own default for its
/// full-screen player: it starts on, as on an iPhone, unless the viewer's remembered choice says
/// otherwise (a remembered Off stays off: owner, 2026-12-17); a track the viewer turned on in the
/// page before still wins over both.
@Suite struct ShownOnBeginTests {
    private let english = PageTextTrack(
        kind: "subtitles", label: "English", language: "en", src: "https://e.com/en.vtt")
    private let turkish = PageTextTrack(kind: "subtitles", label: "Türkçe", language: "tr", src: "https://e.com/tr.vtt")
    private let chapters = PageTextTrack(kind: "chapters", label: "Chapters", src: "https://e.com/ch.vtt")

    private func start(
        _ tracks: [PageTextTrack], shown: [Bool]?, remembered: PlayerChoices.SubtitleStart? = nil,
        captionsAlwaysOn: Bool = false
    ) -> Int? {
        PageVideo(id: "1", src: "https://e.com/v.mp4", tracks: tracks).startingSubtitles(
            captionsAlwaysOn: captionsAlwaysOn, preferredLanguages: ["en"], remembered: remembered,
            shownOnBegin: shown)
    }

    @Test("The track the page shows on begin starts on: the film site's Turkish subtitles without the menu")
    func shownOnBegin() {
        #expect(start([turkish], shown: [true]) == 0)
        #expect(start([turkish], shown: [false]) == nil)
        #expect(start([turkish], shown: nil) == nil)
    }

    @Test("Indexes count subtitle tracks only, as the player's menu lists them")
    func skipsOtherKinds() {
        #expect(start([chapters, english, turkish], shown: [false, false, true]) == 1)
    }

    /// The owner's decision (2026-12-17): when the viewer picked Off, subtitles stay off until they
    /// turn them on, also for a track the page shows on begin. For one night that track won over a
    /// remembered Off (cf83ec94), because a film site shows it there only while its own switch is
    /// on; the owner chose the viewer's Off over the page's default.
    @Test("A remembered Off keeps the track the page shows on begin off; a remembered language picks its track")
    func rememberedWinsOverBegin() {
        #expect(start([english, turkish], shown: [false, true], remembered: .off) == nil)
        #expect(start([english, turkish], shown: [false, true], remembered: .track(0)) == 0)
    }

    @Test("Without a track shown on begin the remembered choice decides too: Off stays off")
    func rememberedWithoutBegin() {
        #expect(start([english, turkish], shown: [false, false], remembered: .off) == nil)
        #expect(start([english, turkish], shown: [false, false], remembered: .track(1)) == 1)
        #expect(start([english, turkish], shown: nil, remembered: .off) == nil)
    }

    @Test("The log names the rule that decided: Off over begin, begin without a remembered choice")
    func rule() {
        let video = PageVideo(id: "1", src: "https://e.com/v.mp4", tracks: [english, turkish])
        func rule(shown: [Bool]?, remembered: PlayerChoices.SubtitleStart?) -> PageVideo.SubtitleStartRule {
            video.startingSubtitlesRule(
                captionsAlwaysOn: false, preferredLanguages: ["en"], remembered: remembered, shownOnBegin: shown
            ).rule
        }
        #expect(rule(shown: [false, true], remembered: .off) == .rememberedOff)
        #expect(rule(shown: [false, true], remembered: nil) == .shownOnBegin)
        #expect(rule(shown: [false, false], remembered: .off) == .rememberedOff)
        #expect(rule(shown: nil, remembered: .track(1)) == .rememberedLanguage)
        #expect(rule(shown: nil, remembered: nil) == .system)
    }

    @Test("The page's begin default wins over the system's caption language")
    func beatsSystemLanguage() {
        #expect(start([english, turkish], shown: [false, true], captionsAlwaysOn: true) == 1)
        #expect(start([english, turkish], shown: [false, false], captionsAlwaysOn: true) == 0)
    }

    @Test("A track the viewer turned on in the page before still wins over everything")
    func pageShowingFirst() {
        var shown = english
        shown.showing = true
        #expect(start([shown, turkish], shown: [true, true], remembered: .off) == 0)
    }

    @Test("A page that added or removed a track in between gives modes that no longer match, and they are ignored")
    func countMismatch() {
        #expect(start([english, turkish], shown: [true]) == nil)
    }
}

/// A text track WebKit built from an HLS stream's own subtitle rendition is not the page's: the page
/// never chose it, and the native player gets the same rendition from AVFoundation. When WebKit
/// had shown it and loaded its cues before the hand-off, it counted as "a track the page shows",
/// beat the viewer's remembered stream subtitles, and the player never asked for the stream's
/// subtitle playlist (docs/bugs/2026-12-14-hls-subtitle-race.md). Whether WebKit got there first
/// was a race, so the outcome must not depend on it.
@Suite struct MediaBuiltTrackTests {
    /// The HLS rendition as WebKit shows it in the page once its cues are in.
    private let streamEnglish = PageTextTrack(
        kind: "subtitles", label: "English", language: "en", showing: true,
        cues: [SubtitleCue(start: 0, end: 30, text: "Line")], isFromMedia: true)
    private let pageTurkish = PageTextTrack(
        kind: "subtitles", label: "Türkçe", language: "tr", src: "https://e.com/tr.vtt")

    private func video(_ tracks: [PageTextTrack]) -> PageVideo {
        PageVideo(id: "1", src: "https://e.com/master.m3u8", tracks: tracks)
    }

    @Test("The stream's own track is not offered as a page subtitle, loaded or not")
    func notAPageSubtitle() {
        #expect(video([streamEnglish]).subtitleTracks.isEmpty, "the player would skip the stream's rendition")
        var notLoaded = streamEnglish
        notLoaded.cues = nil
        #expect(video([notLoaded]).subtitleTracks.isEmpty)
    }

    @Test("Shown by WebKit, it does not start on as the page's choice, before or after the begin event")
    func notShownByThePage() {
        let both = video([streamEnglish, pageTurkish])
        #expect(both.subtitleTracks == [pageTurkish])
        #expect(
            both.startingSubtitles(
                captionsAlwaysOn: false, preferredLanguages: ["en"], remembered: nil, shownOnBegin: [true, false])
                == nil)
        // The page's own track shown on begin still starts on, at its index among page tracks.
        #expect(
            both.startingSubtitles(
                captionsAlwaysOn: false, preferredLanguages: ["en"], remembered: nil, shownOnBegin: [true, true])
                == 0)
    }

    @Test("The remembered stream subtitles then reach the stream: no page subtitle languages hide it")
    func rememberedReachesTheStream() {
        let languages = video([streamEnglish]).subtitleTracks.map(\.language)
        #expect(languages.isEmpty, "with page subtitles listed the player leaves the stream's own alone")
        #expect(PlayerChoices.subtitleStart(remembered: .language("en"), languages: languages) == nil)
    }
}
