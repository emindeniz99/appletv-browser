//
//  PageScripts.swift
//  Browser
//
//  JavaScript that the browser injects into pages. Scripts the app runs return a string
//  (often JSON). Only the video shim runs among the page's own scripts; the others, the video
//  bridge included, run in WebKit's client worlds, which share the page's DOM but not its
//  JavaScript, and talk back through handlers only those worlds have.
//

import BrowserCore
import Foundation

enum PageScripts {

    /// The script message handler the page-change notifier posts to; only the client world has it.
    static let changesBridgeName = "__wbChanges"

    /// Runs at document start in every frame, in the default client world, and returns at once in
    /// a subframe: the page changed under the pointer (its DOM, or a scroll anywhere in it), so
    /// one message per burst (`PageFunctions.changeNotifier`) has the browser check the hover
    /// state and smart focus's ring again. The page can neither see the observer nor post to the
    /// handler. Until 2026-11-21 this ran in the page's own world with a `window.open` stand-in, a
    /// `target=_blank` click catcher and a focus style, whose names told every page which browser
    /// it was in (docs/bugs/2026-11-21-bootstrap-names-identify-browser.md); new windows are
    /// WebKit's own now (`BrowserWebView`, `javaScriptCanOpenWindowsAutomatically`).
    static let pageChanges = #"""
        (function(){
          if (window.top !== window || window.__wbPageChanges) { return; }
          window.__wbPageChanges = true;
          var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.__wbChanges;
          if (!handler) { return; }
          var changed = (\#(PageFunctions.changeNotifier))(function() {
            try { handler.postMessage(''); } catch (err) {}
          }, setTimeout, clearTimeout, Date.now, 300, 1000);
          try {
            new MutationObserver(changed).observe(document, {childList: true, subtree: true, attributes: true,
              attributeFilter: ['class', 'style', 'hidden', 'disabled', 'href']});
          } catch (err) {}
          document.addEventListener('scroll', changed, true);
        })();
        """#

    /// The video shim, in the page's own world in every frame before the page's scripts
    /// (`PageWorldScripts.videoShim`, where its text and what it replaces are described).
    static func videoShim(channel: String, sessionChain: Bool) -> String {
        PageWorldScripts.videoShim(
            channel: channel, sessionChain: sessionChain, webKitFullscreen: TestMode.webKitFullscreen,
            gamepads: GamepadInput.isInUse)
    }

    /// What the video bridge posts when the page's world tells it the page read the game
    /// controller (`PageFunctions.gamepadBridge`, C46).
    static let gamepadReadMessage = #"{"pad":"read"}"#

    /// Hands the controller's state to the page-world bridge of the frame it runs in, from the
    /// bridge's world (`BrowserWebView.evaluateVideo`): `json` is `GamepadState.pageJSON`.
    static func gamepadState(channel: String, json: String) -> String {
        "window.dispatchEvent(new CustomEvent(\(JavaScript.stringLiteral(channel + "pad-state")), "
            + "{detail: \(JavaScript.stringLiteral(json))})); 'sent'"
    }

    /// Readies the page-world bridge of the frame it runs in, for a controller that came after
    /// the page started.
    static func gamepadHook(channel: String) -> String {
        "window.dispatchEvent(new Event(\(JavaScript.stringLiteral(channel + "pad-hook")))); 'hooked'"
    }

    /// The script message handler the video bridge posts a video's full-screen request, and each
    /// video that starts playing, to, from any frame. It exists only in the bridge's world
    /// (`BrowserWebView.videoWorld`), so the page can neither post to it nor see its name.
    static let videoBridgeName = "__wbVideo"

    /// Full Screen Like an iPhone, in the page's own world in every frame before the page's
    /// scripts (`PageWorldScripts.iPhoneFullScreen`). Added per page load with the page's site's
    /// choice (`PageAddOns`).
    static let iPhoneFullScreen = PageWorldScripts.iPhoneFullScreen

    /// Runs at document start in every frame, embedded players included, in the browser's own world
    /// (`BrowserWebView.videoWorld`: one that reads closed shadow roots where WebKit can make it,
    /// else the default client world), which shares the page's DOM but none of its JavaScript.
    /// tvOS WebKit has no video full screen: for `webkitEnterFullscreen` it builds a stub that makes
    /// no player and answers "the feature is not supported", and the page then believes its video
    /// is full screen (docs/research/2026-12-13-webkit-video-fullscreen.md). Instead the
    /// page's full-screen request, caught by the video shim (`videoShim`) and told here
    /// (`PageFunctions.videoRequests`), goes to the browser, which plays the video's source in its
    /// own AVPlayerViewController and writes the position back afterwards. `window.__wbVideo`, in
    /// this world, gives the browser's scripts the frame's videos, and a frame's bridge reaches its
    /// same-origin frames' bridges through their windows (`child.__wbVideo`), which reach this world
    /// in each frame too. An id per element (in a WeakMap, so a removed video can go) finds the same
    /// one again for the handback; the videos the native player shows are a WeakSet here, which the
    /// shim asks for `webkitDisplayingFullscreen`. With Full Screen Like an iPhone the page is told
    /// `webkitbeginfullscreen` and `webkitendfullscreen` around the native player
    /// (`PageFunctions.fullscreenEvent`, which keeps the end event away from the media element's
    /// own dispatch: in tvOS 27.2 that stops WebKit drawing the video); otherwise, and for the
    /// in-page enlarging, it gets neither. `channel` is the shim's (`videoShim`).
    ///
    /// Building on the bridge: a frame script that needs the page's videos runs in this world
    /// after the bridge (`BrowserWebView.BaseScripts.videoClient`, as `mediaState` does) and uses
    /// what the bridge already has, never a walk of its own: `PageFunctions.deepVideos` for the
    /// videos, and `__wbVideo.watchRoots(watch)`, which hands `watch` every shadow root the bridge's
    /// sweeps find (at `DOMContentLoaded`, `load` and after each click), for listening to what
    /// happens inside them. Nothing of either reaches the page's world; a script that must catch a
    /// call of the page's own goes into the shim through `PageFunctions.replaceBuiltIn`.
    static func videoBridge(channel: String) -> String {
        #"""
        (function(){
          var proto = window.HTMLVideoElement && HTMLVideoElement.prototype;
          if (!proto || window.__wbVideo) { return; }
          var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.__wbVideo;
          if (!handler) { return; }
          var ids = new WeakMap(), next = 1, native = new WeakSet(), encrypted = new WeakSet();
          // The subtitle files this frame's script read (`FetchedSubtitles`), the newest last.
          var fetched = [], keepFetched = \#(FetchedSubtitles.keep);
          // The caption list of the player around each video (`PlayerCaptions`): asked of the shim
          // when the video loads, plays or is read, answered later; a PlayerJS setup's list is
          // read from the frame's scripts here.
          var playerLists = new WeakMap(), playerAsked = new WeakMap(), playerAsks = {}, nextPlayerAsk = 1;
          var playerJSConfig = \#(PlayerCaptions.playerJSConfig), playerJS = null, playerJSScripts = -1;
          var playerAskType = \#(JavaScript.stringLiteral(channel + "player-captions"));
          function askPlayer(v) {
            var now = Date.now();
            if (!v || !v.isConnected || now - (playerAsked.get(v) || 0) < 1000) { return; }
            playerAsked.set(v, now);
            var n = String(nextPlayerAsk++);
            playerAsks[n] = v;
            setTimeout(function() { delete playerAsks[n]; }, 10000);
            try { v.dispatchEvent(new CustomEvent(playerAskType, {detail: n, composed: true, cancelable: true})); } catch (err) {}
          }
          window.addEventListener(playerAskType + '-list', function(e) {
            e.stopImmediatePropagation();
            var detail = typeof e.detail === 'string' ? e.detail : '', space = detail.indexOf(' ');
            var v = playerAsks[detail.slice(0, space)], list = [];
            if (!v) { return; }
            delete playerAsks[detail.slice(0, space)];
            try { list = JSON.parse(detail.slice(space + 1)); } catch (err) { return; }
            if (!Array.isArray(list)) { return; }
            var before = JSON.stringify(playerLists.get(v) || []);
            playerLists.set(v, list);
            if (JSON.stringify(list) !== before && native.has(v)) { lateSoon(v); }
          }, true);
          function playerTracks(v) {
            askPlayer(v);
            var count = document.scripts ? document.scripts.length : 0;
            if (count !== playerJSScripts) {
              playerJSScripts = count;
              try { playerJS = playerJSConfig(document); } catch (err) { playerJS = []; }
            }
            return (playerLists.get(v) || []).concat(playerJS || []);
          }
          function playerEvent(e) { var t = e.target; if (t && t.localName === 'video') { askPlayer(t); } }
          function watchPlayer(root) {
            ['loadstart', 'loadedmetadata', 'play'].forEach(function(type) { root.addEventListener(type, playerEvent, true); });
          }
          watchPlayer(document);
          // Subtitles that reach a video while the native player shows it (`LateSubtitles`): the
          // video as it is now, posted 300 ms after the last change.
          var lateWatched = new WeakSet(), watchLate = \#(LateSubtitles.watch), lateVideos = [], lateTimer = null;
          function lateSoon(v) {
            if (lateVideos.indexOf(v) < 0) { lateVideos.push(v); }
            if (lateTimer) { return; }
            lateTimer = setTimeout(function() {
              var list = lateVideos;
              lateVideos = []; lateTimer = null;
              list.forEach(function(x) {
                if (!native.has(x)) { return; }
                try { handler.postMessage(JSON.stringify({via: 'subtitles', video: info(x)})); } catch (err) {}
              });
            }, 300);
          }
          // A protected video says so by these events, which do not bubble: caught on the way down.
          ['encrypted', 'webkitneedkey'].forEach(function(name) {
            document.addEventListener(name, function(e) { if (e.target && e.target.tagName === 'VIDEO') { encrypted.add(e.target); } }, true);
          });
          function idOf(v) { var id = ids.get(v); if (!id) { id = String(next++); ids.set(v, id); } return id; }
          var deepVideos = \#(PageFunctions.deepVideos), shadowRoots = \#(PageFunctions.shadowRoots);
          var pageShadowRoot = \#(PageFunctions.pageShadowRoot), composedParent = \#(PageFunctions.composedParent);
          // Ids are looked up among the document's videos and those in its shadow roots, where a
          // player built as a web component keeps its own.
          function byId(id) {
            var all = deepVideos(document);
            for (var i = 0; i < all.length; i++) { if (ids.get(all[i]) === id) { return all[i]; } }
            return null;
          }
          function info(v) {
            var sources = [], list = v.querySelectorAll('source');
            for (var i = 0; i < list.length; i++) { if (list[i].src) { sources.push(list[i].src); } }
            return {id: idOf(v), src: v.currentSrc || v.src || '', sources: sources, time: v.currentTime || 0,
                    duration: lengths.of(v), paused: v.paused || v.ended, rate: v.playbackRate || 1,
                    title: document.title || '', tracks: collectTracks(v, Date.now, \#(PageTextTrack.cueBudget)), preload: v.preload || '',
                    pageCaptionsOn: !!document.querySelector(\#(JavaScript.stringLiteral(PageVideo.pageCaptionsSelector))),
                    encrypted: !!(v.mediaKeys || v.webkitKeys) || encrypted.has(v), fetched: fetched.slice(),
                    player: playerTracks(v)};
          }
          // Enlarged elements of this document (the in-page full screen), with their old style.
          var enlarged = [], savedOverflow = null;
          function enlarge(el) {
            enlarged.push([el, el.getAttribute('style')]);
            // The browser's page zoom scales the viewport units too; divide it back out.
            var z = parseFloat(document.documentElement.style.zoom) || 1;
            var css = {position: 'fixed', top: '0', left: '0', width: (100 / z) + 'vw', height: (100 / z) + 'vh', 'max-width': 'none',
                       'max-height': 'none', margin: '0', padding: '0', border: '0', 'z-index': '2147483647',
                       'background-color': 'black', 'object-fit': 'contain'};
            for (var k in css) { el.style.setProperty(k, css[k], 'important'); }
            if (savedOverflow === null) { savedOverflow = document.documentElement.style.overflow || ''; }
            document.documentElement.style.overflow = 'hidden';
          }
          var route = \#(PageFunctions.videoRoute), makeID = \#(PageFunctions.videoID);
          var chooseVideo = \#(PageFunctions.chooseVideo), looksLikePlay = \#(PageFunctions.looksLikePlayControl);
          var mouseClick = \#(PageFunctions.mouseClick), deepElement = \#(PageFunctions.deepElement);
          var selectedVideo = \#(PageFunctions.selectedVideo), isAd = \#(PageFunctions.looksLikeAdVideo);
          // The play control drawn over or next to video `v`: within its nearest ancestors, the
          // element that looks like one (`looksLikePlay`), is drawn, and sits nearest the video's
          // middle; of one inside another, the inner one. A click there is where a person's lands,
          // and it bubbles to the outer one too, while a click on the outer one never reaches a
          // listener on the inner one (JW Player's icon in its icon container). Null for none.
          function playControl(v) {
            var vr = v.getBoundingClientRect(), mx = (vr.left + vr.right) / 2, my = (vr.top + vr.bottom) / 2;
            for (var node = composedParent(v), depth = 0; node && depth < 4; node = composedParent(node), depth++) {
              var all = node.querySelectorAll('button, a, [role=button], [class], [aria-label], [title]');
              var best = null, bestDistance = Infinity;
              for (var i = 0; i < all.length; i++) {
                var el = all[i];
                if (el === v || el.contains(v) || !looksLikePlay(el)) { continue; }
                var r = el.getBoundingClientRect();
                if (r.width <= 0 || r.height <= 0) { continue; }
                var d = Math.abs((r.left + r.right) / 2 - mx) + Math.abs((r.top + r.bottom) / 2 - my);
                if (d < bestDistance || (best && best.contains(el))) { bestDistance = d; best = el; }
              }
              if (best) { return best; }
            }
            return null;
          }
          // The other scripts of this world that listen inside the shadow roots the sweeps find
          // (`watchRoots`): media events are not composed, so at the document they hear nothing of a
          // web component's video.
          var rootWatchers = [watchPlayer];
          var restoreEnlarged = \#(PageFunctions.restoreEnlarged), fullscreenEvent = \#(PageFunctions.fullscreenEvent);
          var reattachStep = \#(HandbackReattach.step), collectTracks = \#(PageTextTrack.collect);
          // How long a video is, from the native player where the element cannot say.
          var lengths = (\#(PageVideo.lengths))();
          // The videos of `win` and of its same-origin frames, shadow roots included
          // (`deepVideos`), with rectangles in this window's viewport. Another origin's frame
          // throws on access and is left to its own button.
          function gather(win, path, ox, oy, depth, out) {
            var list = deepVideos(win.document);
            for (var i = 0; i < list.length; i++) {
              var r = list[i].getBoundingClientRect();
              out.push({v: list[i], bridge: win.__wbVideo, path: path,
                        l: r.left + ox, t: r.top + oy, r: r.right + ox, b: r.bottom + oy,
                        paused: list[i].paused || list[i].ended, muted: list[i].muted, loop: list[i].loop});
            }
            if (depth >= 3) { return out; }
            for (var j = 0; j < win.frames.length; j++) {
              try {
                var child = win.frames[j], fe = child.frameElement;
                if (!child.__wbVideo || !fe) { continue; }
                var fr = fe.getBoundingClientRect();
                gather(child, path.concat(j), ox + fr.left + fe.clientLeft, oy + fr.top + fe.clientTop, depth + 1, out);
              } catch (err) {}
            }
            return out;
          }
          // The video under viewport point (cx, cy) of `win`, looking into shadow roots and
          // same-origin frames. A shadow root's `elementFromPoint` takes the document's viewport
          // point.
          function hit(win, path, cx, cy, depth) {
            var e = win.document.elementFromPoint(cx, cy);
            for (var d = 0; e && d < 16; d++) {
              var sr = pageShadowRoot(e), inner = sr && sr.elementFromPoint ? sr.elementFromPoint(cx, cy) : null;
              if (!inner || inner === e) { break; }
              e = inner;
            }
            if (!e) { return null; }
            var v = e.closest ? e.closest('video') : null;
            if (v) { return {v: v, bridge: win.__wbVideo, path: path}; }
            if (depth < 3 && (e.tagName === 'IFRAME' || e.tagName === 'FRAME')) {
              for (var j = 0; j < win.frames.length; j++) {
                if (win.frames[j] !== e.contentWindow) { continue; }
                try {
                  var r = e.getBoundingClientRect();
                  return hit(e.contentWindow, path.concat(j), cx - r.left - e.clientLeft, cy - r.top - e.clientTop, depth + 1);
                } catch (err) { return null; }
              }
            }
            return null;
          }
          window.__wbVideo = {
            info: info,
            // The video at page point (x, y), else the one the user means among several
            // (`PageFunctions.chooseVideo`), in this frame or a same-origin frame inside it.
            // JSON or ''.
            pick: function(x, y) {
              var all = gather(window, [], 0, 0, 0, []);
              if (!all.length) { return ''; }
              var found = null, cx = null, cy = null;
              if (x !== null) {
                cx = x - window.scrollX; cy = y - window.scrollY;
                found = hit(window, [], cx, cy, 0);
                for (var i = 0; !found && i < all.length; i++) {
                  var c = all[i];
                  if (cx >= c.l && cx <= c.r && cy >= c.t && cy <= c.b) { found = c; }
                }
              }
              if (!found) { found = all[chooseVideo(all, cx, cy)]; }
              var out = found.bridge.info(found.v);
              out.id = makeID(found.path, out.id);
              return JSON.stringify(out);
            },
            // What a Select at page point (x, y) means (`PageFunctions.selectedVideo`), for opening
            // it at once (`NativeOnPlay.opensAtSelect`): JSON {how, video, width, height, muted,
            // loop, ad, loaded} or ''. A video under the point counts in same-origin frames too; a play
            // control only in this document.
            at: function(x, y) {
              var cx = x - window.scrollX, cy = y - window.scrollY;
              var found = hit(window, [], cx, cy, 0), how = 'video';
              if (!found) {
                var d = deepElement(document, cx, cy), picked = d && selectedVideo(d.el, looksLikePlay);
                if (!picked || picked.v.ownerDocument !== document) { return ''; }
                found = {v: picked.v, bridge: window.__wbVideo, path: []};
                how = picked.how;
              }
              var v = found.v, r = v.getBoundingClientRect(), out = found.bridge.info(v);
              out.id = makeID(found.path, out.id);
              return JSON.stringify({how: how, video: out, width: r.width, height: r.height,
                                     muted: !!(v.muted || v.volume === 0), loop: !!v.loop, ad: !!isAd(v),
                                     loaded: v.readyState > 0 || !!v.srcObject});
            },
            // Pauses video `id` while the native player shows it; with `like` (Full Screen Like an
            // iPhone) the page is told its video went full screen. Answers whether each of its text
            // tracks shows after that, as JSON, or '' when the video is gone.
            pause: function(id, like) {
              var r = route(window, id);
              if (r && r.win !== window) { return r.win.__wbVideo.pause(r.id, like); }
              var v = r && byId(r.id);
              if (!v) { return ''; }
              v.pause();
              native.add(v);
              watchLate(v, lateWatched, function(x) { return native.has(x); }, lateSoon);
              if (like) { try { fullscreenEvent(v, true); } catch (err) {} }
              // What came between the app reading the video and this pause (a file fetched as it
              // started) is posted once too; what the player already has changes nothing.
              lateSoon(v);
              var list = v.textTracks || [], shown = [];
              for (var i = 0; i < list.length; i++) { shown.push(list[i].mode === 'showing'); }
              return JSON.stringify(shown);
            },
            // Hands the player's time and speed back, with the length it found; with `like` the page is told its video left
            // full screen. Answers how ('shadow', 'controls', 'none', `PageFunctions.fullscreenEvent`), '1'
            // without `like`, '0' when the video is gone.
            restore: function(id, time, rate, length, like) {
              var r = route(window, id);
              if (r && r.win !== window) { return r.win.__wbVideo.restore(r.id, time, rate, length, like); }
              var v = r && byId(r.id);
              if (!v) { return '0'; }
              native.delete(v);
              lengths.tell(v, length);
              if (time >= 0) { try { v.currentTime = time; } catch (err) {} }
              if (rate > 0) { try { v.playbackRate = rate; } catch (err) {} }
              if (!like) { return '1'; }
              try { return fullscreenEvent(v, false); } catch (err) { return 'none'; }
            },
            // One step of the hand-back ladder (`HandbackReattach.step`) on video `id`, else on
            // this document's largest video, for a player that put a new element in its place.
            // JSON for `HandbackReattach.Report`.
            reattach: function(id, o) {
              var r = route(window, id);
              if (r && r.win !== window) { return r.win.__wbVideo.reattach(r.id, o); }
              var v = r && byId(r.id);
              if (!v) {
                var all = deepVideos(document), area = 0;
                for (var i = 0; i < all.length; i++) {
                  var b = all[i].getBoundingClientRect();
                  if (b.width >= 200 && b.height >= 112 && b.width * b.height > area) { v = all[i]; area = b.width * b.height; }
                }
              }
              if (!v) { return JSON.stringify({state: 'gone', live: false, acted: false, ready: 0}); }
              return JSON.stringify(reattachStep(v, o));
            },
            // The in-page full screen for a video AVPlayer cannot open (a blob: source): the
            // video, and each frame that holds it, fill the screen. Returns '1' or '0'.
            fill: function(id) {
              var r = route(window, id);
              if (!r) { return '0'; }
              if (r.win !== window) {
                if (r.win.__wbVideo.fill(r.id) !== '1') { return '0'; }
                // Each frame on the way enlarges the frame element that holds the next one.
                var steps = id.slice(0, id.indexOf(':')).split('.'), w = window;
                for (var i = 0; i < steps.length; i++) {
                  var child = w.frames[parseInt(steps[i], 10)];
                  w.__wbVideo.enlargeFrame(child.frameElement);
                  w = child;
                }
                return '1';
              }
              var v = byId(r.id);
              if (!v) { return '0'; }
              enlarge(v);
              v.controls = true;
              try { var p = v.play(); if (p && p.catch) { p.catch(function() {}); } } catch (err) {}
              return '1';
            },
            // The video `id` as `info` reports it, JSON or '' when it is gone.
            describe: function(id) {
              var r = route(window, id);
              if (r && r.win !== window) { return r.win.__wbVideo.describe(r.id); }
              var v = r && byId(r.id);
              if (!v) { return ''; }
              var out = info(v);
              out.id = id;
              return JSON.stringify(out);
            },
            // Play and pause a video that has no source, so a `preload=none` one picks it.
            prime: function(id) {
              var r = route(window, id);
              if (r && r.win !== window) { return r.win.__wbVideo.prime(r.id); }
              var v = r && byId(r.id);
              if (!v) { return '0'; }
              function stop() { try { v.pause(); } catch (err) {} }
              try { var p = v.play(); if (p && p.then) { p.then(stop, stop); } else { setTimeout(stop, 0); } } catch (err) {}
              return '1';
            },
            // Clicks the play control of video `id` (`playControl`), else what is at page point
            // (x, y) of this frame when there is one. Returns 'control', 'point' or ''.
            activate: function(id, x, y) {
              var r = route(window, id);
              if (r && r.win !== window) { return r.win.__wbVideo.activate(r.id, null, null); }
              var v = r && byId(r.id), target = v && playControl(v), how = 'control', cx, cy;
              if (target) {
                var b = target.getBoundingClientRect();
                cx = (b.left + b.right) / 2; cy = (b.top + b.bottom) / 2;
              } else if (x !== null) {
                var hit = deepElement(document, x - window.scrollX, y - window.scrollY);
                if (!hit) { return ''; }
                target = hit.el; cx = hit.x; cy = hit.y; how = 'point';
              } else {
                return '';
              }
              var view = (target.ownerDocument && target.ownerDocument.defaultView) || window;
              try { mouseClick(target, view, cx, cy, 1); } catch (err) {}
              return how;
            },
            enlargeFrame: function(el) { enlarge(el); },
            // Hands `watch` each shadow root of this document the sweeps find, those found already
            // and every one after; `watch` gets a root again at each sweep and keeps its own count.
            watchRoots: function(watch) {
              rootWatchers.push(watch);
              try { shadowRoots(document).forEach(watch); } catch (err) {}
            },
            // Undoes `fill` here and in every same-origin frame, leaving the video paused.
            unfill: function() {
              restoreEnlarged(enlarged);
              if (savedOverflow !== null) { document.documentElement.style.overflow = savedOverflow; savedOverflow = null; }
              for (var j = 0; j < window.frames.length; j++) {
                try { if (window.frames[j].__wbVideo) { window.frames[j].__wbVideo.unfill(); } } catch (err) {}
              }
              return '1';
            }
          };
          // Every full-screen request the shim tells posts the video with the API that asked
          // ('video' or 'element'); the browser decides what opens (`FullScreenPlayer`). An element
          // request also made the element full screen in WebKit (`PageFunctions.fullscreenRequests`).
          function post(v, via) {
            var message = info(v);
            message.via = via;
            try { handler.postMessage(JSON.stringify(message)); } catch (err) {}
          }
          // The video a request means (`PageFunctions.fullscreenVideo`).
          var fullscreenVideo = \#(PageFunctions.fullscreenVideo), lastDown = null;
          // The node a click hit, inside a shadow root too: at the document the event's target is
          // the root's host.
          ['pointerdown', 'mousedown'].forEach(function(type) {
            document.addEventListener(type, function(e) {
              var path = e.composedPath ? e.composedPath() : [];
              lastDown = path[0] && path[0].nodeType === 1 ? path[0] : e.target;
              sweepSoon();
            }, true);
          });
          // A wrapper around another site's player frame: the frames it holds, for the browser to ask
          // (`PageFunctions.fullscreenFrames`, `FullScreenRequest.framePaths`).
          var fullscreenFrames = \#(PageFunctions.fullscreenFrames), framePath = \#(PageFunctions.framePath);
          function framed(el) {
            var paths = fullscreenFrames(el, framePath);
            if (!paths.length) { return false; }
            try { handler.postMessage(JSON.stringify({via: 'element', frames: paths})); } catch (err) {}
            return true;
          }
          (\#(PageFunctions.videoRequests))(window, \#(JavaScript.stringLiteral(channel)), post, function(el) {
            return fullscreenVideo(el, lastDown && lastDown.isConnected ? lastDown : null, document);
          }, native, framed, function(detail) {
            var before = fetched.length ? fetched[fetched.length - 1] : null;
            fetched = keepFetched(fetched, detail);
            if (fetched.length && fetched[fetched.length - 1] !== before) {
              deepVideos(document).forEach(function(x) { if (native.has(x)) { lateSoon(x); } });
            }
          });
          // Each video that starts playing, for When You Start a Video: the browser decides from
          // the site's choice and its last click whether it opens in the native player
          // (`NativeOnPlay`), and only then asks for the video (`describe`).
          var watchStarts = (\#(PageFunctions.startedVideos))(document, idOf, isAd, function(v) { return native.has(v); },
            function(message) { try { handler.postMessage(JSON.stringify(message)); } catch (err) {} });
          // The page-world hook for subtitle files goes in once this frame has a video
          // (`FetchedSubtitles.whenVideo`): the bridge tells the shim with an event of the channel.
          var subtitleSweep = (\#(FetchedSubtitles.whenVideo))(document, deepVideos, function() {
            window.dispatchEvent(new Event(\#(JavaScript.stringLiteral(channel + "subtitle-hook")), {cancelable: true}));
          });
          // The page read the game controller (`PageFunctions.gamepadBridge`, C46): the shim tells
          // with an event of the channel, stopped here before any listener of the page's.
          window.addEventListener(\#(JavaScript.stringLiteral(channel + "pad-read")), function(e) {
            e.stopImmediatePropagation();
            try { handler.postMessage(\#(JavaScript.stringLiteral(gamepadReadMessage))); } catch (err) {}
          }, true);
          // A video in a shadow root starts unheard at the document (media events are not
          // composed), so each shadow root gets the same listeners: those there at
          // DOMContentLoaded and load, and after each click, those a player made for it: looked
          // for on the pointerdown, once the click's handlers have run (a timer queued before
          // the page's `play()` queues its event) and 0.3, 1 and 3 s later, within the 5 s a start
          // counts after the browser's click (`NativePlayback.pageRequestWindow`).
          function sweep() {
            try {
              var roots = shadowRoots(document);
              roots.forEach(watchStarts);
              rootWatchers.forEach(function(watch) { roots.forEach(watch); });
              subtitleSweep(roots);
            } catch (err) {}
          }
          var lastSweep = 0;
          function sweepSoon() {
            var now = Date.now();
            if (now - lastSweep < 200) { return; }
            lastSweep = now;
            sweep();
            [0, 300, 1000, 3000].forEach(function(ms) { setTimeout(sweep, ms); });
          }
          document.addEventListener('DOMContentLoaded', sweep, true);
          window.addEventListener('load', sweep, true);
        })();
        """#
    }

    /// The script message handler the stream capture posts to. It exists only in WebKit's default
    /// client world, so the page's own scripts cannot post to it.
    static let streamBridgeName = "__wbStreams"

    /// Runs at document start in every frame, in the default client world: it shares the page's
    /// DOM but not its JavaScript, so the page can neither see it nor forge its messages. It
    /// reports the media addresses the page loads (`StreamCapture` in BrowserCore), as
    /// `{url, kind}`, at most once a second per address:
    ///
    /// - "request": what `fetch` and `XMLHttpRequest` loaded, from their resource timing
    ///   entries, when the path ends in a stream's extension. A wrapper around the page's
    ///   `fetch` would have to live in the page's world, where any script could post to its
    ///   handler; the timing entries are the same requests, read from our own world.
    /// - "element": the http(s) `src` of a `<video>` or of a `<source>` in one, set by the
    ///   parser, as a property (which sets the attribute) or with `setAttribute`.
    ///
    /// After Eugene's `BrowserMediaStreamCaptureScript`, which wraps `fetch`, `XHR.open` and the
    /// `src` setters in the page world instead.
    static let streamCapture = #"""
        (function(){
          if (window.__wbStreamCapture) { return; }
          window.__wbStreamCapture = true;
          var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.__wbStreams;
          if (!handler) { return; }
          var last = {};
          function report(url, kind) {
            if (typeof url !== 'string' || !/^https?:/i.test(url)) { return; }
            var key = kind + ' ' + url, now = Date.now();
            if (last[key] && now - last[key] < 1000) { return; }
            last[key] = now;
            try { handler.postMessage({url: url, kind: kind}); } catch (err) {}
          }
          var stream = /\.(m3u8|mpd|mp4|m4v|mov)$/i;
          function request(url) {
            var path = String(url).split('#')[0].split('?')[0];
            if (stream.test(path)) { report(url, 'request'); }
          }
          try {
            new PerformanceObserver(function(list) {
              list.getEntries().forEach(function(e) {
                if (e.initiatorType === 'fetch' || e.initiatorType === 'xmlhttprequest') { request(e.name); }
              });
            }).observe({type: 'resource', buffered: true});
          } catch (err) {}
          function element(el) {
            if (!el || el.nodeType !== 1) { return; }
            if (el.tagName === 'SOURCE') {
              if (!el.parentElement || el.parentElement.tagName !== 'VIDEO') { return; }
            } else if (el.tagName !== 'VIDEO') {
              if (el.querySelectorAll) { el.querySelectorAll('video, video > source').forEach(element); }
              return;
            }
            if (el.src) { report(el.src, 'element'); }
          }
          new MutationObserver(function(records) {
            records.forEach(function(r) {
              if (r.type === 'attributes') { element(r.target); return; }
              for (var i = 0; i < r.addedNodes.length; i++) { element(r.addedNodes[i]); }
            });
          }).observe(document, {subtree: true, childList: true, attributes: true, attributeFilter: ['src']});
        })();
        """#

    /// The script message handler the frame registry posts to; only the client world has it.
    static let frameBridgeName = "__wbFrames"

    /// Runs at document start in every subframe, in the default client world: posts `{path}`,
    /// the frame's place in the frame tree (`PageFunctions.framePath`), at once and again on
    /// `load`, so the browser holds a `WKFrameInfo` for every frame and can run a click in a
    /// frame from another origin (`frameClick`). The page cannot post to the handler.
    static let frameRegistry = """
        (function(){
          if (window.top === window || window.__wbFrameRegistry) { return; }
          window.__wbFrameRegistry = true;
          var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.__wbFrames;
          if (!handler) { return; }
          var framePath = \(PageFunctions.framePath);
          function send() { try { handler.postMessage({path: framePath(window)}); } catch (err) {} }
          send();
          window.addEventListener('load', send);
        })();
        """

    /// The script message handler the media state script posts to; only the client world has it.
    static let mediaBridgeName = "__wbMedia"

    /// Runs at document start in every frame, in the video bridge's world after the bridge
    /// (`BrowserWebView.BaseScripts.videoClient`), where the page can neither see it nor post to its
    /// handler. It reports what each `<audio>` and `<video>` does (`PageMediaReport` in
    /// BrowserCore): play, pause, end, seek, rate, volume and duration events
    /// (`PageFunctions.mediaEvents`), caught on the document since media events do not bubble, and
    /// on each shadow root the bridge finds (`__wbVideo.watchRoots`), since they are not composed
    /// either; and "unload" when the document goes. So Now Playing hears the videos the native
    /// player's finder finds, closed shadow roots included where that world reads them (tvOS 27).
    /// Until 2026-12-18 it ran in the default client world and listened on the document only
    /// (docs/bugs/2026-12-18-now-playing-misses-shadow-root-videos.md).
    /// `window.__wbMediaCommand(id, command, value)` plays, pauses, toggles, skips or seeks one
    /// element, for Now Playing's remote commands; it lives in that world too, so only the app can
    /// call it (`BrowserWebView.evaluateVideo`). `channel` is the video shim's (`videoShim`).
    ///
    /// `window.__wbVideoTime(on)` has the frame post each video's time as it plays
    /// (`PageVideoSample`), for Skip Sponsored Segments in YouTube's player (`PageSponsorSkips`,
    /// which asks only YouTube's frames for it).
    static func mediaState(channel: String) -> String {
        #"""
        (function(){
          if (window.__wbMediaCommand) { return; }
          var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.__wbMedia;
          if (!handler) { return; }
          var frame = Math.random().toString(36).slice(2) + Date.now().toString(36);
          var ids = new WeakMap(), elements = {}, next = 1, lastPlayed = null;
          // How many sources each element has dropped: an ad and the video, or two videos of a site
          // that changes its address without a load, play in one element.
          var loads = new WeakMap(), postsTime = null;
          function idOf(m) {
            var id = ids.get(m);
            if (!id) { id = String(next++); ids.set(m, id); elements[id] = new WeakRef(m); }
            return id;
          }
          function report(m, event) {
            try {
              handler.postMessage({frame: frame, id: idOf(m), event: event, playing: !m.paused && !m.ended,
                time: m.currentTime || 0, duration: isFinite(m.duration) ? m.duration : -1, rate: m.playbackRate || 1,
                video: m.tagName === 'VIDEO', muted: m.muted || m.volume === 0, loop: !!m.loop});
            } catch (err) {}
          }
          var types = ['play', 'playing', 'pause', 'ended', 'seeked', 'ratechange', 'volumechange', 'durationchange', 'emptied'];
          var watchMedia = (\#(PageFunctions.mediaEvents))(document, types, function(m, type) {
            if (type === 'play') { lastPlayed = new WeakRef(m); }
            if (type === 'emptied') { loads.set(m, (loads.get(m) || 0) + 1); }
            report(m, type);
          });
          if (window.__wbVideo && window.__wbVideo.watchRoots) { window.__wbVideo.watchRoots(watchMedia); }
          window.addEventListener('pagehide', function() {
            try { handler.postMessage({frame: frame, event: 'unload'}); } catch (err) {}
          });
          window.__wbMediaCommand = function(id, command, value) {
            var ref = elements[id], m = ref && ref.deref();
            if (!m) { return '0'; }
            try {
              if (command === 'play' || (command === 'toggle' && (m.paused || m.ended))) {
                var p = m.play(); if (p && p.catch) { p.catch(function() {}); }
              } else if (command === 'pause' || command === 'toggle') {
                m.pause();
              } else if (command === 'skip') {
                m.currentTime = Math.max(0, (m.currentTime || 0) + value);
              } else if (command === 'seek') {
                m.currentTime = Math.max(0, value);
              }
            } catch (err) { return '0'; }
            return '1';
          };
          // YouTube's player marks itself with `ad-showing` while an ad plays in the video's element,
          // and an embed's title links to the video playing.
          function postTime(m) {
            if (!postsTime || m.tagName !== 'VIDEO') { return; }
            var player = m.closest('.html5-video-player'), title = player && player.querySelector('a.ytp-title-link');
            try {
              handler.postMessage({frame: frame, id: idOf(m), event: '\#(PageVideoSample.event)', load: loads.get(m) || 0,
                time: m.currentTime || 0, duration: isFinite(m.duration) ? m.duration : -1,
                rate: m.paused || m.ended ? 0 : m.playbackRate, page: location.href, link: title ? title.href : '',
                ad: !!m.closest('.ad-showing, .ad-interrupting')});
            } catch (err) {}
          }
          window.__wbVideoTime = function(on) {
            if (on && postsTime === null) {
              (\#(PageFunctions.mediaEvents))(document, ['playing', 'timeupdate'], postTime);
            }
            postsTime = !!on;
            if (on) { document.querySelectorAll('video').forEach(postTime); }
            return '1';
          };
          // Play/Pause over playing media (`MediaDoublePress`): tvOS sends the Siri Remote's press
          // to WebKit, which calls the media session's play or pause handler. This world's handler
          // stays WebKit's: it tells the app, which takes two within half a second as a double
          // press, and then does what WebKit does without a handler, plays or pauses the media. A
          // page that sets its own handler has it kept in the page's world instead
          // (`PageFunctions.mediaSessionChain`, in `videoShim`), which says so with an event on the
          // window whose type starts with the shim's channel ('session.set.' and 'session.unset.',
          // which `heard` stops before any listener of the page's); a press then runs the page's
          // handler through 'session.run.' in place of the browser's own play or pause. Only
          // WebKit calls this handler, so a page that read the channel in a frame it prepared
          // cannot make the app see a press it did not get
          // (docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md).
          // `window.__wbMediaUndo(action)` does `action` the browser's way, to put back a press the
          // app saw second.
          var session = navigator.mediaSession, pausedByCommand = [];
          function act(action) {
            if (action === 'pause') {
              pausedByCommand = [];
              Object.keys(elements).forEach(function(id) {
                var m = elements[id].deref();
                if (m && !m.paused && !m.ended && !(m.muted && m.loop)) { pausedByCommand.push(new WeakRef(m)); m.pause(); }
              });
              return;
            }
            var list = pausedByCommand.length ? pausedByCommand : (lastPlayed ? [lastPlayed] : []);
            pausedByCommand = [];
            list.forEach(function(ref) {
              var m = ref.deref();
              if (m && (m.paused || m.ended)) { var p = m.play(); if (p && p.catch) { p.catch(function() {}); } }
            });
          }
          function tell(action, pageHandler) {
            try {
              handler.postMessage({frame: frame, event: 'session', action: action, pageHandler: pageHandler});
            } catch (err) {}
          }
          var channel = \#(JavaScript.stringLiteral(channel)), pageHandles = {play: false, pause: false};
          function heard(kind, then) {
            window.addEventListener(channel + kind, function(e) { e.stopImmediatePropagation(); then(); }, true);
          }
          function register(action) {
            if (!session || !session.setActionHandler) { return; }
            try {
              session.setActionHandler(action, function() {
                var page = pageHandles[action];
                tell(action, page);
                if (!page) { act(action); return; }
                try { window.dispatchEvent(new Event(channel + 'session.run.' + action)); } catch (err) {}
              });
            } catch (err) {}
          }
          ['play', 'pause'].forEach(function(action) {
            register(action);
            heard('session.set.' + action, function() { pageHandles[action] = true; });
            heard('session.unset.' + action, function() { pageHandles[action] = false; });
          });
          window.__wbMediaUndo = function(action) { act(action === 'play' ? 'play' : 'pause'); return '1'; };
          // Siri's and Control Center's skip and seek (`MediaSeek.RemoteSeek`, C18): WebKit calls
          // these handlers for them. tvOS 27.2's WebKit drops a command whose action has no
          // handler once the page has one for another action (the play and pause ones above), so
          // the browser sets these too. Each tells the app where the media stands; the app seeks
          // it by `MediaSeek.target` through `__wbMediaCommand`. A page's own handler replaces the
          // browser's, and one the page removes brings the browser's back
          // (`PageFunctions.mediaSessionChain`).
          function seekTarget() {
            var last = lastPlayed && lastPlayed.deref(), playing = [];
            Object.keys(elements).forEach(function(id) {
              var m = elements[id].deref();
              if (m && !m.paused && !m.ended && !(m.muted && m.loop)) { playing.push(m); }
            });
            return last && playing.indexOf(last) >= 0 ? last : (playing[0] || last || null);
          }
          function registerSeek(action) {
            if (!session || !session.setActionHandler) { return; }
            try {
              session.setActionHandler(action, function(details) {
                var m = seekTarget();
                if (!m) { return; }
                var ranges = [];
                for (var i = 0; i < m.seekable.length; i++) { ranges.push([m.seekable.start(i), m.seekable.end(i)]); }
                handler.postMessage({frame: frame, event: 'seek', id: idOf(m), action: action,
                  offset: details && details.seekOffset, time: details && details.seekTime,
                  state: JSON.stringify({time: m.currentTime || 0, duration: isFinite(m.duration) ? m.duration : null,
                    seekable: ranges})});
              });
            } catch (err) {}
          }
          ['seekforward', 'seekbackward', 'seekto'].forEach(function(action) {
            registerSeek(action);
            heard('session.reset.' + action, function() { registerSeek(action); });
          });
        })();
        """#
    }

    /// Has this frame post its videos' time as they play, or stops it (`mediaState`).
    static func postVideoTime(_ on: Bool) -> String {
        "(function(){ return window.__wbVideoTime ? window.__wbVideoTime(\(on)) : '0'; })();"
    }

    /// The video full screen shows in this frame, for Left and Right to skip it (`MediaSeek`, C19):
    /// with `fullScreen`, the full-screen element when it is a video, else a video inside it; else
    /// (the in-page enlarged video, `fillVideo`) a video covering most of the frame's viewport.
    /// Videos in open shadow roots count (`deepVideos`): `fullscreenElement` names a shadow
    /// root's host when the element inside it went full screen. The playing one first, else the
    /// largest. Run in the client world: it keeps the element
    /// there, out of the page's reach, for `seekScreenVideo`. Answers `MediaSeek.State`'s JSON
    /// plus the video's area, or '' for none.
    static func screenVideo(fullScreen: Bool) -> String {
        """
        (function(fullScreen){
          window.__wbSeekVideo = null;
          var list = [], view = window.innerWidth * window.innerHeight, deep = \(PageFunctions.deepVideos);
          function area(v) { var r = v.getBoundingClientRect(); return Math.max(0, r.width) * Math.max(0, r.height); }
          if (fullScreen) {
            var fs = document.fullscreenElement || document.webkitFullscreenElement;
            if (!fs) { return ''; }
            list = fs.tagName === 'VIDEO' ? [fs] : deep(fs);
          } else {
            list = deep(document)
              .filter(function(v) { return view > 0 && area(v) >= 0.8 * view; });
          }
          list = list.filter(function(v) { return area(v) > 0; });
          if (!list.length) { return ''; }
          list.sort(function(a, b) {
            var pa = !a.paused && !a.ended, pb = !b.paused && !b.ended;
            return pa !== pb ? (pa ? -1 : 1) : area(b) - area(a);
          });
          var v = list[0], ranges = [];
          for (var i = 0; i < v.seekable.length; i++) { ranges.push([v.seekable.start(i), v.seekable.end(i)]); }
          window.__wbSeekVideo = new WeakRef(v);
          return JSON.stringify({time: v.currentTime || 0, duration: isFinite(v.duration) ? v.duration : null,
            seekable: ranges, area: area(v)});
        })(\(fullScreen));
        """
    }

    /// Moves the video `screenVideo` found last in this frame to `time`; '1' when it is still there.
    static func seekScreenVideo(to time: Double) -> String {
        "(function(){ var r = window.__wbSeekVideo, v = r && r.deref(); if (!v) { return '0'; }"
            + " try { v.currentTime = \(time.isFinite ? time : 0); } catch (err) { return '0'; } return '1'; })();"
    }

    /// The page's share image (`og:image`, else `twitter:image`) as an absolute address, or ''.
    static let shareImage = #"""
        (function(){
          var m = document.querySelector('meta[property="og:image"], meta[name="og:image"], meta[name="twitter:image"]');
          if (!m || !m.content) { return ''; }
          try { return new URL(m.content, document.baseURI).href; } catch (err) { return ''; }
        })();
        """#

    /// Pauses the page's media and YouTube and Vimeo embeds (`PageFunctions.pauseEverything`), for
    /// a WebKit without `pauseAllMediaPlayback`. Returns "media,embeds".
    static let pauseEverything =
        "(function(){ return (\(PageFunctions.pauseEverything))(document, \(PageFunctions.embedPauseRules)); })();"

    /// The video at page point (x, y) in CSS pixels, or with no point the page's main video,
    /// as `PageVideo` JSON. Empty when the main frame has no video.
    static func pickVideo(x: Double?, y: Double?) -> String {
        let point = x.flatMap { x in y.map { "\(x), \($0)" } } ?? "null, null"
        return "(function(){ return window.__wbVideo ? window.__wbVideo.pick(\(point)) : ''; })();"
    }

    /// What a Select at page point (x, y) in CSS pixels means: `SelectedVideo` JSON, or empty.
    static func selectedVideo(x: Double, y: Double) -> String {
        "(function(){ return window.__wbVideo && window.__wbVideo.at ? window.__wbVideo.at(\(x), \(y)) : ''; })();"
    }

    /// The video `id` (`PageVideo` JSON), or empty once it is gone.
    static func describeVideo(id: String) -> String {
        "(function(){ return window.__wbVideo ? window.__wbVideo.describe(\(JavaScript.stringLiteral(id))) : ''; })();"
    }

    /// Plays and pauses the video `id`, so a `preload=none` one picks its source.
    static func primeVideo(id: String) -> String {
        "(function(){ return window.__wbVideo ? window.__wbVideo.prime(\(JavaScript.stringLiteral(id))) : '0'; })();"
    }

    /// Clicks the play control of the video `id`, else what is at page point (x, y).
    static func activateVideo(id: String, x: Double?, y: Double?) -> String {
        let point = x.flatMap { x in y.map { "\(x), \($0)" } } ?? "null, null"
        let call = "window.__wbVideo.activate(\(JavaScript.stringLiteral(id)), \(point))"
        return "(function(){ return window.__wbVideo ? \(call) : ''; })();"
    }

    /// Pauses the video while the native player shows it; `like` (Full Screen Like an iPhone) tells
    /// the page it went full screen. Answers each text track's `showing` after that, as JSON.
    static func pauseVideo(id: String, like: Bool) -> String {
        let call = "window.__wbVideo.pause(\(JavaScript.stringLiteral(id)), \(like))"
        return "(function(){ return window.__wbVideo ? \(call) : ''; })();"
    }

    /// Fills the screen with the page's own video (a `blob:` source AVPlayer cannot open).
    static func fillVideo(id: String) -> String {
        "(function(){ return window.__wbVideo ? window.__wbVideo.fill(\(JavaScript.stringLiteral(id))) : '0'; })();"
    }

    /// Puts a video `fillVideo` enlarged back where it was.
    static let unfillVideo = "(function(){ return window.__wbVideo ? window.__wbVideo.unfill() : '0'; })();"

    /// Moves the video to `time` and sets its `playbackRate` to `rate` after the native player
    /// closes; nil leaves either as it is. `length` is the video's as the player found it, nil for
    /// none (`PageVideo.lengths`). `like` tells the page its video left full screen.
    static func restoreVideo(id: String, time: Double?, rate: Double?, length: Double?, like: Bool) -> String {
        let id = JavaScript.stringLiteral(id)
        let call = "window.__wbVideo.restore(\(id), \(time ?? -1), \(rate ?? -1), \(length ?? -1), \(like))"
        return "(function(){ return window.__wbVideo ? \(call) : '0'; })();"
    }

    /// One step of the hand-back ladder on the video `id` (`HandbackReattach`): `step` indexes
    /// `HandbackReattach.schedule`, `time` is the player's position (nil for none), `live` and
    /// `play` say whether it is a live stream that plays again. Answers the report as JSON.
    static func reattachVideo(id: String, step: Int, time: Double?, live: Bool, play: Bool) -> String {
        let options = "{step: \(step), time: \(time ?? -1), live: \(live), play: \(play)}"
        let call = "window.__wbVideo.reattach(\(JavaScript.stringLiteral(id)), \(options))"
        return "(function(){ return window.__wbVideo ? \(call) : ''; })();"
    }

    /// What the hover test and link magnetism count as clickable.
    static let clickableSelector =
        "a[href],button,input,select,textarea,label,summary,[onclick],[role=button],[role=link],[role=tab],[role=menuitem],\(PageFunctions.editableSelector),[tabindex]"

    /// Returns "1" when the element at page point (x, y), in CSS pixels, is interactive. It looks
    /// into open shadow roots and same-origin frames (`PageFunctions.deepElement`).
    static func hoverTest(x: Double, y: Double) -> String {
        """
        (function(x,y){
          var hit = (\(PageFunctions.deepElement))(document, x - window.scrollX, y - window.scrollY);
          if (!hit) { return '0'; }
          var e = hit.el;
          if (e.closest && e.closest('\(clickableSelector)')) { return '1'; }
          try { if (e.ownerDocument.defaultView.getComputedStyle(e).cursor === 'pointer') { return '1'; } } catch (err) {}
          return '0';
        })(\(x),\(y));
        """
    }

    /// Keyboard mode's script route (`KeyDelivery.script`): a keyboard event for `key` at the element
    /// with focus (`PageFunctions.sendKey`). Runs in the pointer world, which shares the page's DOM:
    /// the page's listeners get the event, with `isTrusted` false.
    static func key(_ key: PageKey, event: KeyEvent) -> String? {
        let type: String
        var isRepeat = false
        switch event {
        case .keydown(let repeats):
            type = "keydown"
            isRepeat = repeats
        case .keypress: type = "keypress"
        case .keyup: type = "keyup"
        case .webKitPress: return nil
        }
        return """
            (\(PageFunctions.sendKey))(document, \(JavaScript.stringLiteral(key.key)), \(key.keyCode), \
            \(JavaScript.stringLiteral(type)), \(isRepeat));
            """
    }

    /// The clickable elements' boxes around page point (x, y), within about `radius` CSS pixels,
    /// as JSON `[{l, t, r, b}]` in page coordinates, for Snap to Links (`PointerMagnet`).
    static func clickableBoxes(x: Double, y: Double, radius: Double) -> String {
        """
        (function(x,y,r){
          var out = (\(PageFunctions.clickableBoxes))(\(PageFunctions.deepElement), document, x - window.scrollX,
            y - window.scrollY, r, '\(clickableSelector)');
          for (var i = 0; i < out.length; i++) {
            out[i].l += window.scrollX; out[i].r += window.scrollX; out[i].t += window.scrollY; out[i].b += window.scrollY;
          }
          return JSON.stringify(out);
        })(\(x),\(y),\(radius));
        """
    }

    // MARK: Smart focus

    /// Every element the link ring can reach in this frame (`PageFunctions.linkTargets`), as
    /// `LinkTargets` JSON with the frame's scroll position, the ring's element's index (`cur`),
    /// and Select's hover marks (`PageFunctions.linkHoverMarks`: `trig`, and `a` on the targets
    /// that appeared since `hoverBase`). The elements are kept on this world's `window` for
    /// `linkReveal`. Run in the pointer world (the main frame and its same-origin frames) like
    /// the click.
    static func linkTargets(hoverBase: Bool = false) -> String {
        """
        (function(){
          \(linkTargetsBody(hoverBase: hoverBase))
        })();
        """
    }

    /// `linkTargets` in the frame from another origin at `path`, in its client world; another
    /// frame answers `{kind: 'wrongFrame'}` (`BrowserTab.runInFrame`).
    static func frameLinkTargets(path: String, hoverBase: Bool = false) -> String {
        """
        (function(path){
          if ((\(PageFunctions.framePath))(window) !== path) { return JSON.stringify({kind:'wrongFrame'}); }
          \(linkTargetsBody(hoverBase: hoverBase))
        })(\(JavaScript.stringLiteral(path)));
        """
    }

    private static func linkTargetsBody(hoverBase: Bool) -> String {
        """
        var res = (\(PageFunctions.linkTargets))(window, '\(PageFunctions.linkSelector)', '\(PageFunctions.linkWeakSelector)',
          \(PageFunctions.framePath));
          window.__wbLinks = res.els;
          window.__wbLinkKinds = res.items.map(function(m) { return m.k; });
          res.cur = window.__wbLinkFocus ? res.els.indexOf(window.__wbLinkFocus) : -1;
          res.trig = (\(PageFunctions.linkHoverMarks))(window, res.items, res.els, window.__wbLinkFocus || null, \(hoverBase));
          delete res.els;
          res.sx = window.scrollX;
          res.sy = window.scrollY;
          return JSON.stringify(res);
        """
    }

    /// The site's own Skip Intro, Skip Recap, Skip Ad and Next Episode controls (C23), from what
    /// smart focus can reach in this frame (`PageFunctions.linkTargets`: drawn, on screen, not
    /// covered, not disabled; under a modal only the modal's): each button or link whose name
    /// (`PageFunctions.linkName`) is at most 40 characters and starts with one of the kinds' names
    /// in any language (`PageControl.nameFilter`), with its middle and, for a link, where it goes,
    /// as `PageControlScan` JSON. That is a first pass; `PageControl.kind(named:)` decides. It also
    /// says whether the frame holds a film's player (`PageControlScan.holdsPlayer`), which lets
    /// another site's frame be asked. Nothing on the page changes: the ring's own list (`__wbLinks`) is left alone. `path` names
    /// a frame from another origin; nil is the main frame, in the pointer world like the click.
    static func pageControls(path: String?) -> String {
        """
        (function(path){
          if (path !== null && (\(PageFunctions.framePath))(window) !== path) { return JSON.stringify({kind:'wrongFrame'}); }
          var res = (\(PageFunctions.linkTargets))(window, '\(PageFunctions.linkSelector)', '\(PageFunctions.linkWeakSelector)',
            \(PageFunctions.framePath));
          var out = [], named = \(PageControl.nameFilter);
          for (var i = 0; i < res.items.length && out.length < 24; i++) {
            var m = res.items[i];
            if (m.o || (m.k !== 'b' && m.k !== 'l')) { continue; }
            var n = '';
            try { n = (\(PageFunctions.linkName))(res.els[i]); } catch (err) {}
            if (!n || n.length > 40 || !named(n)) { continue; }
            var el = res.els[i], h = el.tagName === 'A' ? String(el.href || '') : '';
            out.push({n: n, x: (m.l + m.r) / 2, y: (m.t + m.b) / 2, h: h});
          }
          var player = false, vids = (\(PageFunctions.deepVideos))(document), isAd = \(PageFunctions.looksLikeAdVideo);
          var area = window.innerWidth * window.innerHeight;
          for (var j = 0; j < vids.length && !player; j++) {
            var r = vids[j].getBoundingClientRect(), v = vids[j];
            player = area > 0 && r.width * r.height >= \(PageControlScan.playerShare) * area && !!(v.currentSrc || v.src)
              && !isAd(v);
          }
          return JSON.stringify({vw: window.innerWidth, vh: window.innerHeight, sx: window.scrollX, sy: window.scrollY,
            player: player, items: out, frames: res.frames});
        })(\(path.map(JavaScript.stringLiteral) ?? "null"));
        """
    }

    /// Puts the ring on element `index` of the last `linkTargets`: keeps it as the ring's
    /// element, scrolls the page's own scrolling boxes around it (`PageFunctions.revealInside`;
    /// the browser scrolls the page itself) and answers its box (`LinkReveal`), or '' when the
    /// element has gone. `path` names a frame from another origin; nil is the main frame.
    static func linkReveal(index: Int, path: String?) -> String {
        """
        (function(i, path){
          if (path !== null && (\(PageFunctions.framePath))(window) !== path) { return JSON.stringify({kind:'wrongFrame'}); }
          var el = (window.__wbLinks || [])[i];
          if (!el || !el.isConnected) { return ''; }
          window.__wbLinkFocus = el;
          window.__wbLinkFocusKind = (window.__wbLinkKinds || [])[i] || '';
          try { (\(PageFunctions.leaveField))(document, el); } catch (err) {}
          try { (\(PageFunctions.revealInside))(\(PageFunctions.scrollChain), \(PageFunctions.linkBox), el, 24); } catch (err) {}
          \(linkAnswer)
        })(\(index), \(path.map(JavaScript.stringLiteral) ?? "null"));
        """
    }

    /// The ring's element's box now (`LinkReveal`), or '' when it has gone or is no longer drawn.
    static func linkRect(path: String?) -> String {
        """
        (function(path){
          if (path !== null && (\(PageFunctions.framePath))(window) !== path) { return JSON.stringify({kind:'wrongFrame'}); }
          var el = window.__wbLinkFocus;
          if (!el || !el.isConnected) { return ''; }
          \(linkAnswer)
        })(\(path.map(JavaScript.stringLiteral) ?? "null"));
        """
    }

    // MARK: The link menu

    /// The link (`PageFunctions.linkAround`) around the element at page point (x, y), in CSS
    /// pixels, as `LinkActions.Link` JSON (`{u, n}`: WebKit's resolved address and the link's name),
    /// or '' for none. On a frame from another origin it answers a frame target, as the click does
    /// (`FrameClickTarget`), and the browser asks that frame with `frameLinkAt`. Run in the pointer
    /// world, like the click, so the page cannot change what it reads.
    static func linkAt(x: Double, y: Double) -> String {
        """
        (function(x,y){
          x -= window.scrollX;
          y -= window.scrollY;
        \(linkAtBody)
        })(\(x),\(y));
        """
    }

    /// `linkAt` in the frame from another origin at `target`, in its client world, the point scaled
    /// by the frame's own width over its box's, as `frameClick` does.
    static func frameLinkAt(_ target: FrameClickTarget) -> String {
        """
        (function(path,x,y,w){
          if ((\(PageFunctions.framePath))(window) !== path) { return JSON.stringify({kind:'wrongFrame'}); }
          var scale = window.innerWidth > 0 && w > 0 ? w / window.innerWidth : 1;
          if (!(scale > 0.05 && scale < 20)) { scale = 1; }
          x /= scale;
          y /= scale;
        \(linkAtBody)
        })(\(JavaScript.stringLiteral(target.path)),\(target.x),\(target.y),\(target.width));
        """
    }

    private static let linkAtBody = """
          var hit = (\(PageFunctions.deepElement))(document, x, y);
          if (!hit) { return ''; }
          var e = hit.el, tag = (e.tagName || '').toUpperCase();
          if (tag === 'IFRAME' || tag === 'FRAME') {
            var inside = null;
            try { inside = e.contentDocument; } catch (err) { inside = null; }
            if (!inside) {
              var target = (\(PageFunctions.framePoint))(\(PageFunctions.framePath), e, hit.x, hit.y);
              if (target) { target.kind = 'frame'; return JSON.stringify(target); }
            }
          }
          \(linkAnswerOf("e"))
        """

    /// The link around the ring's element (`window.__wbLinkFocus`), as `linkAt` answers. `path`
    /// names the frame from another origin that holds the ring's element; nil is the main frame, in
    /// the pointer world.
    static func ringLink(path: String?) -> String {
        """
        (function(path){
          if (path !== null && (\(PageFunctions.framePath))(window) !== path) { return JSON.stringify({kind:'wrongFrame'}); }
          var e = window.__wbLinkFocus;
          if (!e || !e.isConnected) { return ''; }
          \(linkAnswerOf("e"))
        })(\(path.map(JavaScript.stringLiteral) ?? "null"));
        """
    }

    private static func linkAnswerOf(_ element: String) -> String {
        """
        var a = (\(PageFunctions.linkAround))(\(element));
          if (!a) { return ''; }
          var name = '';
          try { name = (\(PageFunctions.linkName))(a); } catch (err) {}
          return JSON.stringify({u: (\(PageFunctions.linkAddress))(a), n: name});
        """
    }

    /// The ring's element's answer (`LinkReveal`): its box, a name (a player with none of its own
    /// gets `PageFunctions.playerName`), its corner, whether it is a player (`m`), and whether a
    /// modal now covers it (`out`, `PageFunctions.linkOutsideModal`).
    private static let linkAnswer = """
        var b = (\(PageFunctions.linkBox))(el, null);
          if (!b) { return ''; }
          var name = '', corner = 0, player = window.__wbLinkFocusKind === 'm', out = false;
          try { name = (\(PageFunctions.linkName))(el); } catch (err) {}
          try { if (!name && player) { name = (\(PageFunctions.playerName))(el); } } catch (err) {}
          try { corner = (\(PageFunctions.linkCorner))(el); } catch (err) {}
          try { out = (\(PageFunctions.linkOutsideModal))(window, el, '\(PageFunctions.linkSelector)'); } catch (err) {}
          return JSON.stringify({l: b.l, t: b.t, r: b.r, b: b.b, sx: window.scrollX, sy: window.scrollY,
                                 vw: window.innerWidth, n: name, rr: corner, m: player ? 1 : 0, out: out ? 1 : 0});
        """

    /// Simulates a full mouse click at page point (x, y), in CSS pixels. Returns JSON describing
    /// what was hit so native code can present a keyboard or picker for form controls. A text
    /// field or sign-in form also reports the page's `location.origin`, which names the prompt
    /// and which the fill (`PageFill`) checks again before it writes anything.
    ///
    /// It looks into open shadow roots and same-origin frames (`PageFunctions.deepElement`), so a
    /// field in a same-origin frame is reached; its origin is the page's. A frame from another
    /// origin cannot be entered from here: the script answers `{kind: 'frame', path, x, y, w, h}`
    /// (`FrameClickTarget`) and the browser runs `frameClick` in that frame. Run it, and the
    /// fill, select and Send Enter scripts that read the state it leaves on `window`, in the
    /// client world (`BrowserTab.evaluateIsolated`), where the page cannot change what they see.
    ///
    /// The click itself is `PageFunctions.mouseClick`: the full pointer and mouse sequence at the
    /// point, `detail` set to 1, or 2 for the second click of a double click (which then also
    /// sends `dblclick`). With `dispatch` false the script answers as usual but sends no events:
    /// the browser runs it first to learn what the click lands on, then again to click, or has
    /// WebKit click instead (Trusted Clicks, `TrustedClick` in BrowserCore). A click or toggle
    /// answer carries the link it lands on (`link`, `doc`: `ClickedLink`), and, once the events
    /// went out, whether the page cancelled the click (`cancelled`), for `PopupGuard`. Without
    /// dispatching, a link click also watches for the click event WebKit sends, which
    /// `clickCancelled` reads.
    static func click(x: Double, y: Double, detail: Int = 1, dispatch: Bool = true) -> String {
        """
        (function(x,y){
          x -= window.scrollX;
          y -= window.scrollY;
          var fields = true;
        \(clickBody(detail: detail, dispatch: dispatch))
        })(\(x),\(y));
        """
    }

    /// Finds what scrolls under page point (x, y), in CSS pixels, for the scroll anchor
    /// (`PageScroll.swift` in BrowserCore): the scrollable elements from the element there up to
    /// the page (`PageFunctions.scrollChain`), through open shadow roots, closed ones where the
    /// pointer world reaches them, and same-origin frames. They are kept on this world's `window`
    /// for `scrollStep`, out of the page's reach. Answers `{kind: 'elements', count}`,
    /// `{kind: 'page'}` for none, or, on a frame from another origin, a frame target with the
    /// frame's scale (`ScrollAnchorTarget`), which the browser asks with `frameScrollAnchor`.
    static func scrollAnchor(x: Double, y: Double) -> String {
        """
        (function(x,y){
          window.__wbScroll = null;
          var hit = (\(PageFunctions.deepElement))(document, x - window.scrollX, y - window.scrollY);
          if (!hit) { return JSON.stringify({kind:'page'}); }
          var e = hit.el, tag = (e.tagName || '').toUpperCase();
          if (tag === 'IFRAME' || tag === 'FRAME') {
            var inside = null;
            try { inside = e.contentDocument; } catch (err) { inside = null; }
            if (!inside) {
              var target = (\(PageFunctions.framePoint))(\(PageFunctions.framePath), e, hit.x, hit.y);
              if (target) { target.kind = 'frame'; target.s = hit.s; return JSON.stringify(target); }
            }
          }
          var chain = (\(PageFunctions.scrollChain))(e, hit.s);
          if (!chain.length) { return JSON.stringify({kind:'page'}); }
          window.__wbScroll = chain;
          return JSON.stringify({kind:'elements', count: chain.length});
        })(\(x),\(y));
        """
    }

    /// `scrollAnchor` in the frame from another origin that the anchor in the frame holding it
    /// landed on (`target`), whose box is `scale` pixels of the top viewport per unit. The frame
    /// checks its path, as `frameClick` does, scales the point by its own width over the box's,
    /// and keeps its chain, its own page last, in its client world. A frame inside it from yet
    /// another origin answers with a target of its own, its scale multiplied on.
    static func frameScrollAnchor(_ target: FrameClickTarget, scale: Double) -> String {
        """
        (function(path,x,y,w,base){
          if ((\(PageFunctions.framePath))(window) !== path) { return JSON.stringify({kind:'wrongFrame'}); }
          window.__wbScroll = null;
          var k = window.innerWidth > 0 && w > 0 ? w / window.innerWidth : 1;
          if (!(k > 0.05 && k < 20)) { k = 1; }
          var hit = (\(PageFunctions.deepElement))(document, x / k, y / k);
          var e = hit ? hit.el : document.documentElement, s = base * k * (hit ? hit.s : 1);
          var tag = (e.tagName || '').toUpperCase();
          if (hit && (tag === 'IFRAME' || tag === 'FRAME')) {
            var inside = null;
            try { inside = e.contentDocument; } catch (err) { inside = null; }
            if (!inside) {
              var target = (\(PageFunctions.framePoint))(\(PageFunctions.framePath), e, hit.x, hit.y);
              if (target) { target.kind = 'frame'; target.s = s; return JSON.stringify(target); }
            }
          }
          var chain = (\(PageFunctions.scrollChain))(e, s);
          if (!chain.length) { return JSON.stringify({kind:'page'}); }
          window.__wbScroll = chain;
          return JSON.stringify({kind:'elements', count: chain.length});
        })(\(JavaScript.stringLiteral(target.path)),\(target.x),\(target.y),\(target.width),\(scale));
        """
    }

    /// `PageFunctions.settleFixed` in the top window.
    static let settleFixed = "(\(PageFunctions.settleFixed))(window);"

    /// One scroll of (dx, dy) pixels of the top viewport through the chain `scrollAnchor` kept
    /// (`PageFunctions.scrollAlong`), in the world and frame that kept it. Answers what is left for
    /// the page as "x,y", or `none` when the chain is gone or its elements left the page.
    static func scrollStep(dx: Double, dy: Double, smooth: Bool) -> String {
        """
        (function(dx,dy,smooth){
          var chain = window.__wbScroll;
          if (!chain || !chain.length || !chain[0].el.isConnected) { return 'none'; }
          return (\(PageFunctions.scrollAlong))(chain, dx, dy, smooth).join(',');
        })(\(dx),\(dy),\(smooth));
        """
    }

    /// A page jump through the kept chain: `fx` and `fy` are fractions of the first scrolling
    /// element's box (`PageFunctions.scrollJump`), scrolled smoothly. Answers as `scrollStep`, with
    /// the fraction the page jumps on each axis: 0 where an element moved at all (a jump that
    /// reaches a panel's end stops there, it does not also jump the page), the whole one where none
    /// could.
    static func scrollJump(fx: Double, fy: Double) -> String {
        """
        (function(fx,fy){
          var chain = window.__wbScroll;
          if (!chain || !chain.length || !chain[0].el.isConnected) { return 'none'; }
          var d = (\(PageFunctions.scrollJump))(chain, fx, fy);
          if (!d[0] && !d[1]) { return fx + ',' + fy; }
          var rest = (\(PageFunctions.scrollAlong))(chain, d[0], d[1], true);
          return [d[0] && rest[0] !== d[0] ? 0 : fx, d[1] && rest[1] !== d[1] ? 0 : fy].join(',');
        })(\(fx),\(fy));
        """
    }

    /// Whether the chain `scrollAnchor` kept is at its top (`PageFunctions.scrollAtTop`): "1" or
    /// "0", or `none` when it is gone. A chain with nothing in it is the page's, and at its top.
    static let scrollChainAtTop = """
        (function(){
          var chain = window.__wbScroll;
          if (!chain || !chain.length) { return '1'; }
          if (!chain[0].el.isConnected) { return 'none'; }
          return (\(PageFunctions.scrollAtTop))(chain) ? '1' : '0';
        })();
        """

    /// After WebKit clicked a link the click script found (Trusted Clicks): "true" when the page
    /// cancelled that click, "false" when it did not, "" when no click event reached the link's
    /// window. Run it in the world the click script ran in (`BrowserTab.evaluatePointer`).
    static let clickCancelled = """
        (function(){
          var e = window.__wbClickSeen;
          window.__wbClickSeen = null;
          return e ? (e.defaultPrevented ? 'true' : 'false') : '';
        })();
        """

    /// The click of `click(x:y:detail:)`, run in the frame from another origin that a click in the
    /// frame holding it landed on (`target`). The frame first checks that it is the frame at
    /// `target.path`, else answers `{kind: 'wrongFrame'}`; it scales the point by its own width
    /// over the box's (`PageFunctions.framePoint`). Fields are clicked like anything else: the
    /// text prompt and its fill work only in the main frame and its same-origin frames, so a
    /// field in such a frame gets focus and the click, not the prompt. A frame inside it from yet
    /// another origin answers with a target of its own.
    static func frameClick(_ target: FrameClickTarget, detail: Int = 1, dispatch: Bool = true) -> String {
        """
        (function(path,x,y,w){
          if ((\(PageFunctions.framePath))(window) !== path) { return JSON.stringify({kind:'wrongFrame'}); }
          var scale = window.innerWidth > 0 && w > 0 ? w / window.innerWidth : 1;
          if (!(scale > 0.05 && scale < 20)) { scale = 1; }
          x /= scale;
          y /= scale;
          var fields = false;
        \(clickBody(detail: detail, dispatch: dispatch))
        })(\(JavaScript.stringLiteral(target.path)),\(target.x),\(target.y),\(target.width));
        """
    }

    /// The click at viewport point (x, y) of the frame it runs in, with `fields` saying whether a
    /// text field, sign-in form or `<select>` gets the browser's prompt. Without `dispatch` it
    /// finds and answers the same but sends no mouse events.
    private static func clickBody(detail: Int, dispatch: Bool = true) -> String {
        """
          // A sign-in form: the clicked field is its only visible password field, or the
          // text field just before it. Returns the username (may be null) and password inputs.
          function __wbLoginFields(field) {
            var visible = \(PageFunctions.isUsableField);
            var scope = field.form || field.ownerDocument || document;
            var inputs = Array.prototype.filter.call(scope.querySelectorAll('input'), visible);
            var passwords = inputs.filter(function(el) { return (el.type || '').toLowerCase() === 'password'; });
            if (passwords.length !== 1) { return null; }
            var pass = passwords[0];
            var user = null;
            var userTypes = ['text','email','tel',''];
            for (var i = inputs.indexOf(pass) - 1; i >= 0; i--) {
              if (userTypes.indexOf((inputs[i].getAttribute('type') || '').toLowerCase()) >= 0) { user = inputs[i]; break; }
            }
            if (field !== pass && field !== user) { return null; }
            return {user: user, pass: pass};
          }
          var hit = (\(PageFunctions.deepElement))(document, x, y);
          if (!hit) { return JSON.stringify({kind:'none'}); }
          var e = hit.el, view = (e.ownerDocument && e.ownerDocument.defaultView) || window;
          x = hit.x;
          y = hit.y;
          // A frame from another origin: deepElement stopped at the frame element. Hand the
          // browser the frame's path and the point in it, and it runs this click there.
          var hitTag = (e.tagName || '').toUpperCase();
          if (hitTag === 'IFRAME' || hitTag === 'FRAME') {
            var inside = null;
            try { inside = e.contentDocument; } catch (err) { inside = null; }
            if (!inside) {
              var target = (\(PageFunctions.framePoint))(\(PageFunctions.framePath), e, x, y);
              if (target) { target.kind = 'frame'; return JSON.stringify(target); }
            }
          }
          var textTypes = ['text','search','email','url','tel','password','number',''];
          // Date and time fields get the same prompt, which writes the field's own form
          // (`DateFieldText`): tvOS has no date picker for them.
          var dateTypes = ['date','time','datetime-local','month','week'];
          var field = e.closest ? e.closest('input,textarea,select') : null;
          // An editable element as the page renders it: contenteditable with no value, true or
          // plaintext-only, or inside one. The prompt fills the outermost editable ancestor.
          if (!field && e.isContentEditable) {
            field = e;
            var root = (field.ownerDocument || document).documentElement;
            while (field.parentElement && field.parentElement !== root && field.parentElement.isContentEditable) {
              field = field.parentElement;
            }
          }
          if (field && fields) {
            var tag = field.tagName.toLowerCase();
            var type = (field.getAttribute('type') || '').toLowerCase();
            if (tag === 'select') {
              \(ActiveField.remember)
              var opts = [];
              for (var i = 0; i < field.options.length; i++) { opts.push(field.options[i].text); }
              return JSON.stringify({kind:'select', options:opts, selected:field.selectedIndex});
            }
            if (tag === 'input' && textTypes.indexOf(type) >= 0) {
              var login = __wbLoginFields(field);
              if (login) {
                window.__wbLogin = login;
                return JSON.stringify({kind:'login', username: login.user ? login.user.value : null,
                                       newPassword: (login.pass.getAttribute('autocomplete') || '') === 'new-password',
                                       origin: location.origin});
              }
            }
            var typed = tag === 'input' && (textTypes.indexOf(type) >= 0 || dateTypes.indexOf(type) >= 0);
            if (tag === 'textarea' || field.isContentEditable || typed) {
              \(ActiveField.remember)
              try { field.focus(); } catch (err) {}
              var label = field.getAttribute('aria-label') || field.getAttribute('placeholder') || field.getAttribute('name') || field.getAttribute('title') || '';
              if (!label) { label = (\(PageFunctions.labelText))(field.ownerDocument || document, field); }
              var value = field.isContentEditable ? field.innerText : field.value;
              return JSON.stringify({kind:'text', value:value || '', inputType: field.isContentEditable ? 'text' : (tag === 'textarea' ? 'textarea' : type || 'text'), label:label || '', hasForm: !!field.form, autocomplete: (field.getAttribute('autocomplete') || '').toLowerCase(), origin: location.origin});
            }
          }
          // The link the click lands on, for the pop-up rule (`PopupGuard`): read here, in the
          // browser's world, before the events go out, so the page neither sees the lookup nor
          // gets to move the link first. Then whether the page cancelled the click.
          var answer = {kind: field && field.tagName.toLowerCase() === 'input' ? 'toggle' : 'click'};
          var link = null;
          try { link = (\(PageFunctions.clickedLink))(e); } catch (err) {}
          if (link) { answer.link = link.href; answer.doc = link.doc; }
          if (\(dispatch)) {
            answer.cancelled = false;
            try { answer.cancelled = (\(PageFunctions.mouseClick))(e, view, x, y, \(detail)) === true; } catch (err) {}
          } else if (link) {
            // WebKit may send this click (Trusted Clicks): keep the next click event the link's
            // window sees, for `clickCancelled` to read once every handler has run.
            window.__wbClickSeen = null;
            var watched = view, watch = function(ev) {
              window.__wbClickSeen = ev;
              watched.removeEventListener('click', watch, true);
            };
            watched.addEventListener('click', watch, true);
          }
          return JSON.stringify(answer);
        """
    }

    /// Drag mode: grabs what is under page point (x, y) with pointerdown and mousedown, if it is
    /// something that is dragged (`PageFunctions.grabKind`). Returns the kind grabbed, or "" when
    /// nothing was grabbed. The grab is kept on the client world's `window` for `dragStep`; run
    /// both there.
    static func grabStart(x: Double, y: Double) -> String {
        """
        (function(x,y){
          window.__wbGrab = null;
          x -= window.scrollX;
          y -= window.scrollY;
          var hit = (\(PageFunctions.deepElement))(document, x, y);
          if (!hit) { return ''; }
          var el = hit.el, view = (el.ownerDocument && el.ownerDocument.defaultView) || window;
          var kind = (\(PageFunctions.grabKind))(el, view);
          if (!kind) { return ''; }
          if (kind === 'range') { el = el.closest('input[type=range]'); }
          var g = {el: el, view: view, kind: kind, s: hit.s, ox: hit.ox, oy: hit.oy};
          window.__wbGrab = g;
          try { (\(PageFunctions.dragStep))(\(PageFunctions.rangeValue), g, 'down', el, hit.x, hit.y); } catch (err) {}
          return kind;
        })(\(x),\(y));
        """
    }

    /// Moves the grab to page point (x, y) (`phase` "move"), or drops it there ("up"). The events
    /// go to the element under the point when it is in the grabbed element's document, else to
    /// the grabbed element; a range input always gets them. Returns "1", or "0" when the page no
    /// longer holds a grab (it navigated, or the element went away).
    static func dragStep(x: Double, y: Double, phase: String) -> String {
        """
        (function(x,y,phase){
          var g = window.__wbGrab;
          if (!g || !g.el || !g.el.isConnected) { window.__wbGrab = null; return '0'; }
          x -= window.scrollX;
          y -= window.scrollY;
          var target = g.el;
          if (g.kind !== 'range') {
            var hit = (\(PageFunctions.deepElement))(document, x, y);
            if (hit && hit.el.ownerDocument === g.el.ownerDocument) { target = hit.el; }
          }
          try { (\(PageFunctions.dragStep))(\(PageFunctions.rangeValue), g, phase, target, (x - g.ox) / g.s, (y - g.oy) / g.s); } catch (err) {}
          if (phase === 'up') { window.__wbGrab = null; }
          return '1';
        })(\(x),\(y),\(JavaScript.stringLiteral(phase)));
        """
    }

    /// Finds every match of `query` on the page and keeps them as ranges in the client world
    /// (`window.__wbFind`), the current one none yet. Returns the count. Nothing goes into the
    /// page: no element, no style, no selection, no custom highlight, all of which the page's
    /// scripts can read (docs/bugs/2026-11-16-find-on-page-shows-query.md). WebKit shows the
    /// matches (`BrowserWebView.markFindMatches`) and the browser rings the current one.
    /// This, `findCount`, `findStep`, `findRect` and `findClear` run in the client world only
    /// (`BrowserTab.evaluateClientWorld`): the query is what the user typed, and in the page's
    /// world the page would read it by replacing `toLowerCase`
    /// (docs/bugs/2026-11-16-page-reads-typed-address.md).
    ///
    /// Over the JSON viewer's tree the viewer searches the answer it parsed instead
    /// (`window.__wbTextViewerFind`, text-viewer.js), folded rows included; `findStep` then opens the
    /// way to a match and keeps its range.
    static func find(_ query: String) -> String {
        """
        (function(q){
          window.__wbFind = null;
          q = q.toLowerCase();
          if (!q) { return '0'; }
          var tree = window.__wbTextViewerFind && window.__wbTextViewerFind(q, \(PageFind.maxMatches));
          if (tree) {
            window.__wbFind = {ranges: new Array(tree.count).fill(null), index: -1, reveal: tree.reveal};
            return String(tree.count);
          }
          var skip = {SCRIPT:1, STYLE:1, NOSCRIPT:1, TEXTAREA:1, INPUT:1, SELECT:1};
          var rendered = \(PageFunctions.isRendered);
          var walker = document.createTreeWalker(document.body || document.documentElement, NodeFilter.SHOW_TEXT, {
            acceptNode: function(n) {
              var p = n.parentNode;
              if (!p || skip[p.nodeName] || !n.nodeValue || n.nodeValue.toLowerCase().indexOf(q) < 0) { return NodeFilter.FILTER_REJECT; }
              return rendered(p) ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT;
            }
          });
          var ranges = [], n;
          while (ranges.length < \(PageFind.maxMatches) && (n = walker.nextNode())) {
            var text = n.nodeValue.toLowerCase(), at = text.indexOf(q);
            while (at >= 0 && ranges.length < \(PageFind.maxMatches)) {
              var r = document.createRange();
              r.setStart(n, at);
              r.setEnd(n, at + q.length);
              ranges.push(r);
              at = text.indexOf(q, at + q.length);
            }
          }
          window.__wbFind = {ranges: ranges, index: -1};
          return String(ranges.length);
        })(\(JavaScript.stringLiteral(query)));
        """
    }

    /// How many matches `query` has on the page, as `find` would count them, without keeping any: the
    /// search screen's Find on This Page row shows it while the person types.
    static func findCount(_ query: String) -> String {
        """
        (function(q){
          q = q.toLowerCase();
          if (!q) { return '0'; }
          var tree = window.__wbTextViewerFind && window.__wbTextViewerFind(q, \(PageFind.maxMatches));
          if (tree) { return String(tree.count); }
          var skip = {SCRIPT:1, STYLE:1, NOSCRIPT:1, TEXTAREA:1, INPUT:1, SELECT:1};
          var rendered = \(PageFunctions.isRendered);
          var walker = document.createTreeWalker(document.body || document.documentElement, NodeFilter.SHOW_TEXT, {
            acceptNode: function(n) {
              var p = n.parentNode;
              if (!p || skip[p.nodeName] || !n.nodeValue || n.nodeValue.toLowerCase().indexOf(q) < 0) { return NodeFilter.FILTER_REJECT; }
              return rendered(p) ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT;
            }
          });
          var count = 0, n;
          while (count < \(PageFind.maxMatches) && (n = walker.nextNode())) {
            var text = n.nodeValue.toLowerCase(), at = text.indexOf(q);
            while (at >= 0 && count < \(PageFind.maxMatches)) { count++; at = text.indexOf(q, at + q.length); }
          }
          return String(count);
        })(\(JavaScript.stringLiteral(query)));
        """
    }

    /// Moves to the next (1) or previous (-1) match and scrolls the page's own scrolling boxes
    /// around it to show it (`PageFunctions.revealInside`; the browser scrolls the page itself).
    /// Answers the match as `PageFind.Match` JSON, or '' with no matches; `o` when the JSON
    /// viewer drew or opened rows to show it, which WebKit's overlay has not marked yet.
    static func findStep(_ delta: Int) -> String {
        """
        (function(d){
          var f = window.__wbFind;
          if (!f || !f.ranges.length) { return ''; }
          f.index = (f.index + d + f.ranges.length) % f.ranges.length;
          var shown = f.reveal ? f.reveal(f.index) : null;
          if (shown) { f.ranges[f.index] = shown.range; }
          var changed = !!(shown && shown.changed);
          var range = f.ranges[f.index], el = range.startContainer.parentElement;
          var box = function() { return (\(PageFunctions.linkBox))(range, null); };
          try { if (el) { (\(PageFunctions.revealInside))(\(PageFunctions.scrollChain), box, el, 24); } } catch (err) {}
          \(findAnswer)
        })(\(delta));
        """
    }

    /// The current match where it is now, as `findStep` answers it, without moving: the ring
    /// follows it after a scroll or a change of the page.
    static let findRect = """
        (function(){
          var f = window.__wbFind;
          if (!f || f.index < 0 || !f.ranges[f.index]) { return ''; }
          var range = f.ranges[f.index], changed = false;
          \(findAnswer)
        })();
        """

    /// `{i, n}` (and `o`, `findStep`) for `f.index` of `f.ranges`, with the box of `range` in the viewport and the page's
    /// scroll (`{l, t, r, b, sx, sy}`) while it is drawn (`PageFind.Match`).
    private static let findAnswer = """
        var out = {i: f.index + 1, n: f.ranges.length}, b = null;
          if (changed) { out.o = 1; }
          try { b = (\(PageFunctions.linkBox))(range, null); } catch (err) {}
          if (b) { out.l = b.l; out.t = b.t; out.r = b.r; out.b = b.b; out.sx = window.scrollX; out.sy = window.scrollY; }
          return JSON.stringify(out);
        """

    /// Forgets the matches. The page held none of them.
    static let findClear = "(function(){ window.__wbFind = null; return '1'; })();"

    static func selectOption(_ index: Int) -> String {
        """
        (function(i){
          var f = window.__wbFocused;
          if (!f || f.tagName.toLowerCase() !== 'select') { return '0'; }
          f.selectedIndex = i;
          f.dispatchEvent(new Event('input', {bubbles:true}));
          f.dispatchEvent(new Event('change', {bubbles:true}));
          return '1';
        })(\(index));
        """
    }

    /// The page's layout at zoom 1 for Fit to Width (`FitToWidth.Layout` as JSON): the viewport,
    /// the document's scroll width and the boxes of the outer elements (six levels under the
    /// body, at most 800 looked at), at least a fifth of the viewport wide. The root's zoom is set
    /// to 1 for the measurement and put back in the same run, so nothing is drawn in between.
    static let layoutBoxes = #"""
        (function(){
          var root = document.documentElement, body = document.body;
          if (!body) { return ''; }
          var px = function(v) { return parseFloat(v) || 0; };
          // The margins, borders and padding of the full-width ancestors, which grow with the zoom.
          var gutter = function(el) {
            var sum = 0;
            for (var a = el.parentElement; a && a !== root; a = a.parentElement) {
              var s = getComputedStyle(a), w = a.getBoundingClientRect().width;
              var m = px(s.marginLeft) + px(s.marginRight);
              if (Math.abs(w + m - vw) > 2) { continue; }
              sum += m + px(s.paddingLeft) + px(s.paddingRight) + px(s.borderLeftWidth) + px(s.borderRightWidth);
            }
            return sum;
          };
          var previous = root.style.zoom;
          root.style.zoom = '1';
          try {
            var vw = window.innerWidth, vh = window.innerHeight, sx = window.scrollX || 0;
            var boxes = [], queue = [], looked = 0;
            for (var c = body.firstElementChild; c; c = c.nextElementSibling) { queue.push([c, 1]); }
            while (queue.length && looked < 800) {
              var item = queue.shift(), el = item[0], depth = item[1];
              looked++;
              var r = el.getBoundingClientRect();
              if (r.width >= vw * 0.2 && r.height > 0 && boxes.length < 300) {
                boxes.push({x: r.left + sx, width: r.width, height: r.height, gutter: gutter(el)});
              }
              if (depth < 6) {
                for (var k = el.firstElementChild; k; k = k.nextElementSibling) { queue.push([k, depth + 1]); }
              }
            }
            return JSON.stringify({viewportWidth: vw, viewportHeight: vh, scrollWidth: root.scrollWidth, boxes: boxes});
          } finally {
            root.style.zoom = previous;
          }
        })();
        """#

    static func setZoom(_ zoom: Double) -> String {
        "(function(){ document.documentElement.style.zoom = '\(zoom)'; return '1'; })();"
    }

    /// The page's `<link rel="icon">` and `<link rel="apple-touch-icon">` elements as JSON
    /// (`DeclaredIcon` in BrowserCore). `href` comes back resolved against the page.
    static let declaredIcons = #"""
        (function(){
          var out = [];
          var links = document.querySelectorAll('link[rel][href]');
          for (var i = 0; i < links.length && out.length < 20; i++) {
            var l = links[i];
            var rel = (l.getAttribute('rel') || '').toLowerCase();
            if (rel.split(/\s+/).indexOf('icon') < 0 && rel.indexOf('apple-touch-icon') < 0) { continue; }
            out.push({href: l.href, rel: rel, sizes: l.getAttribute('sizes') || '', type: l.getAttribute('type') || ''});
          }
          return JSON.stringify(out);
        })();
        """#

    /// The address of the page's `<link rel="manifest">`, resolved against the page, or "".
    static let manifestLink = #"""
        (function(){
          var l = document.querySelector('link[rel~="manifest" i][href]');
          return l ? l.href : '';
        })();
        """#

    /// Mozilla's Readability (Browser/Resources/Readability, Apache-2.0), read from the bundle once:
    /// `isProbablyReaderable` after each load, `Readability` when Reader opens (`ReaderScript`).
    static let readability = bundledScript("Readability")
    static let readerable = bundledScript("Readability-readerable")

    /// The JSON and text viewer (Browser/Resources/TextViewer) and its look, read once
    /// (`TextViewer`, `BrowserTab.showTextViewer`).
    static let textViewer = bundledScript("text-viewer")
    static let textViewerStyle = Bundle.main.url(forResource: "text-viewer", withExtension: "css").flatMap {
        try? String(contentsOf: $0, encoding: .utf8)
    }

    private static func bundledScript(_ name: String) -> String? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "js") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}
