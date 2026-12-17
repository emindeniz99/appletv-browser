//
//  FetchedSubtitlesTests.swift
//  BrowserCoreTests
//
//  A film site's player fetched its WebVTT file by script and drew the cues itself, so the video
//  had no track and the native player showed no subtitles
//  (docs/bugs/2026-12-13-script-drawn-subtitles-not-in-native-player.md). The page-world hook notes
//  the files the page reads, the bridge keeps them per frame, and `PageVideo` offers them when the
//  video has no subtitle track of the page's own.
//

import Foundation
import JavaScriptCore
import Testing

@testable import BrowserCore

/// The hook, run in JavaScriptCore against stand-in `Response` and `XMLHttpRequest` prototypes.
@Suite struct FetchedSubtitlesHookTests {
    private static let vtt = "WEBVTT\\n\\n00:00:01.000 --> 00:00:04.000\\nFetched line"

    /// The stand-ins and the hook, taken as the shim takes it at document start; `install` also
    /// installs it, as the shim does once its frame has a video.
    private func context(install: Bool = true) throws -> JSContext {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            var noted = [];
            function Response(url, body) { this._url = url; this._body = body; }
            Response.prototype = {
              text: function() { return Promise.resolve(this._body); },
              arrayBuffer: function() { return Promise.resolve({bytes: this._body}); }
            };
            Object.defineProperty(Response.prototype, 'url', {get: function() { return this._url; }, enumerable: true, configurable: true});
            function XHR(url, body, state) { this._url = url; this._body = body; this._state = state; this.reads = 0; }
            XHR.prototype = {};
            [['responseText', function() { this.reads++; return this._body; }],
             ['response', function() { return this._body; }],
             ['readyState', function() { return this._state; }],
             ['responseURL', function() { return this._url; }]].forEach(function(p) {
              Object.defineProperty(XHR.prototype, p[0], {get: p[1], enumerable: true, configurable: true});
            });
            function decode(buffer) { return buffer && typeof buffer.bytes === 'string' ? buffer.bytes : null; }
            var install = (\(FetchedSubtitles.hook))(Response.prototype, XHR.prototype, decode, function(d) { noted.push(d); });
            """ + (install ? "install();" : ""))
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return context
    }

    private func value(_ context: JSContext, _ script: String) throws -> JSValue {
        let value = try #require(context.evaluateScript(script))
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return value
    }

    private func noted(_ context: JSContext) throws -> [String] {
        try value(context, "noted.join('|')").toString().split(separator: "|").map(String.init)
    }

    @Test("A WebVTT body the page reads with text() is noted with its address, and the page gets WebKit's own promise")
    func fetchText() throws {
        let context = try context()
        let same = try value(
            context,
            """
            var r = new Response('https://player.example/s/abc?t=1', '\(Self.vtt)');
            var original = Response.prototype.text;
            var p = r.text(); p.then(function(t) { window_text = t; });
            p instanceof Promise
            """)
        #expect(same.toBool())
        #expect(try noted(context) == ["vtt https://player.example/s/abc?t=1"])
        #expect(try value(context, "window_text").toString().hasPrefix("WEBVTT"))
    }

    @Test(
        "SubRip is noted as srt; a page, JSON, seek-preview sprites and an HLS subtitle segment are not",
        arguments: [
            ("1\\n00:00:01,000 --> 00:00:02,000\\nHello", "srt"),
            ("\\uFEFFWEBVTT Title\\n\\n00:01.000 --> 00:02.000\\nHi", "vtt"),
            ("<!doctype html><title>x</title>", ""),
            ("{\\\"WEBVTT\\\": 1}", ""),
            ("WEBVTT\\n\\n00:00.000 --> 00:05.000\\nsprite.jpg#xywh=0,0,160,90", ""),
            ("WEBVTT\\nX-TIMESTAMP-MAP=MPEGTS:900000,LOCAL:00:00:00.000\\n\\n00:00.000 --> 00:02.000\\nHi", ""),
            ("WEBVTTX\\n", ""),
        ])
    func kinds(body: String, kind: String) throws {
        let context = try context()
        _ = try value(context, "new Response('https://cdn.example/f', \"\(body)\").text();")
        #expect(try noted(context) == (kind.isEmpty ? [] : ["\(kind) https://cdn.example/f"]))
    }

    @Test("Only http(s) addresses: a blob: or data: file is the page's own and cannot be fetched again")
    func webOnly() throws {
        let context = try context()
        _ = try value(context, "new Response('blob:https://a.example/1', '\(Self.vtt)').text();")
        _ = try value(context, "new Response('', '\(Self.vtt)').text();")
        #expect(try noted(context).isEmpty)
    }

    @Test("A file read as bytes is looked at too")
    func arrayBuffer() throws {
        let context = try context()
        _ = try value(context, "new Response('https://cdn.example/b.vtt', '\(Self.vtt)').arrayBuffer();")
        #expect(try noted(context) == ["vtt https://cdn.example/b.vtt"])
    }

    @Test("XMLHttpRequest: noted once the load is done, once however often the page reads it, again for a new body")
    func xhr() throws {
        let context = try context()
        _ = try value(
            context,
            """
            var loading = new XHR('https://cdn.example/x.vtt', '\(Self.vtt)', 3); loading.responseText;
            var x = new XHR('https://cdn.example/x.vtt', '\(Self.vtt)', 4);
            x.responseText; x.responseText; x.response;
            """)
        #expect(try noted(context) == ["vtt https://cdn.example/x.vtt"])
        _ = try value(
            context,
            "x._url = 'https://cdn.example/y.srt'; x._body = '1\\n00:00:01,000 --> 00:00:02,000\\nB'; x.response;")
        #expect(try noted(context) == ["vtt https://cdn.example/x.vtt", "srt https://cdn.example/y.srt"])
        #expect(try value(context, "x.reads").toInt32() == 2, "the page's own getter must still run for each read")
    }

    @Test("The replacements look like WebKit's and show no source")
    func shapes() throws {
        let context = try context()
        #expect(
            try value(context, "Response.prototype.text.name + Response.prototype.text.length").toString() == "text0")
        #expect(try !value(context, "'prototype' in Response.prototype.text").toBool())
        let descriptor = "Object.getOwnPropertyDescriptor(XHR.prototype, 'responseText')"
        #expect(try value(context, "\(descriptor).get.name").toString() == "get responseText")
        for reader in ["Response.prototype.text", "\(descriptor).get"] {
            #expect(
                try value(context, "Function.prototype.toString.call(\(reader)).indexOf('[native code]') > 0").toBool(),
                "\(reader)")
        }
        #expect(
            try value(context, "\(descriptor).enumerable && \(descriptor).configurable && !\(descriptor).set").toBool())
    }

    /// docs/bugs/2026-12-17-fetched-subtitle-hooks-on-every-page.md: the shim took the hook at
    /// document start in every frame, and every page found `text`, `arrayBuffer`, `responseText`
    /// and `response` replaced. Taken, it replaces nothing until the frame has a video.
    @Test("Taken at document start, the hook replaces no reader until it is installed")
    func nothingBeforeInstall() throws {
        let context = try context(install: false)
        let readers = [
            "Response.prototype.text", "Response.prototype.arrayBuffer",
            "Object.getOwnPropertyDescriptor(XHR.prototype, 'responseText').get",
            "Object.getOwnPropertyDescriptor(XHR.prototype, 'response').get",
        ]
        _ = try value(context, "var before = [\(readers.joined(separator: ", "))];")
        for (index, reader) in readers.enumerated() {
            #expect(try value(context, "before[\(index)] === \(reader)").toBool(), "\(reader) replaced before install")
        }
        _ = try value(context, "new Response('https://cdn.example/f.vtt', '\(Self.vtt)').text(); install();")
        #expect(try noted(context).isEmpty, "a file read before install is not seen")
        for (index, reader) in readers.enumerated() {
            #expect(try value(context, "before[\(index)] !== \(reader)").toBool(), "\(reader) not replaced by install")
        }
        _ = try value(context, "new Response('https://cdn.example/g.vtt', '\(Self.vtt)').text();")
        #expect(try noted(context) == ["vtt https://cdn.example/g.vtt"])
    }

    /// Installed late, the hook must not call what the page replaced since document start: a page
    /// that replaced `Reflect.apply` or `Promise.prototype.then` would otherwise be handed the
    /// hook's functions and the text it looks at.
    @Test("What the hook calls is taken at document start, not at install")
    func builtInsTakenEarly() throws {
        let context = try context(install: false)
        _ = try value(
            context,
            """
            var touched = [];
            [[Reflect, 'apply'], [Object, 'defineProperty'], [Object, 'getOwnPropertyDescriptor'],
             [Promise.prototype, 'then'], [String.prototype, 'slice'], [RegExp.prototype, 'test']].forEach(function(p) {
              var real = p[0][p[1]];
              p[0][p[1]] = function() { touched.push(p[1]); return real.apply(this, arguments); };
            });
            install();
            new Response('https://cdn.example/f.vtt', '\(Self.vtt)').text();
            new XHR('https://cdn.example/x.vtt', '\(Self.vtt)', 4).responseText;
            """)
        // The XHR read notes at once, the promise's reaction after the script.
        #expect(try noted(context) == ["vtt https://cdn.example/x.vtt", "vtt https://cdn.example/f.vtt"])
        #expect(try value(context, "touched.join(',')").toString() == "")
    }

    /// A page (or a player library) that wrapped a reader before the hook came keeps its wrapper:
    /// the hook wraps what is there at install, not the reader it saw at document start.
    @Test("A page's own reader, there before install, still runs under the hook")
    func wrapsThePagesReader() throws {
        let context = try context(install: false)
        _ = try value(
            context,
            """
            var pages = 0, real = Response.prototype.text;
            Response.prototype.text = function() { pages++; return real.apply(this, arguments); };
            install();
            new Response('https://cdn.example/f.vtt', '\(Self.vtt)').text();
            """)
        #expect(try value(context, "pages").toInt32() == 1)
        #expect(try noted(context) == ["vtt https://cdn.example/f.vtt"])
    }

    @Test("A page that changes RegExp.prototype.exec later never sees the text the hook looks at")
    func execTaken() throws {
        let context = try context()
        _ = try value(
            context,
            """
            var seen = 0; RegExp.prototype.exec = function() { seen++; return null; };
            new Response('https://cdn.example/f.vtt', '\(Self.vtt)').text();
            """)
        #expect(try value(context, "seen").toInt32() == 0)
        #expect(try noted(context) == ["vtt https://cdn.example/f.vtt"])
    }
}

/// When the hook goes in: once the frame has a video (`FetchedSubtitles.whenVideo`), so a frame
/// without one never has its readers replaced
/// (docs/bugs/2026-12-17-fetched-subtitle-hooks-on-every-page.md).
@Suite struct FetchedSubtitlesWhenVideoTests {
    private func context() throws -> JSContext {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            function Root() { this.listeners = []; }
            Root.prototype.addEventListener = function(type, f, capture) { this.listeners.push([type, f, capture]); };
            Root.prototype.fire = function(type, name) {
              var e = {type: type, target: {localName: name}};
              this.listeners.forEach(function(l) { if (l[0] === type) { l[1](e); } });
            };
            var doc = new Root(), shadow = new Root(), videos = [], armed = 0;
            var sweep = (\(FetchedSubtitles.whenVideo))(doc, function() { return videos; }, function() { armed++; });
            """)
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return context
    }

    private func armed(_ context: JSContext, after script: String) throws -> Int32 {
        context.evaluateScript(script)
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return try #require(context.evaluateScript("armed")).toInt32()
    }

    @Test("A frame with no video is never armed: an audio element, a sweep with nothing in it")
    func noVideo() throws {
        let context = try context()
        #expect(try armed(context, after: "doc.fire('loadstart', 'audio'); sweep([shadow]); sweep([]);") == 0)
    }

    @Test("A video's loadstart arms it once, caught on the way down at the document")
    func loadstart() throws {
        let context = try context()
        #expect(try armed(context, after: "doc.fire('loadstart', 'video'); doc.fire('loadstart', 'video');") == 1)
    }

    @Test("A video in a shadow root arms it once the sweep has reached the root")
    func shadowRoot() throws {
        let context = try context()
        #expect(try armed(context, after: "shadow.fire('loadstart', 'video');") == 0)
        #expect(try armed(context, after: "sweep([shadow]); shadow.fire('loadstart', 'video');") == 1)
    }

    @Test("A sweep that finds a video arms it, a video that has not loaded yet included")
    func sweepFindsOne() throws {
        let context = try context()
        #expect(try armed(context, after: "videos = [{}]; sweep([]); sweep([]);") == 1)
    }
}

