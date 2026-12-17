//
//  PageWorldScriptsTests.swift
//  BrowserCoreTests
//
//  Every built-in the browser's page-world scripts replace is one a page can tell from WebKit's
//  (its source shows through `Function.prototype.toString`), so each needs a reason. On 2026-12-16
//  the fetched-subtitles hook replaced four readers in every frame of every page, and only a UI
//  test the merge gate does not run noticed
//  (docs/bugs/2026-12-17-fetched-subtitle-hooks-on-every-page.md). These tests run the exact text
//  the app injects (`PageWorldScripts`) in JavaScriptCore against stand-ins of WebKit's
//  prototypes, list every function that is not the one it was before, and hold that list to
//  `allowed`: a new replacement, or an allowed one that is gone, fails here, at the gate.
//
//  What a page can read of each replacement is held here too. Until 2026-12-18 each one's source
//  showed through `Function.prototype.toString`, a fixed text that names this browser once the
//  repository is public, and a page's media session handler found the chain's own function as its
//  `caller` (docs/bugs/2026-11-21-video-bridge-names-identify-browser.md). So every replacement
//  must read as native code, a call that WebKit would refuse must throw with no frame of the
//  browser's script in its stack, and a page function the scripts run must find neither a frame of
//  theirs nor a `caller`. A new replacement written any other way than through
//  `PageFunctions.replaceBuiltIn` fails these.
//

import Foundation
import JavaScriptCore
import Testing

@testable import BrowserCore

@Suite struct PageWorldScriptsTests {
    /// What the page-world scripts may replace at document start, each with why it must be in the
    /// page's world. Names as `/browser-names` gives them (and `PageIsolationTests.videoShim`).
    static let allowed: [String: String] = [
        "HTMLVideoElement.prototype.webkitEnterFullscreen":
            "a page's own video full-screen call must open the native player; tvOS WebKit has none",
        "HTMLVideoElement.prototype.webkitEnterFullScreen": "the same call under its older spelling",
        "HTMLVideoElement.prototype.webkitSupportsFullscreen (get)":
            "WebKit's answers false for a video with no source yet, and players then hide their button",
        "HTMLVideoElement.prototype.webkitDisplayingFullscreen (get)":
            "the page must believe its video is full screen while the native player shows it",
        "HTMLVideoElement.prototype.webkitPresentationMode (get)":
            "says 'fullscreen' while the native player shows the video, as the getter above",
        "Element.prototype.requestFullscreen": "a player's own full-screen button must reach the native player",
        "Element.prototype.webkitRequestFullscreen": "the same request under WebKit's prefix",
        "Element.prototype.webkitRequestFullScreen": "the same request under the older prefixed spelling",
        "MediaSession.prototype.setActionHandler":
            "Play/Pause on the remote reaches the page's own media session handlers through it",
        "Document.prototype.fullscreenEnabled (get)":
            "Full Screen Like an iPhone: false, so a player adds its subtitles as a track",
        "Document.prototype.webkitFullscreenEnabled (get)": "Full Screen Like an iPhone, the prefixed getter",
    ]

    /// What the fetched-subtitles hook replaces, only once the frame has a video
    /// (`FetchedSubtitles.whenVideo`).
    static let readersWithAVideo: [String: String] = [
        "Response.prototype.text": "a subtitle file a player reads and draws itself is offered to the native player",
        "Response.prototype.arrayBuffer": "the same file read as bytes",
        "XMLHttpRequest.prototype.responseText (get)": "the same file read through XMLHttpRequest",
        "XMLHttpRequest.prototype.response (get)": "the same, through `response`",
    ]

    private static let channel = "wbtestchannel"

