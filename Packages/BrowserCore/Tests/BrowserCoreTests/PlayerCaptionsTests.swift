//
//  PlayerCaptionsTests.swift
//  BrowserCoreTests
//
//  JW Player, video.js and PlayerJS draw their subtitles themselves and give the video no track
//  for the languages the viewer has not picked, so the native player listed at most the one file
//  the page had fetched, with no name (C14). The browser reads the players' own lists
//  (`PlayerCaptions`) and offers them with the players' names. These tests run the exact scripts
//  in JavaScriptCore against small stand-ins of each player's public API, and hold how
//  `PageVideo` merges the lists with the video's own tracks and the fetched files.
//

import Foundation
import JavaScriptCore
import Testing

@testable import BrowserCore

/// The page-world reader, against stand-ins of JW Player's and video.js's APIs.
@Suite struct PlayerCaptionsReaderTests {
    private static let page = URL(string: "https://page.example/player.js")
    private static let script = URL(string: "user-script:1")

    /// A frame at `https://player.example/embed/1` with a JW Player and a video.js player, each
    /// method recording its `caller` and stack, and the reader made as the shim makes it.
    private func context() throws -> JSContext {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            var calls = [];
            function Node() {}
            Object.defineProperty(Node.prototype, 'baseURI', {get: function() { return 'https://player.example/embed/1'; }});
            function Element() {}
            Element.prototype = Object.create(Node.prototype);
            Element.prototype.closest = function(sel) {
              for (var e = this; e; e = e.parentNode) { if (sel === '.' + e.cls) { return e; } }
              return null;
            };
            Element.prototype.getAttribute = function(n) { return n === 'id' ? (this.id || null) : null; };
            function el(cls, parent, id) { var e = new Element(); e.cls = cls; e.parentNode = parent; e.id = id; return e; }
            function URL(u, base) {
              this._h = /^[a-z]+:/i.test(u) ? u : u.indexOf('//') === 0 ? 'https:' + u
                : 'https://player.example' + (u.charAt(0) === '/' ? u : '/embed/' + u);
            }
            Object.defineProperty(URL.prototype, 'href', {get: function() { return this._h; }});
            var document = {};
            function record(f) { calls.push(f.name + ' caller=' + (f.caller === null ? 'null' : 'set') + ' ' + new Error().stack); }

            var jwBox = el('jwplayer', null, 'player'), jwVideo = el('video', el('jw-media', jwBox));
            var item = {file: 'https://cdn.example/film.m3u8', tracks: [
              {file: '/subs/tr.vtt', label: 'Türkçe', kind: 'captions', 'default': true},
              {file: 'https://player.example/subs/en.vtt', label: 'English'},
              {file: '/subs/thumbs.vtt', kind: 'thumbnails'},
              {file: 'javascript:void(0)', label: 'Bad', kind: 'captions'}]};
            var jwInstance = {
              getPlaylistItem: function getPlaylistItem() { record(getPlaylistItem); return item; },
              getCaptionsList: function getCaptionsList() {
                record(getCaptionsList); return [{id: 'off', label: 'Off'}, {id: '1', label: 'Türkçe'}, {id: '2', label: 'English'}];
              },
              getCurrentCaptions: function getCurrentCaptions() { record(getCurrentCaptions); return 2; }
            };
            function jwplayer(q) { record(jwplayer); return q === 'player' ? jwInstance : {}; }

            var vjsBox = el('video-js', null, 'vjs'), vjsVideo = el('vjs-tech', vjsBox);
            function TrackList(tracks) {
              var self = this;
              tracks.forEach(function(t, i) {
                Object.defineProperty(self, i, {get: function trackGetter() { record(trackGetter); return t; }});
              });
              Object.defineProperty(this, 'length', {get: function() { return tracks.length; }});
            }
            var vjsPlayer = {textTracks: function textTracks() {
              record(textTracks);
              return new TrackList([
                {src: '/v/en.vtt', kind: 'subtitles', label: 'English', language: 'en', mode: 'showing'},
                {kind: 'captions', label: 'From the stream', mode: 'disabled'},
                {src: '/v/chapters.vtt', kind: 'chapters', label: 'Chapters'},
                {src: 'https://player.example/v/de.srt', kind: 'captions', label: 'Deutsch', language: 'de', mode: 'disabled'}]);
            }};
            function videojs() {}
            videojs.getPlayer = function getPlayer(e) { record(getPlayer); return e === vjsBox ? vjsPlayer : null; };
            """, withSourceURL: Self.page)
        context.evaluateScript(
            "var answers = {}; var read = (\(PlayerCaptions.reader))(this, function(n, json) { answers[n] = json; });",
            withSourceURL: Self.script)
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return context
    }

    private func answer(_ context: JSContext, reading node: String, page: String = "") throws -> [PlayerCaptions.Track]
    {
        if !page.isEmpty { context.evaluateScript(page, withSourceURL: Self.page) }
        context.evaluateScript("read(\(node), 'x');", withSourceURL: Self.script)
        #expect(context.exception == nil, "threw: \(String(describing: context.exception))")
        let json = try #require(context.evaluateScript("answers.x")?.toString())
        return try JSONDecoder().decode([PlayerCaptions.Track].self, from: Data(json.utf8))
    }

    @Test(
        "JW Player: every sideloaded subtitle file with its name, the one shown marked, thumbnails and scripts left out"
    )
    func jwPlayer() throws {
        let tracks = try answer(try context(), reading: "jwVideo")
        #expect(
            tracks == [
                PlayerCaptions.Track(
                    src: "https://player.example/subs/tr.vtt", label: "Türkçe", kind: "captions", isDefault: true,
                    player: "jw"),
                PlayerCaptions.Track(
                    src: "https://player.example/subs/en.vtt", label: "English", kind: "captions", active: true,
                    player: "jw"),
            ])
    }

    @Test("video.js: the tracks with a file, with their languages; the stream's own and chapters left out")
    func videoJS() throws {
        let tracks = try answer(try context(), reading: "vjsVideo")
        #expect(
            tracks == [
                PlayerCaptions.Track(
                    src: "https://player.example/v/en.vtt", label: "English", language: "en", kind: "subtitles",
                    active: true, player: "videojs"),
                PlayerCaptions.Track(
                    src: "https://player.example/v/de.srt", label: "Deutsch", language: "de", kind: "captions",
                    player: "videojs"),
            ])
    }

    @Test("video.js whose tracks keep no src: its <track> stand-ins give the files")
    func videoJSTrackElements() throws {
        let tracks = try answer(
            try context(), reading: "vjsVideo",
            page: """
                vjsPlayer.textTracks = function() { return [{kind: 'subtitles', label: 'English', mode: 'showing'}]; };
                vjsPlayer.remoteTextTrackEls = function() {
                  return [{src: '/v/en.vtt', srclang: 'en', track: {kind: 'subtitles', label: 'English', mode: 'showing'}},
                          {src: '/v/tr.vtt', srclang: 'tr', 'default': true, track: {kind: 'subtitles', label: 'Türkçe', mode: 'disabled'}}];
                };
                """)
        #expect(
            tracks == [
                PlayerCaptions.Track(
                    src: "https://player.example/v/en.vtt", label: "English", language: "en", active: true,
                    player: "videojs"),
                PlayerCaptions.Track(
                    src: "https://player.example/v/tr.vtt", label: "Türkçe", language: "tr", isDefault: true,
                    player: "videojs"),
            ])
    }

    @Test("A video in no known player gets an empty list, and nothing of the players is called")
    func noPlayer() throws {
        let context = try context()
        #expect(try answer(context, reading: "el('video', el('other', null))").isEmpty)
        #expect(context.evaluateScript("calls.length")?.toInt32() == 0)
    }

    @Test("Every page function the reader runs finds no frame of the browser's script and no caller")
    func noFrameOfOurs() throws {
        let context = try context()
        _ = try answer(context, reading: "jwVideo")
        _ = try answer(context, reading: "vjsVideo")
        let calls = try #require(context.evaluateScript("JSON.stringify(calls)")?.toString())
        let list = try JSONDecoder().decode([String].self, from: Data(calls.utf8))
        let names = Set(list.compactMap { $0.split(separator: " ").first.map(String.init) })
        #expect(
            names == [
                "jwplayer", "getPlaylistItem", "getCaptionsList", "getCurrentCaptions", "getPlayer", "textTracks",
                "trackGetter",
            ])
        for call in list {
            #expect(call.contains(" caller=null "), "a page function found a caller: \(call)")
            #expect(!call.contains("user-script"), "a page function's stack names the browser's script: \(call)")
        }
    }

    @Test("What a page replaces after document start changes nothing the reader does")
    func takenAtStart() throws {
        let tracks = try answer(
            try context(), reading: "jwVideo",
            page: """
                Promise.prototype.then = function() { throw new Error('page then'); };
                Promise.resolve = function() { throw new Error('page resolve'); };
                Function.prototype.bind = function() { throw new Error('page bind'); };
                JSON.stringify = function() { return '"page"'; };
                Element.prototype.closest = function() { return null; };
                """)
        #expect(tracks.map(\.label) == ["Türkçe", "English"])
    }

    @Test("A player whose method throws answers with what the other player gave")
    func throwingPlayer() throws {
        let tracks = try answer(
            try context(), reading: "jwVideo",
            page: "jwInstance.getPlaylistItem = function() { throw new Error('not ready'); };")
        #expect(tracks.isEmpty)
    }
}

/// The PlayerJS setup read from the frame's scripts.
@Suite struct PlayerJSConfigTests {
    private func tracks(_ scripts: [String]) throws -> [PlayerCaptions.Track] {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            function URL(u, base) {
              this.href = /^[a-z]+:/i.test(u) ? u : u.indexOf('//') === 0 ? 'https:' + u : 'https://player.example' + u;
            }
            """)
        let list = scripts.map { "{src: '', textContent: \(JavaScript.stringLiteral($0))}" }.joined(separator: ",")
        let json = try #require(
            context.evaluateScript(
                "JSON.stringify((\(PlayerCaptions.playerJSConfig))({scripts: [\(list), {src: 'https://cdn.example/playerjs.js', textContent: ''}], baseURI: 'https://player.example/embed/'}))"
            )?.toString())
        #expect(context.exception == nil, "threw: \(String(describing: context.exception))")
        return try JSONDecoder().decode([PlayerCaptions.Track].self, from: Data(json.utf8))
    }

    @Test("Named items, comma-separated, the default_subtitle one active, a backup address dropped")
    func namedList() throws {
        let found = try tracks([
            #"var player = new Playerjs({id:"player", file:"https://cdn.example/f.m3u8", "subtitle":"[English]//subs.example/en.vtt,[Türkçe]https:\/\/subs.example\/tr.vtt or https://backup.example/tr.vtt", "default_subtitle":"Türkçe"});"#
        ])
        #expect(
            found == [
                PlayerCaptions.Track(src: "https://subs.example/en.vtt", label: "English", player: "playerjs"),
                PlayerCaptions.Track(
                    src: "https://subs.example/tr.vtt", label: "Türkçe", active: true, player: "playerjs"),
            ])
    }

    @Test("Items with no comma between them, single quotes and unquoted keys")
    func adjoinedItems() throws {
        let found = try tracks(["new Playerjs({id:'p', subtitle:'[En]/s/en.srt[Es]/s/es.srt'});"])
        #expect(found.map(\.src) == ["https://player.example/s/en.srt", "https://player.example/s/es.srt"])
        #expect(found.map(\.label) == ["En", "Es"])
    }

    @Test("Addresses with no names; default_subtitle is not taken for subtitle; scripts without Playerjs are not read")
    func bareAndOthers() throws {
        let found = try tracks([
            #"new Playerjs({default_subtitle:"x", subtitle:"/a.vtt,/b.vtt"});"#,
            #"var config = {subtitle: "[Fake]/fake.vtt"};"#,
        ])
        #expect(found.map(\.src) == ["https://player.example/a.vtt", "https://player.example/b.vtt"])
        #expect(found.allSatisfy { $0.label.isEmpty && !$0.active })
    }

    @Test("A script address or another scheme is no subtitle file")
    func badAddresses() throws {
        let found = try tracks([#"new Playerjs({subtitle:"[A]javascript:alert(1),[B]data:text/vtt,WEBVTT"});"#])
        #expect(found.isEmpty)
    }
}

/// How `PageVideo` offers the players' lists.
@Suite struct PlayerCaptionsMergeTests {
    private static let turkish = PlayerCaptions.Track(
        src: "https://player.example/subs/tr.vtt", label: "Türkçe", kind: "captions", player: "jw")
    private static let english = PlayerCaptions.Track(
        src: "https://player.example/subs/en.vtt", label: "English", kind: "captions", active: true, player: "jw")

    @Test("A video with no track of its own lists the player's files with its names, not the one file it fetched")
    func replacesFetched() {
        let video = PageVideo(
            id: "1", src: "https://cdn.example/f.mp4",
            fetchedFiles: [FetchedSubtitles.File(src: "https://player.example/subs/en.vtt", format: "vtt")],
            playerTracks: [Self.turkish, Self.english])
        #expect(video.subtitleTracks.map(\.displayName) == ["Türkçe", "English"])
        #expect(video.subtitleTracks.allSatisfy { $0.isFromPlayer && !$0.isFetched })
    }

    @Test("The language the player shows starts, after a remembered Off and before the fetched file")
    func startsOnTheShownOne() {
        let video = PageVideo(id: "1", src: "https://cdn.example/f.mp4", playerTracks: [Self.turkish, Self.english])
        let start = video.startingSubtitlesRule(
            captionsAlwaysOn: false, preferredLanguages: [], remembered: nil, shownOnBegin: nil)
        #expect(start.index == 1 && start.rule == .playerShows)
        let off = video.startingSubtitlesRule(
            captionsAlwaysOn: false, preferredLanguages: [], remembered: .off, shownOnBegin: nil)
        #expect(off.index == nil && off.rule == .rememberedOff)
    }

    @Test("A track the player gave the video (Full Screen Like an iPhone) is listed once, by file or by name")
    func ownTrackOnce() {
        let byFile = PageVideo(
            id: "1", src: "https://cdn.example/f.mp4",
            tracks: [PageTextTrack(kind: "subtitles", label: "Türkçe", src: "https://player.example/subs/tr.vtt")],
            playerTracks: [Self.turkish, Self.english])
        #expect(byFile.subtitleTracks.map(\.displayName) == ["Türkçe", "English"])
        #expect(byFile.subtitleTracks.map(\.isFromPlayer) == [false, true])
        let byName = PageVideo(
            id: "1", src: "https://cdn.example/f.mp4",
            tracks: [
                PageTextTrack(
                    kind: "subtitles", label: "türkçe", cues: [SubtitleCue(start: 1, end: 2, text: "Merhaba")])
            ],
            playerTracks: [Self.turkish])
        #expect(byName.subtitleTracks.count == 1)
    }

    @Test("A player track names its language from the address when the player names none")
    func languageFromAddress() {
        let track = PlayerCaptions.Track(src: "https://subs.example/film_tr.vtt", label: "Türkçe")
        #expect(track.textTrack?.language == "tr")
        #expect(PlayerCaptions.Track(src: "blob:https://subs.example/1").textTrack == nil)
        #expect(PlayerCaptions.Track(src: "https://subs.example/c.vtt", kind: "chapters").textTrack == nil)
    }

    @Test("The bridge's JSON decodes, the list cut at the most tracks taken")
    func decodes() throws {
        let many = (0..<20).map { #"{"src":"https://s.example/\#($0).vtt","label":"L\#($0)","player":"jw"}"# }
        let json = #"{"id":"1","src":"https://cdn.example/f.mp4","player":["# + many.joined(separator: ",") + "]}"
        let video = try JSONDecoder().decode(PageVideo.self, from: Data(json.utf8))
        #expect(video.playerTracks.count == PlayerCaptions.maximumTracks)
        #expect(video.subtitleTracks.count == PlayerCaptions.maximumTracks)
    }

    @Test("A player list that comes after the player opened is added, and the shown one turns on")
    func lateList() {
        let update = PageVideo(id: "1", src: "https://cdn.example/f.mp4", playerTracks: [Self.turkish, Self.english])
        let plan = LateSubtitles.plan(update: update, offered: [], shown: nil, viewerChose: false, remembered: nil)
        #expect(plan.added.map(\.label) == ["Türkçe", "English"])
        #expect(plan.turnsOn == 1)
    }
}
