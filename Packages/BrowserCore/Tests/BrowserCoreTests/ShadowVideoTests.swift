import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// Players built as web components keep their `<video>` in a shadow root, where the document's
/// `querySelectorAll` does not look and its media events, which are not composed, do not reach. On
/// the Internet Archive Play Video found no video and a started film never opened
/// (docs/bugs/2026-12-06-play-video-misses-internet-archive-player.md). These run the video
/// functions in JavaScriptCore against a stand-in DOM whose `querySelectorAll` stops at shadow
/// roots, as the real one does, and whose events stop at the shadow root they start in.
@Suite struct ShadowVideoTests {
    /// `el(tag, name, children, shadow)`: an element; `shadow` is `{mode, children}` for a shadow
    /// root, which `shadowRoot` answers. `slot(el)` puts `el`, a light child, under a shadow root's
    /// slot for events. `fire(type, target)` dispatches a non-composed event the way the DOM does:
    /// capturing listeners from the target's tree scope up, stopping at the first shadow root.
    private let setup = """
        var listeners = [];
        function scope(node) {
          node.querySelectorAll = function(sel) {
            var out = [];
            (function walk(n) {
              n.children.forEach(function(c) { if (sel === '*' || c.tagName === sel.toUpperCase()) { out.push(c); } walk(c); });
            })(node);
            return out;
          };
          node.addEventListener = function(type, f) { listeners.push({node: node, type: type, f: f}); };
          node.getRootNode = function() { var n = node; while (n.parentNode) { n = n.parentNode; } return n; };
          return node;
        }
        function el(tag, name, children, shadow) {
          var e = scope({tagName: tag, nodeType: 1, name: name, id: '', className: '', children: children || [],
                         parentElement: null, parentNode: null, getAttribute: function() { return null; }});
          e.children.forEach(function(c) { c.parentElement = e; c.parentNode = e; });
          if (shadow) {
            var root = scope({nodeType: 11, mode: shadow.mode, host: e, children: shadow.children || [], parentNode: null});
            root.children.forEach(function(c) { c.parentElement = null; c.parentNode = root; });
            e.shadowRoot = root;
          }
          return e;
        }
        function doc(children) {
          var d = scope({nodeType: 9, tagName: undefined, children: children, parentNode: null});
          children.forEach(function(c) { c.parentNode = d; });
          return d;
        }
        // The event path of a non-composed event: up through parents, into a slot's shadow root for
        // a slotted node, and ending at the shadow root it started in.
        function fire(type, target) {
          var path = [], n = target, start = target.getRootNode();
          while (n) {
            path.push(n);
            if (n.slottedInto) { path.push(n.slottedInto); }
            if (n.nodeType === 11) { if (n === start) { break; } n = n.host; continue; }
            n = n.parentNode;
          }
          path.reverse().forEach(function(node) {
            listeners.forEach(function(l) { if (l.node === node && l.type === type) { l.f({target: target}); } });
          });
        }
        var deepVideos = \(PageFunctions.deepVideos), shadowRoots = \(PageFunctions.shadowRoots);
        function names(list) { return list.map(function(v) { return v.name; }).join(','); }
        """

    private func run(_ script: String) throws -> String {
        let context = try #require(JSContext())
        context.evaluateScript(setup)
        let value = context.evaluateScript(script)
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return value?.toString() ?? ""
    }

    /// The Internet Archive's shape: a `<play-av>` element whose open shadow root holds JW
    /// Player's video, plus a light-DOM video elsewhere on the page.
    private let archive = """
        var film = el('VIDEO', 'film'), trailer = el('VIDEO', 'trailer');
        var player = el('PLAY-AV', 'player', [], {mode: 'open', children: [el('DIV', 'jw', [el('DIV', 'media', [film])])]});
        var d = doc([el('HTML', 'html', [el('BODY', 'body', [player, trailer])])]);
        """

    @Test("The document's query misses the film in a web component's shadow root; the deep one finds it")
    func findsTheShadowFilm() throws {
        let light = archive + "names(d.querySelectorAll('video'))"
        #expect(try run(light) == "trailer", "the stand-in DOM is not the real one")
        #expect(try run(archive + "names(deepVideos(d))") == "trailer,film")
    }

