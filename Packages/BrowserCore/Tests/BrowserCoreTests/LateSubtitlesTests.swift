//
//  LateSubtitlesTests.swift
//  BrowserCoreTests
//
//  When You Start a Video opened the native player 43 ms after a film site's play button, before
//  the site's player fetched its subtitle file, so that opening had no subtitles (Apple TV,
//  2026-12-17). Subtitles the page fetches, or a track it adds, while the player shows the video
//  now reach the open player: added to its menu, and turned on while nothing shows and the
//  viewer has not picked Off, in this player or remembered (owner, 2026-12-17).
//

import Foundation
import JavaScriptCore
import Testing

@testable import BrowserCore

@Suite struct LateSubtitlesPlanTests {
    private func video(_ json: String) throws -> PageVideo {
        try #require(LateSubtitles.video(message: #"{"via":"subtitles","video":"# + json + "}"))
    }

    private let fetchedTr = #"{"id":"1","fetched":[{"src":"https://a.example/s/tok","format":"vtt"}]}"#
    private let ownTr =
        #"{"id":"1","tracks":[{"kind":"subtitles","label":"Türkçe","language":"tr","src":"https://a.example/tr.vtt"}],"fetched":[{"src":"https://a.example/s/tok","format":"vtt"}]}"#

    @Test("Only the bridge's subtitles message is one; a full-screen request or a start is not")
    func message() {
        #expect(LateSubtitles.video(message: #"{"via":"subtitles","video":{"id":"3"}}"#)?.id == "3")
        #expect(LateSubtitles.video(message: #"{"via":"video","id":"3"}"#) == nil)
        #expect(LateSubtitles.video(message: #"{"via":"play","id":"3"}"#) == nil)
    }

    @Test("A file the page fetched after the player opened, with nothing on: added and turned on")
    func fetchedLate() throws {
        let plan = LateSubtitles.plan(
            update: try video(fetchedTr), offered: [], shown: nil, viewerChose: false, remembered: nil)
        #expect(plan.added.map(\.src) == ["https://a.example/s/tok"])
        #expect(plan.added[0].isFetched)
        #expect(plan.turnsOn == 0)
        #expect(!plan.dropsFetched)
    }

    @Test("A track the player already has is not added again, so a repeated update changes nothing")
    func known() throws {
        let plan = LateSubtitles.plan(
            update: try video(fetchedTr), offered: [.init(key: "https://a.example/s/tok", isFetched: true)], shown: 0,
            viewerChose: false, remembered: nil)
        #expect(plan.changesNothing)
    }

    @Test(
        "Off stays off: picked in this player, or remembered; the new track is only added",
        arguments: [(true, nil), (false, PlayerChoices.Subtitles.off)] as [(Bool, PlayerChoices.Subtitles?)])
    func offStays(viewerChose: Bool, remembered: PlayerChoices.Subtitles?) throws {
        let plan = LateSubtitles.plan(
            update: try video(fetchedTr), offered: [], shown: nil, viewerChose: viewerChose, remembered: remembered)
        #expect(plan.added.count == 1)
        #expect(plan.turnsOn == nil)
    }

    @Test("A track that shows already keeps showing; the new one is only added")
    func showingKept() throws {
        let plan = LateSubtitles.plan(
            update: try video(
                #"{"id":"1","tracks":[{"kind":"subtitles","label":"English","language":"en","src":"https://a.example/en.vtt"},{"kind":"subtitles","label":"Türkçe","language":"tr","src":"https://a.example/tr.vtt"}]}"#
            ), offered: [.init(key: "https://a.example/en.vtt", isFetched: false)], shown: 0, viewerChose: false,
            remembered: nil)
        #expect(plan.added.map(\.language) == ["tr"])
        #expect(plan.turnsOn == nil)
    }

    @Test("The page's own track after the fetched copy: the copy goes and the track takes its place, on")
    func ownReplacesFetched() throws {
        let plan = LateSubtitles.plan(
            update: try video(ownTr), offered: [.init(key: "https://a.example/s/tok", isFetched: true)], shown: 0,
            viewerChose: false, remembered: nil)
        #expect(plan.dropsFetched)
        #expect(plan.added.map(\.src) == ["https://a.example/tr.vtt"])
        #expect(plan.turnsOn == 0)
    }

    @Test("The remembered language picks among the new tracks")
    func rememberedLanguage() throws {
        let plan = LateSubtitles.plan(
            update: try video(
                #"{"id":"1","tracks":[{"kind":"subtitles","label":"English","language":"en","src":"https://a.example/en.vtt"},{"kind":"subtitles","label":"Türkçe","language":"tr","src":"https://a.example/tr.vtt"}]}"#
            ), offered: [], shown: nil, viewerChose: false, remembered: .language("tr"))
        #expect(plan.turnsOn == 1)
    }