    /// Stand-ins for the WebKit surface the scripts touch, with the members tvOS 27 WebKit has, and
    /// a list of every function reachable the way `/browser-names` looks (each global's own
    /// properties and its prototype's, `window`'s, and the media session's).
    private static let standIns = """
        var window = this;
        (function() {
          var listeners = new WeakMap();
          function EventTarget() {}
          EventTarget.prototype.addEventListener = function(type, f, capture) {
            var all = listeners.get(this) || []; all.push([type, f]); listeners.set(this, all);
          };
          EventTarget.prototype.dispatchEvent = function(e) {
            var self = this;
            (listeners.get(this) || []).slice().forEach(function(l) {
              if (l[0] === e.type && !e.stopped) { l[1].call(self, e); }
            });
            return !e.defaultPrevented;
          };
          function Event(type, init) { this.type = type; this.cancelable = !!(init && init.cancelable); }
          Event.prototype.preventDefault = function() { if (this.cancelable) { this.defaultPrevented = true; } };
          Event.prototype.stopImmediatePropagation = function() { this.stopped = true; };
          function CustomEvent(type, init) { Event.call(this, type, init); this.detail = init && init.detail; }
          CustomEvent.prototype = Object.create(Event.prototype);
          function TextDecoder() {}
          TextDecoder.prototype.decode = function(bytes) { return String.fromCharCode.apply(null, bytes); };
          function DOMException() {}
          // WebKit's own methods and getters throw for a receiver of the wrong kind; these throw for
          // any object their constructor did not make.
          var made = new WeakSet();
          function brand(self) { if (!made.has(self)) { throw new TypeError('Illegal invocation'); } }
          function define(proto, methods, getters) {
            (methods || []).forEach(function(name) { proto[name] = function() { brand(this); }; });
            (getters || []).forEach(function(name) {
              Object.defineProperty(proto, name, {get: function() { brand(this); }, enumerable: true, configurable: true});
            });
          }
          function Response() { made.add(this); }
          define(Response.prototype, ['text', 'arrayBuffer', 'json', 'blob'], ['url', 'status']);
          function XMLHttpRequest() { made.add(this); }
          define(XMLHttpRequest.prototype, ['open', 'send'], ['responseText', 'response', 'readyState', 'responseURL']);
          function Element() { made.add(this); }
          define(Element.prototype, ['requestFullscreen', 'webkitRequestFullscreen', 'webkitRequestFullScreen'], ['tagName']);
          function HTMLVideoElement() { made.add(this); }
          define(HTMLVideoElement.prototype, ['webkitEnterFullscreen', 'webkitEnterFullScreen', 'webkitExitFullscreen'],
            ['webkitSupportsFullscreen', 'webkitDisplayingFullscreen', 'webkitPresentationMode', 'videoWidth']);
          function Document() { made.add(this); }
          define(Document.prototype, ['exitFullscreen', 'webkitExitFullscreen'],
            ['fullscreenEnabled', 'webkitFullscreenEnabled', 'fullscreenElement', 'webkitFullscreenElement']);
          function MediaSession() { made.add(this); }
          define(MediaSession.prototype, ['setActionHandler', 'setPositionState']);
          var standIns = {EventTarget: EventTarget, Event: Event, CustomEvent: CustomEvent, DOMException: DOMException,
            Response: Response, XMLHttpRequest: XMLHttpRequest, Element: Element, HTMLVideoElement: HTMLVideoElement,
            Document: Document, MediaSession: MediaSession, navigator: {mediaSession: new MediaSession()},
            queueMicrotask: function(f) { Promise.resolve().then(f); }};
          if (typeof window.TextDecoder !== 'function') { standIns.TextDecoder = TextDecoder; }
          Object.keys(standIns).forEach(function(name) {
            Object.defineProperty(window, name, {value: standIns[name], writable: true, configurable: true});
          });
        })();
        function snapshot() {
          var fns = {}, own = Object.getOwnPropertyNames, describe = Object.getOwnPropertyDescriptor;
          function scan(o, label) {
            own(o).forEach(function(k) {
              var d = describe(o, k);
              if (!d) { return; }
              [['value', ''], ['get', ' (get)'], ['set', ' (set)']].forEach(function(p) {
                if (typeof d[p[0]] === 'function') { fns[label + '.' + k + p[1]] = d[p[0]]; }
              });
            });
          }
          own(window).forEach(function(n) {
            var d = describe(window, n), c = d && d.value;
            if (!c || c === window || (typeof c !== 'function' && typeof c !== 'object')) { return; }
            scan(c, n);
            if (c.prototype && (typeof c.prototype === 'object' || typeof c.prototype === 'function')) {
              scan(c.prototype, n + '.prototype');
            }
          });
          scan(window, 'window');
          scan(navigator.mediaSession, 'navigator.mediaSession');
          return {fns: fns, names: own(window)};
        }
        // The functions in `b` that are not the ones in `a`, by the name `snapshot` gives them.
        function replacedFunctions(a, b) {
          var out = {};
          Object.keys(b.fns).forEach(function(k) { if (a.fns[k] !== b.fns[k]) { out[k] = b.fns[k]; } });
          return out;
        }
        function changes(a, b) {
          var out = [];
          Object.keys(b.fns).forEach(function(k) { if (a.fns[k] !== b.fns[k]) { out.push(k); } });
          Object.keys(a.fns).forEach(function(k) { if (!(k in b.fns)) { out.push(k + ' (removed)'); } });
          b.names.forEach(function(n) { if (a.names.indexOf(n) < 0) { out.push('window.' + n + ' (added)'); } });
          return out.sort().join('|');
        }
        var before = null, after = null;
        """

