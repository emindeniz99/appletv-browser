//
//  FramedFullScreenTests.swift
//  BrowserCoreTests
//
//  A page that wraps another site's player frame asks full screen for the wrapper; the video is in
//  the frame, out of the page's reach. The bridge names the frames inside the wrapper
//  (`PageFunctions.fullscreenFrames`), and the browser asks them for their video
//  (`FullScreenRequest.framePaths`). Before, the request found no video, or the document's first
//  one, which on such a page is anything but the film, and the native player never opened
//  (docs/research/2026-12-13-tracked-sources.md, item 2).
//

import BrowserCore
import Foundation
import JavaScriptCore
import Testing

@Suite struct FullscreenFramesScriptTests {
    /// Stand-in elements: `el(tag, children, box)`; a frame gets a window whose path the
    /// stand-in `framePath` answers from `paths`.
    private func run(_ body: String) throws -> String {
        let context = try #require(JSContext())
        let result = context.evaluateScript(
            """
            (function(){
              var paths = new Map();
              function framePath(w) { return paths.get(w) || ''; }
              function el(tag, children, box, path) {
                var e = {tagName: tag, children: children || [], shadowRoot: null,
                         getBoundingClientRect: function() { return box || {width: 0, height: 0}; }};
                if (tag === 'IFRAME' || tag === 'FRAME') { e.contentWindow = {}; paths.set(e.contentWindow, path); }
                e.querySelectorAll = function(selector) {
                  var tags = selector.split(',').map(function(s) { return s.trim().toUpperCase(); }), out = [];
                  (function walk(list) {
                    list.forEach(function(c) {
                      if (tags.indexOf('*') >= 0 || tags.indexOf(c.tagName) >= 0) { out.push(c); }
                      walk(c.children);
                    });
                  })(e.children);
                  return out;
                };
                e.nodeType = 1;
                return e;
              }
              var find = \(PageFunctions.fullscreenFrames);
              \(body)
            })()
            """)
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return result?.toString() ?? ""
    }

    @Test("A wrapper with no video names its frames, the largest first, so the player frame comes before an ad's")
    func wrapperNamesItsFrames() throws {
        let answer = try run(
            """
            var ad = el('IFRAME', [], {width: 300, height: 250}, '1');
            var player = el('IFRAME', [], {width: 1280, height: 720}, '0');
            var wrap = el('DIV', [el('DIV', [ad]), player]);
            return find(wrap, framePath).join();
            """)
        #expect(answer == "0,1")
    }

    @Test("An element that holds a video names no frame: the video is the request's, as before")
    func videoWins() throws {
        let answer = try run(
            """
            var wrap = el('DIV', [el('VIDEO'), el('IFRAME', [], {width: 1280, height: 720}, '0')]);
            return String(find(wrap, framePath).length);
            """)
        #expect(answer == "0")
    }

    @Test("A request on the frame element itself names that frame")
    func frameItself() throws {
        #expect(try run("return find(el('IFRAME', [], {width: 10, height: 10}, '2.1'), framePath).join();") == "2.1")
    }

    @Test("A frame in the wrapper's shadow root counts; one whose place is unknown does not")
    func shadowRootsAndUnknownPlaces() throws {
        let answer = try run(
            """
            var wrap = el('DIV', [el('IFRAME', [], {width: 50, height: 50}, '-1')]);
            wrap.shadowRoot = el('#root', [el('IFRAME', [], {width: 640, height: 360}, '3')]);
            wrap.shadowRoot.nodeType = 11;
            wrap.tagName = 'DIV';
            return find(wrap, framePath).join();
            """)
        #expect(answer == "3")
    }

    @Test("No more than the maximum frames are named")
    func capped() throws {
        let answer = try run(
            """
            var list = [];
            for (var i = 0; i < 20; i++) { list.push(el('IFRAME', [], {width: 10 + i, height: 10}, String(i))); }
            return String(find(el('DIV', list), framePath).length);
            """)
        #expect(answer == String(PageFunctions.maximumFullscreenFrames))
    }
}

@Suite struct FramedRequestMessageTests {
    @Test("The frames message gives the paths; a video's message is not one")
    func decodes() {
        #expect(FullScreenRequest.framePaths(message: #"{"via":"element","frames":["0","1.2"]}"#) == ["0", "1.2"])
        #expect(
            FullScreenRequest.framePaths(message: #"{"via":"element","id":"1","src":"https://a.example/v.mp4"}"#) == nil
        )
        #expect(FullScreenRequest.of(message: #"{"via":"element","frames":["0"]}"#) == .element)
    }

    @Test("A path is pasted into a frame's script, so only frame indexes pass")
    func refusesOtherText() {
        #expect(FullScreenRequest.framePaths(message: #"{"frames":["0');alert(1);('","",".1"]}"#) == nil)
        #expect(FullScreenRequest.framePaths(message: #"{"frames":["x","2"]}"#) == ["2"])
        let many = (0..<30).map { "\"\($0)\"" }.joined(separator: ",")
        #expect(
            FullScreenRequest.framePaths(message: "{\"frames\":[\(many)]}")?.count
                == PageFunctions.maximumFullscreenFrames)
    }

    @Test("A frame inside a named frame counts, a sibling with a longer number does not")
    func nested() {
        #expect(FullScreenRequest.frame("1", isIn: ["1"]))
        #expect(FullScreenRequest.frame("1.0.2", isIn: ["1"]))
        #expect(!FullScreenRequest.frame("10", isIn: ["1"]))
        #expect(!FullScreenRequest.frame("2", isIn: ["1", "0.1"]))
    }
}

/// The bridge's side: an element request on a wrapper posts the frames and never falls back to
/// the document's first video (an unrelated preview on a film site's page).
@Suite struct FramedRequestBridgeTests {
    private func run(_ body: String) throws -> String {
        let context = try #require(JSContext())
        let result = context.evaluateScript(
            """
            (function(){
              var listeners = {}, posted = [];
              var win = {addEventListener: function(type, f, capture) { if (capture) { listeners[type] = f; } }};
              var wrapper = {name: 'wrapper'}, player = {name: 'player'}, preview = {name: 'preview', tagName: 'VIDEO'};
              function post(v, via) { posted.push(v.name + ':' + via); }
              function find(el) { return preview; }
              function framed(el) { if (el !== wrapper) { return false; } posted.push('frames'); return true; }
              (\(PageFunctions.videoRequests))(win, 'ch', post, find, new WeakSet(), framed, null);
              function tell(target, kind) {
                var cancelled = false;
                listeners['ch' + kind]({composedPath: function() { return [target]; }, target: target,
                  stopImmediatePropagation: function() {}, preventDefault: function() { cancelled = true; }});
                return cancelled;
              }
              \(body)
            })()
            """)
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return result?.toString() ?? ""
    }

    @Test("A wrapper's request posts its frames, not the page's preview, and counts as answered")
    func wrapperPostsFrames() throws {
        #expect(
            try run("var answered = tell(wrapper, 'element'); return posted.join() + '|' + answered;") == "frames|true")
    }

    @Test("Any other element's request posts its video as before")
    func otherElement() throws {
        #expect(try run("tell(player, 'element'); return posted.join();") == "preview:element")
    }
}