    @Test("Nested components, closed roots this world can read, and a host's own root are all walked")
    func nestedAndClosed() throws {
        let page = """
            var inner = el('VIDEO', 'inner');
            var film = el('X-FILM', 'xfilm', [], {mode: 'closed', children: [inner]});
            var shell = el('X-SHELL', 'shell', [], {mode: 'open', children: [el('SECTION', 'section', [film])]});
            var d = doc([el('BODY', 'body', [shell])]);
            """
        #expect(try run(page + "names(deepVideos(d))") == "inner")
        // From the outer host itself, as a full-screen request on the component asks.
        #expect(try run(page + "names(deepVideos(shell))") == "inner")
        #expect(try run(page + "shadowRoots(d).length") == "2")
    }

    @Test("The user agent's own roots inside a video or a field are not page content and are not entered")
    func userAgentRootsAreSkipped() throws {
        // In the world that reads closed roots, `<video>` answers its controls' root and `<input>`
        // its text box's; a page cannot attach a root to either, so neither is a player's.
        let page = """
            var v = el('VIDEO', 'v', [], {mode: 'closed', children: [el('VIDEO', 'fake')]});
            var field = el('INPUT', 'field', [], {mode: 'closed', children: [el('VIDEO', 'fake2')]});
            var d = doc([el('BODY', 'body', [v, field])]);
            """
        #expect(try run(page + "names(deepVideos(d))") == "v")
    }

    @Test("A full-screen request on the component, or from its control, means the film inside it")
    func fullscreenThroughTheHost() throws {
        let control = """
            var pick = \(PageFunctions.fullscreenVideo);
            var button = el('BUTTON', 'full'), jw = player.shadowRoot.children[0];
            jw.children.push(button); button.parentElement = jw;
            """
        let page = archive + control
        // The page asked on the component; the trailer elsewhere must not win as the page's first.
        #expect(try run(page + "pick(player, null, d).name") == "film")
        // The page asked on the body, after a pointerdown on the control inside the shadow root.
        #expect(try run(page + "pick(d.children[0].children[0], button, d).name") == "film")
    }

    @Test("Select on a play control inside a component finds the component's one film")
    func selectInsideTheComponent() throws {
        let page = """
            var film = el('VIDEO', 'film');
            var play = el('BUTTON', 'play'); play.id = 'play';
            var box = el('DIV', 'box', [film, play]);
            var player = el('X-PLAYER', 'player', [], {mode: 'open', children: [box]});
            var d = doc([el('BODY', 'body', [player])]);
            var pick = \(PageFunctions.selectedVideo), looksLikePlay = \(PageFunctions.looksLikePlayControl);
            play.getAttribute = function() { return null; };
            """
        #expect(try run(page + "var r = pick(play, looksLikePlay); r.how + ':' + r.v.name") == "control:film")
        // The control sits beside the component that holds the film, as some players lay it out.
        let beside = """
            var film = el('VIDEO', 'film');
            var player = el('X-PLAYER', 'player', [], {mode: 'open', children: [film]});
            var play = el('BUTTON', 'play'); play.id = 'play';
            var box = el('DIV', 'box', [player, play]);
            var d = doc([el('BODY', 'body', [box])]);
            var pick = \(PageFunctions.selectedVideo), looksLikePlay = \(PageFunctions.looksLikePlayControl);
            """
        #expect(try run(beside + "var r = pick(play, looksLikePlay); r.how + ':' + r.v.name") == "control:film")
    }

    @Test("An ad player's names count above the shadow root, on the component that holds it")
    func adNamesAboveTheRoot() throws {
        let page = """
            var ad = el('VIDEO', 'ad');
            var host = el('X-PLAYER', 'host', [], {mode: 'open', children: [ad]}); host.className = 'jw-flag-ads';
            var d = doc([el('BODY', 'body', [host])]);
            """
        #expect(try run(page + "(\(PageFunctions.looksLikeAdVideo))(ad)") == "true")
    }

    /// The start reports for When You Start a Video, with the browser's sweep handing each shadow
    /// root to `watch`.
    private let starts = """
        var sent = [];
        var watch = (\(PageFunctions.startedVideos))(d, function(v) { return v.name; }, function() { return false; },
          function() { return false; }, function(m) { sent.push(m.id + ':' + m.event); });
        film.getBoundingClientRect = function() { return {width: 960, height: 540}; };
        """