    /// Where the stack frames of the browser's scripts point: WebKit names a user script's frames
    /// `user-script:<n>`.
    private static let scriptURL = URL(string: "user-script:1")

    /// A context with the stand-ins in which `scripts` ran at document start, as WebKit runs them,
    /// with `before` the snapshot from before them.
    private func started(_ scripts: [String]) throws -> JSContext {
        let context = try #require(JSContext())
        context.evaluateScript(Self.standIns)
        context.evaluateScript("before = snapshot();")
        for script in scripts { context.evaluateScript(script, withSourceURL: Self.scriptURL) }
        #expect(context.exception == nil, "a script threw: \(String(describing: context.exception))")
        return context
    }

    /// The functions that changed after `scripts` ran at document start, and after `then` too.
    private func replaced(by scripts: [String], then: String? = nil) throws -> (start: Set<String>, later: Set<String>)
    {
        let context = try started(scripts)
        let start = try #require(context.evaluateScript("changes(before, snapshot())")).toString() ?? ""
        var later = start
        if let then {
            context.evaluateScript(then)
            #expect(context.exception == nil, "threw: \(String(describing: context.exception))")
            later = try #require(context.evaluateScript("changes(before, snapshot())")).toString() ?? ""
        }
        func set(_ text: String) -> Set<String> { Set(text.split(separator: "|").map(String.init)) }
        return (set(start), set(later))
    }

    private static func shim(sessionChain: Bool = true, webKitFullscreen: Bool = false) -> String {
        PageWorldScripts.videoShim(channel: channel, sessionChain: sessionChain, webKitFullscreen: webKitFullscreen)
    }