/// The bridge's list of a frame's files.
@Suite struct FetchedSubtitlesListTests {
    private func keep(_ details: [String]) throws -> String {
        let context = try #require(JSContext())
        let calls = details.map { "list = keep(list, \(JavaScript.stringLiteral($0)));" }.joined(separator: "\n")
        let result = context.evaluateScript(
            """
            (function(){ var keep = \(FetchedSubtitles.keep), list = [];
            \(calls)
            return list.map(function(f) { return f.format + ' ' + f.src; }).join('|'); })()
            """)
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return result?.toString() ?? ""
    }

    @Test("A file fetched again moves to the end, the newest; the oldest go past the limit")
    func newestLast() throws {
        #expect(
            try keep(["vtt https://a.example/tr", "vtt https://a.example/en", "vtt https://a.example/tr"])
                == "vtt https://a.example/en|vtt https://a.example/tr")
        let many = (0..<12).map { "srt https://a.example/\($0)" }
        #expect(try keep(many).split(separator: "|").count == FetchedSubtitles.maximumFiles)
        #expect(try keep(many).hasSuffix("srt https://a.example/11"))
    }

    @Test("Anything but a format and an http(s) address is dropped")
    func refuses() throws {
        #expect(
            try keep([
                "ass https://a.example/x", "vtt javascript:alert(1)", "vtt", "",
                "vtt " + String(repeating: "a", count: 5000),
            ]).isEmpty)
    }
}