    @Test("Without a remembered language, the track the page shows wins over the first")
    func pageShows() throws {
        let plan = LateSubtitles.plan(
            update: try video(
                #"{"id":"1","tracks":[{"kind":"subtitles","label":"English","language":"en","src":"https://a.example/en.vtt"},{"kind":"subtitles","label":"Türkçe","language":"tr","src":"https://a.example/tr.vtt","showing":true}]}"#
            ), offered: [], shown: nil, viewerChose: false, remembered: nil)
        #expect(plan.turnsOn == 1)
    }

    /// The owner's decision (2026-12-17): when the viewer picked Off, subtitles stay off until they
    /// turn them on, also for a late track the page shows. For one night such a track won over a
    /// remembered Off (cf83ec94); the remembered language still picks its own track over it.
    @Test(
        "A remembered choice beats a late track the page shows: Off keeps it off, a language picks its track",
        arguments: [(PlayerChoices.Subtitles.off, nil), (.language("en"), 0)] as [(PlayerChoices.Subtitles, Int?)])
    func rememberedOverPageShows(remembered: PlayerChoices.Subtitles, turnsOn: Int?) throws {
        let plan = LateSubtitles.plan(
            update: try video(
                #"{"id":"1","tracks":[{"kind":"subtitles","label":"English","language":"en","src":"https://a.example/en.vtt"},{"kind":"subtitles","label":"Türkçe","language":"tr","src":"https://a.example/tr.vtt","showing":true}]}"#
            ), offered: [], shown: nil, viewerChose: false, remembered: remembered)
        #expect(plan.added.count == 2, "the tracks still reach the menu")
        #expect(plan.turnsOn == turnsOn)
    }

    @Test("A late track the page does not show stays off under a remembered Off")
    func hiddenTrackRespectsOff() throws {
        let plan = LateSubtitles.plan(
            update: try video(
                #"{"id":"1","tracks":[{"kind":"subtitles","label":"Türkçe","language":"tr","src":"https://a.example/tr.vtt"}]}"#
            ), offered: [], shown: nil, viewerChose: false, remembered: .off)
        #expect(plan.added.count == 1)
        #expect(plan.turnsOn == nil)
    }

    @Test("Picked Off in this player beats even a track the page shows")
    func viewerOffBeatsPageShows() throws {
        let plan = LateSubtitles.plan(
            update: try video(
                #"{"id":"1","tracks":[{"kind":"subtitles","label":"Türkçe","language":"tr","src":"https://a.example/tr.vtt","showing":true}]}"#
            ), offered: [], shown: nil, viewerChose: true, remembered: nil)
        #expect(plan.turnsOn == nil)
    }

    @Test("A track with script-built cues and no address is named by kind, label and language")
    func keyWithoutAddress() {
        let track = PageTextTrack(kind: "Subtitles", label: "Türkçe", language: "tr")
        #expect(LateSubtitles.key(of: track) == "subtitles|Türkçe|tr")
        #expect(
            LateSubtitles.key(of: PageTextTrack(kind: "subtitles", src: "https://a.example/x.vtt"))
                == "https://a.example/x.vtt")
    }
}

/// The bridge's watch, in JavaScriptCore with a stand-in video.
@Suite struct LateSubtitlesWatchTests {
    private func context() throws -> JSContext {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            function target() {
              var l = {};
              return {
                addEventListener: function(type, f, capture) { (l[type] = l[type] || []).push(f); },
                fire: function(type, e) { (l[type] || []).forEach(function(f) { f(e || {}); }); },
                count: function(type) { return (l[type] || []).length; }
              };
            }
            var v = target(); v.textTracks = target();
            var native = true, told = 0, watched = new WeakSet();
            var watch = \(LateSubtitles.watch);
            """)
        return context
    }

    @Test("A track added, or a <track> loading, while the native player shows the video tells the browser")
    func tells() throws {
        let context = try context()
        let result = context.evaluateScript(
            """
            var first = watch(v, watched, function() { return native; }, function() { told++; });
            v.textTracks.fire('addtrack');
            v.fire('load', {target: {tagName: 'TRACK'}});
            v.fire('load', {target: {tagName: 'IMG'}});
            [first, told].join('|');
            """)
        #expect(result?.toString() == "true|2")
    }

    @Test("Once the player closed, changes are the page's own business")
    func afterClose() throws {
        let context = try context()
        let result = context.evaluateScript(
            """
            watch(v, watched, function() { return native; }, function() { told++; });
            native = false;
            v.textTracks.fire('addtrack');
            String(told);
            """)
        #expect(result?.toString() == "0")
    }

    @Test("A video is watched once, however often the player opens it")
    func once() throws {
        let context = try context()
        let result = context.evaluateScript(
            """
            var a = watch(v, watched, function() { return true; }, function() {});
            var b = watch(v, watched, function() { return true; }, function() {});
            [a, b, v.textTracks.count('addtrack'), v.count('load')].join('|');
            """)
        #expect(result?.toString() == "true|false|1|1")
    }
}