    @Test("At document start the page-world scripts replace exactly the allowed built-ins, and add no name")
    func documentStart() throws {
        let found = try replaced(by: [Self.shim(), PageWorldScripts.iPhoneFullScreen]).start
        #expect(
            found.subtracting(Self.allowed.keys).sorted() == [],
            "replaced with no reason on the allowed list: a page can tell each from WebKit's")
        #expect(
            Set(Self.allowed.keys).subtracting(found).sorted() == [],
            "allowed but no longer replaced: take it off the list")
    }

    @Test(
        "Every other setup replaces only allowed built-ins",
        arguments: [(true, true, false), (false, true, false), (true, false, false), (true, true, true)])
    func otherSetups(sessionChain: Bool, iPhone: Bool, webKitFullscreen: Bool) throws {
        let scripts =
            [Self.shim(sessionChain: sessionChain, webKitFullscreen: webKitFullscreen)]
            + (iPhone ? [PageWorldScripts.iPhoneFullScreen] : [])
        let found = try replaced(by: scripts).start
        #expect(found.subtracting(Self.allowed.keys).sorted() == [])
    }

    /// What a page reads of every replacement, document start's and the readers' with a video: as
    /// `"<name> | <text through Function.prototype.toString> | <a call on a wrong receiver>"`.
    private func pageView() throws -> [String] {
        let video = "EventTarget.prototype.dispatchEvent.call(window, new Event('\(Self.channel)subtitle-hook'));"
        let context = try started([Self.shim(), PageWorldScripts.iPhoneFullScreen])
        context.evaluateScript(video, withSourceURL: Self.scriptURL)
        let script = """
            (function() {
              var found = replacedFunctions(before, snapshot()), toString = Function.prototype.toString, out = [];
              Object.keys(found).sort().forEach(function(name) {
                var f = found[name], call;
                try { f.call({}); call = 'returned'; } catch (e) { call = e.name + ' ' + String(e.stack); }
                out.push(name + ' | ' + toString.call(f) + ' | ' + call);
              });
              return JSON.stringify(out);
            })()
            """
        let json = try #require(
            context.evaluateScript(script, withSourceURL: URL(string: "https://page.example/a.js"))
        ).toString()
        #expect(context.exception == nil, "threw: \(String(describing: context.exception))")
        return try JSONDecoder().decode([String].self, from: Data((json ?? "[]").utf8))
    }

    @Test("No replacement shows its source: a page reads native code, as for any proxy of WebKit's")
    func noSource() throws {
        let view = try pageView()
        #expect(view.count == Self.allowed.count + Self.readersWithAVideo.count)
        let native = /^function [^(]*\(\) \{\s+\[native code\]\s+\}$/
        for line in view {
            let parts = line.components(separatedBy: " | ")
            #expect(parts.count == 3 && parts[1].wholeMatch(of: native) != nil, "a page reads its source: \(line)")
        }
    }

    @Test("A call WebKit would refuse throws from WebKit's own, with no frame of the browser's script")
    func refusedCalls() throws {
        for line in try pageView() {
            let parts = line.components(separatedBy: " | ")
            #expect(parts.count == 3 && parts[2].hasPrefix("TypeError"), "WebKit's own would throw: \(line)")
            #expect(!line.contains("user-script"), "the stack names the browser's script: \(line)")
        }
    }

    @Test("A page's media session handler the chain runs finds no frame of the browser's and no caller")
    func handlerSeesNoCaller() throws {
        // Before 2026-12-18 the handler's `caller` was the chain's own function, which gave a page
        // its source.
        let context = try started([Self.shim(), PageWorldScripts.iPhoneFullScreen])
        let page = URL(string: "https://page.example/a.js")
        context.evaluateScript(
            """
            var seen = null;
            function pageHandler() {
              seen = (pageHandler.caller === null ? 'null' : String(pageHandler.caller)) + ' | ' + new Error().stack;
            }
            navigator.mediaSession.setActionHandler('play', pageHandler);
            """, withSourceURL: page)
        context.evaluateScript(
            "EventTarget.prototype.dispatchEvent.call(window, new Event('\(Self.channel)session.run.play'));",
            withSourceURL: Self.scriptURL)
        let seen = try #require(context.evaluateScript("seen", withSourceURL: page)).toString() ?? ""
        #expect(context.exception == nil, "threw: \(String(describing: context.exception))")
        #expect(seen.hasPrefix("null | "), "the handler did not run, or found a caller: \(seen)")
        #expect(!seen.contains("user-script"), "the handler's stack names the browser's script: \(seen)")
    }

    @Test("Once the bridge says the frame has a video, the subtitle readers come on top, and nothing else")
    func withAVideo() throws {
        let video = "EventTarget.prototype.dispatchEvent.call(window, new Event('\(Self.channel)subtitle-hook'));"
        let found = try replaced(by: [Self.shim(), PageWorldScripts.iPhoneFullScreen], then: video)
        #expect(found.start.isDisjoint(with: Self.readersWithAVideo.keys), "the readers were replaced before a video")
        #expect(found.later == Set(Self.allowed.keys).union(Self.readersWithAVideo.keys))
    }
}