@Suite struct FetchedSubtitlesLanguageTests {
    @Test(
        "The language an address names, from a query value or the file name's last word",
        arguments: [
            ("https://cdn.example/subs/film_tr.vtt", "tr"),
            ("https://cdn.example/en.vtt", "en"),
            ("https://cdn.example/subs-eng.srt", "en"),
            ("https://cdn.example/s/tok", ""),
            ("https://cdn.example/sub?id=9&lang=de-DE", "de"),
            ("https://cdn.example/s/9f8e7d6c5b4a", ""),
            ("https://cdn.example/subtitle.vtt", ""),
            ("https://cdn.example/a/b/c?token=xyz", ""),
            ("https://cdn.example/12.vtt", ""),
        ])
    func language(address: String, expected: String) throws {
        #expect(FetchedSubtitles.language(of: try #require(URL(string: address))) == expected)
    }
}

/// What the native player is offered.
@Suite struct FetchedSubtitleTracksTests {
    private func decode(_ json: String) throws -> PageVideo {
        try JSONDecoder().decode(PageVideo.self, from: Data(json.utf8))
    }

    @Test("A video without a subtitle track of its own gets the files its frame fetched, the newest to start with")
    func offered() throws {
        let video = try decode(
            #"{"id":"1","src":"https://a.example/v.mp4","tracks":[{"kind":"captions"}],"fetched":[{"src":"https://a.example/en.vtt","format":"vtt"},{"src":"https://a.example/s/tok","format":"vtt"}]}"#
        )
        // The empty, label-less captions track the film site's player keeps showing has no cues and no file.
        #expect(video.subtitleTracks.map(\.src) == ["https://a.example/en.vtt", "https://a.example/s/tok"])
        #expect(video.subtitleTracks.allSatisfy { $0.isFetched })
        #expect(video.subtitleTracks.map(\.language) == ["en", ""])
        #expect(
            video.startingSubtitles(captionsAlwaysOn: false, preferredLanguages: [], remembered: nil, shownOnBegin: nil)
                == 1)
    }

    @Test("A page that also gives the video a track of its own shows each subtitle once: the fetched files stay out")
    func neverTwice() throws {
        let video = try decode(
            #"{"id":"1","src":"https://a.example/v.mp4","tracks":[{"kind":"subtitles","label":"Türkçe","src":"blob:https://a.example/1","cues":[{"start":1,"end":2,"text":"Merhaba"}]}],"fetched":[{"src":"https://a.example/tr.vtt","format":"vtt"}]}"#
        )
        #expect(video.subtitleTracks.count == 1)
        #expect(!video.subtitleTracks[0].isFetched)
    }

    @Test("The viewer's remembered Off wins over the page's fetched file")
    func rememberedOff() throws {
        let video = try decode(
            #"{"id":"1","src":"https://a.example/v.mp4","fetched":[{"src":"https://a.example/tr.vtt","format":"vtt"}]}"#
        )
        #expect(
            video.startingSubtitles(
                captionsAlwaysOn: false, preferredLanguages: [], remembered: .off, shownOnBegin: nil)
                == nil)
    }

    @Test("A page's JSON cannot mark its own track as a fetched file")
    func notFromJSON() throws {
        let video = try decode(
            #"{"id":"1","src":"https://a.example/v.mp4","tracks":[{"kind":"subtitles","src":"https://a.example/a.vtt","isFetched":true,"fetched":true}]}"#
        )
        #expect(video.subtitleTracks.map(\.isFetched) == [false])
    }
}