    @Test("A start inside a shadow root is unheard at the document until the root itself is listened to")
    func startInAShadowRoot() throws {
        let unheard = archive + starts + "fire('play', film); sent.join()"
        #expect(try run(unheard) == "", "the stand-in events cross the root")
        let sweep = "shadowRoots(d).forEach(watch);"
        let watched = archive + starts + sweep + "fire('play', film); fire('playing', film); sent.join()"
        #expect(try run(watched) == "film:play,film:playing")
        // A second sweep finds the same root again and must not double every report.
        let twice = archive + starts + sweep + sweep + "fire('play', film); sent.join()"
        #expect(try run(twice) == "film:play")
    }

    /// Now Playing's media report (`PageFunctions.mediaEvents`, in `mediaState`), with the bridge's
    /// sweeps handing it each shadow root as they hand them to `startedVideos`.
    private let media = """
        var heard = [];
        var watchMedia = (\(PageFunctions.mediaEvents))(d, ['play', 'pause'], function(m, type) { heard.push(m.name + ':' + type); });
        """

    @Test("Now Playing hears a film in an open or a closed shadow root once the bridge hands it the root")
    func nowPlayingHearsTheShadowFilm() throws {
        // Until 2026-12-18 Now Playing listened at the document only, and a web component's film
        // never showed there (docs/bugs/2026-12-18-now-playing-misses-shadow-root-videos.md).
        let unheard = archive + media + "fire('play', film); fire('play', trailer); heard.join()"
        #expect(try run(unheard) == "trailer:play", "the stand-in events cross the root")
        let sweep = "shadowRoots(d).forEach(watchMedia); shadowRoots(d).forEach(watchMedia);"
        let heard = archive + media + sweep + "fire('play', film); fire('pause', film); heard.join()"
        #expect(try run(heard) == "film:play,film:pause")
        let closed = """
            var inner = el('VIDEO', 'inner');
            var shell = el('X-FILM', 'shell', [], {mode: 'closed', children: [inner]});
            var d = doc([el('BODY', 'body', [shell])]);
            """
        #expect(try run(closed + media + sweep + "fire('play', inner); heard.join()") == "inner:play")
    }

    @Test("Now Playing reports a light-DOM video slotted into a component once, at the document")
    func nowPlayingSlottedOnce() throws {
        let page = """
            var film = el('VIDEO', 'film');
            var slot = el('SLOT', 'slot');
            var player = el('X-PLAYER', 'player', [film], {mode: 'open', children: [slot]});
            film.slottedInto = player.shadowRoot;
            var d = doc([el('BODY', 'body', [player])]);
            """
        let played = page + media + "shadowRoots(d).forEach(watchMedia); fire('play', film); heard.join()"
        #expect(try run(played) == "film:play")
    }

    @Test("The phone's Now Playing finds and plays the film in a web component, as the native player does")
    func phoneFindsTheShadowFilm() throws {
        // The phone's script asked `document.querySelectorAll('video')` until 2026-12-18: it found the
        // paused trailer, or nothing, and Play on the phone missed the film.
        let videos = """
            [film, trailer].forEach(function(v, i) {
              v.paused = true; v.ended = false; v.readyState = 4; v.currentTime = i ? 3 : 42; v.duration = 600;
              v.playbackRate = 1; v.seekable = {length: 0};
              v.getBoundingClientRect = function() { return i ? {width: 320, height: 180} : {width: 960, height: 540}; };
              v.play = function() { this.paused = false; }; v.pause = function() { this.paused = true; };
            });
            var document = d;
            """
        let state = try run(archive + videos + PhoneMediaScript.state)
        #expect(MediaSeek.State(json: state)?.time == 42, "the phone chose another video: \(state)")
        #expect(try run(archive + videos + PhoneMediaScript.toggle + "\nString(film.paused)") == "false")
    }

    @Test("A light-DOM video slotted into a component is reported once, at the document")
    func slottedVideoOnce() throws {
        let page = """
            var film = el('VIDEO', 'film');
            var slot = el('SLOT', 'slot');
            var player = el('X-PLAYER', 'player', [film], {mode: 'open', children: [slot]});
            film.slottedInto = player.shadowRoot;
            var d = doc([el('BODY', 'body', [player])]);
            """
        let fired = page + starts + "shadowRoots(d).forEach(watch); fire('play', film); sent.join()"
        #expect(try run(fired) == "film:play")
    }
}
