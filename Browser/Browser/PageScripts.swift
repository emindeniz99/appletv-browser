//
//  PageScripts.swift
//  Browser
//
//  JavaScript that the browser injects into pages. Scripts the app runs return a string
//  (often JSON); `bootstrap` runs in every page from the start and talks back through the
//  script message handler named `bridgeName`.
//

import BrowserCore
import Foundation

enum PageScripts {

    /// The script message handler the page posts `{cmd, value}` messages to.
    static let bridgeName = "__wbBridge"

    /// Runs at document start in every main frame, before the page's own scripts. Routes popups
    /// and target=_blank links to new tabs, and adds TV-friendly focus styling.
    static let bootstrap = #"""
        (function(){
          if (window.__wbInstalled) { return; }
          window.__wbInstalled = true;
          function send(cmd, value) {
            try {
              window.webkit.messageHandlers.__wbBridge.postMessage({cmd: cmd, value: String(value || '')});
            } catch (err) {}
          }
          window.__wbSend = send;
          window.open = function(u) {
            if (u) { var a = document.createElement('a'); a.href = u; send('open', a.href); }
            return null;
          };
          document.addEventListener('click', function(e) {
            var t = e.target;
            var a = t && t.closest ? t.closest('a[target]') : null;
            if (a && a.href && a.target !== '_self' && a.target !== '_parent' && a.target !== '_top' &&
                a.href.indexOf('javascript:') !== 0) {
              e.preventDefault();
              send('open', a.href);
            }
          }, true);
          // The page changed under the pointer (its DOM, or a scroll anywhere in it): one 'changed'
          // message per burst, so the browser checks the hover state again.
          var changed = (\#(PageFunctions.changeNotifier))(function() { send('changed', ''); }, setTimeout,
            clearTimeout, Date.now, 300, 1000);
          try {
            new MutationObserver(changed).observe(document, {childList: true, subtree: true, attributes: true,
              attributeFilter: ['class', 'style', 'hidden', 'disabled', 'href']});
          } catch (err) {}
          document.addEventListener('scroll', changed, true);
          function addStyle() {
            var style = document.createElement('style');
            style.textContent = '.__wb-focus{outline:4px solid rgba(10,132,255,.9)!important;outline-offset:2px!important;border-radius:4px}';
            (document.head || document.documentElement).appendChild(style);
          }
          // At document start there is no <head> yet.
          if (document.head) { addStyle(); } else { document.addEventListener('DOMContentLoaded', addStyle); }
        })();
        """#

    /// The script message handler any frame posts a video's full-screen request, and each video
    /// that starts playing, to.
    static let videoBridgeName = "__wbVideo"

    /// Runs at document start in every frame, embedded players included. tvOS WebKit hands a
    /// video's full screen to AVPlayerViewController, which refuses it ("the feature is not
    /// supported"), so the page then believes its video is full screen. Instead the page's
    /// full-screen request goes to the browser, which plays the video's source in its own
    /// AVPlayerViewController and writes the position back afterwards. `window.__wbVideo`
    /// gives the browser's scripts the frame's videos; an id per element (in a WeakMap, so a
    /// removed video can go) finds the same one again for the handback. The page gets no
    /// `webkitbeginfullscreen` or `webkitendfullscreen`: in tvOS 27.2, one fired from script
    /// stops WebKit drawing that video (see `PageFunctions.restoreEnlarged`).
    static let videoBridge = #"""
        (function(){
          var proto = window.HTMLVideoElement && HTMLVideoElement.prototype;
          if (!proto || window.__wbVideo) { return; }
          var ids = new WeakMap(), next = 1;
          function idOf(v) { var id = ids.get(v); if (!id) { id = String(next++); ids.set(v, id); } return id; }
          function byId(id) {
            var all = document.querySelectorAll('video');
            for (var i = 0; i < all.length; i++) { if (ids.get(all[i]) === id) { return all[i]; } }
            return null;
          }
          function info(v) {
            var sources = [], list = v.querySelectorAll('source');
            for (var i = 0; i < list.length; i++) { if (list[i].src) { sources.push(list[i].src); } }
            return {id: idOf(v), src: v.currentSrc || v.src || '', sources: sources, time: v.currentTime || 0,
                    duration: isFinite(v.duration) ? v.duration : -1, paused: v.paused || v.ended, rate: v.playbackRate || 1,
                    title: document.title || '', tracks: collectTracks(v, Date.now, \#(PageTextTrack.cueBudget)), preload: v.preload || '',
                    pageCaptionsOn: !!document.querySelector(\#(JavaScript.stringLiteral(PageVideo.pageCaptionsSelector)))};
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
          // middle. Null for none.
          function playControl(v) {
            var vr = v.getBoundingClientRect(), mx = (vr.left + vr.right) / 2, my = (vr.top + vr.bottom) / 2;
            for (var node = v.parentElement, depth = 0; node && depth < 4; node = node.parentElement, depth++) {
              var all = node.querySelectorAll('button, a, [role=button], [class], [aria-label], [title]');
              var best = null, bestDistance = Infinity;
              for (var i = 0; i < all.length; i++) {
                var el = all[i];
                if (el === v || el.contains(v) || !looksLikePlay(el)) { continue; }
                var r = el.getBoundingClientRect();
                if (r.width <= 0 || r.height <= 0) { continue; }
                var d = Math.abs((r.left + r.right) / 2 - mx) + Math.abs((r.top + r.bottom) / 2 - my);
                if (d < bestDistance) { bestDistance = d; best = el; }
              }
              if (best) { return best; }
            }
            return null;
          }
          var restoreEnlarged = \#(PageFunctions.restoreEnlarged);
          var reattachStep = \#(HandbackReattach.step), collectTracks = \#(PageTextTrack.collect);
          // The videos of `win` and of its same-origin frames, with rectangles in this window's
          // viewport. Another origin's frame throws on access and is left to its own button.
          function gather(win, path, ox, oy, depth, out) {
            var list = win.document.querySelectorAll('video');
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
          // The video under viewport point (cx, cy) of `win`, looking into same-origin frames.
          function hit(win, path, cx, cy, depth) {
            var e = win.document.elementFromPoint(cx, cy);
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
            // loop, ad} or ''. A video under the point counts in same-origin frames too; a play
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
                                     muted: !!(v.muted || v.volume === 0), loop: !!v.loop, ad: !!isAd(v)});
            },
            pause: function(id) {
              var r = route(window, id);
              if (r && r.win !== window) { return r.win.__wbVideo.pause(r.id); }
              var v = r && byId(r.id);
              if (!v) { return '0'; }
              v.pause();
              v.__wbNative = true;
              return '1';
            },
            restore: function(id, time, rate) {
              var r = route(window, id);
              if (r && r.win !== window) { return r.win.__wbVideo.restore(r.id, time, rate); }
              var v = r && byId(r.id);
              if (!v) { return '0'; }
              v.__wbNative = false;
              if (time >= 0) { try { v.currentTime = time; } catch (err) {} }
              if (rate > 0) { try { v.playbackRate = rate; } catch (err) {} }
              return '1';
            },
            // One step of the hand-back ladder (`HandbackReattach.step`) on video `id`, else on
            // this document's largest video, for a player that put a new element in its place.
            // JSON for `HandbackReattach.Report`.
            reattach: function(id, o) {
              var r = route(window, id);
              if (r && r.win !== window) { return r.win.__wbVideo.reattach(r.id, o); }
              var v = r && byId(r.id);
              if (!v) {
                var all = document.querySelectorAll('video'), area = 0;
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
          // Every full-screen entry point posts the video with the API that asked ('video' or
          // 'element'); the browser decides what opens (`FullScreenPlayer`). An element request
          // also makes the element full screen in WebKit (`PageFunctions.fullscreenRequests`).
          function post(v, via) {
            var message = info(v);
            message.via = via;
            try { window.webkit.messageHandlers.__wbVideo.postMessage(JSON.stringify(message)); } catch (err) {}
          }
          // The video a request means (`PageFunctions.fullscreenVideo`).
          var fullscreenVideo = \#(PageFunctions.fullscreenVideo), lastDown = null;
          ['pointerdown', 'mousedown'].forEach(function(type) {
            document.addEventListener(type, function(e) { lastDown = e.target; }, true);
          });
          (\#(PageFunctions.fullscreenRequests))(proto, window.Element && Element.prototype,
            window.Document && Document.prototype, post, function(el) {
              return fullscreenVideo(el, lastDown && lastDown.isConnected ? lastDown : null, document);
            });
          // Each video that starts playing, for When You Start a Video: the browser decides from
          // the site's choice and its last click whether it opens in the native player
          // (`NativeOnPlay`), and only then asks for the video (`describe`).
          (\#(PageFunctions.startedVideos))(document, idOf, isAd, function(message) {
            try { window.webkit.messageHandlers.__wbVideo.postMessage(JSON.stringify(message)); } catch (err) {}
          });
        })();
        """#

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

    /// Runs at document start in every frame, in the default client world, where the page can
    /// neither see it nor post to its handler. It reports what each `<audio>` and `<video>` does
    /// (`PageMediaReport` in BrowserCore): play, pause, end, seek, rate, volume and duration
    /// events, caught on the document since media events do not bubble, and "unload" when the
    /// document goes. `window.__wbMediaCommand(id, command, value)` plays, pauses, toggles, skips
    /// or seeks one element, for Now Playing's remote commands; it lives in the client world too,
    /// so only the app can call it.
    static let mediaState = #"""
        (function(){
          if (window.__wbMediaCommand) { return; }
          var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.__wbMedia;
          if (!handler) { return; }
          var frame = Math.random().toString(36).slice(2) + Date.now().toString(36);
          var ids = new WeakMap(), elements = {}, next = 1;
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
          ['play', 'playing', 'pause', 'ended', 'seeked', 'ratechange', 'volumechange', 'durationchange', 'emptied']
            .forEach(function(type) {
              document.addEventListener(type, function(e) {
                var m = e.target;
                if (m && (m.tagName === 'VIDEO' || m.tagName === 'AUDIO')) { report(m, type); }
              }, true);
            });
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
          // Play/Pause over playing media (`MediaDoublePress`): tvOS sends the Siri Remote's press
          // to WebKit, which calls the media session's play or pause handler. This handler does
          // what WebKit does without one, plays or pauses the media, and tells the app, which takes
          // two within half a second as a double press. A page that sets its own handler gets it
          // wrapped in the page's world (`mediaSessionChain`), and the wrapper tells this script
          // through an event on the window. `window.__wbMediaUndo(action)` does `action` the same
          // way, to put back a press the app saw second.
          var session = navigator.mediaSession, lastPlayed = null, pausedByCommand = [];
          document.addEventListener('play', function(e) {
            var m = e.target;
            if (m && (m.tagName === 'VIDEO' || m.tagName === 'AUDIO')) { lastPlayed = new WeakRef(m); }
          }, true);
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
          function register(action) {
            if (!session || !session.setActionHandler) { return; }
            try { session.setActionHandler(action, function() { tell(action, false); act(action); }); } catch (err) {}
          }
          ['play', 'pause'].forEach(function(action) {
            register(action);
            window.addEventListener('__wbMediaSession.' + action, function() { tell(action, true); });
            window.addEventListener('__wbMediaSession.reset.' + action, function() { register(action); });
          });
          window.__wbMediaUndo = function(action) { act(action === 'play' ? 'play' : 'pause'); return '1'; };
          // Siri's and Control Center's skip and seek (`MediaSeek.RemoteSeek`, C18): WebKit calls
          // these handlers for them. tvOS 27.2's WebKit drops a command whose action has no
          // handler once the page has one for another action (the play and pause ones above), so
          // the browser sets these too. Each tells the app where the media stands; the app seeks
          // it by `MediaSeek.target` through `__wbMediaCommand`. A page's own handler replaces the
          // browser's, and one the page removes brings the browser's back (`mediaSessionChain`).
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
            window.addEventListener('__wbMediaSession.reset.' + action, function() { registerSeek(action); });
          });
        })();
        """#

    /// The video full screen shows in this frame, for Left and Right to skip it (`MediaSeek`, C19):
    /// with `fullScreen`, the full-screen element when it is a video, else a video inside it; else
    /// (the in-page enlarged video, `fillVideo`) a video covering most of the frame's viewport.
    /// The playing one first, else the largest. Run in the client world: it keeps the element
    /// there, out of the page's reach, for `seekScreenVideo`. Answers `MediaSeek.State`'s JSON
    /// plus the video's area, or '' for none.
    static func screenVideo(fullScreen: Bool) -> String {
        """
        (function(fullScreen){
          window.__wbSeekVideo = null;
          var list = [], view = window.innerWidth * window.innerHeight;
          function area(v) { var r = v.getBoundingClientRect(); return Math.max(0, r.width) * Math.max(0, r.height); }
          if (fullScreen) {
            var fs = document.fullscreenElement || document.webkitFullscreenElement;
            if (!fs) { return ''; }
            list = fs.tagName === 'VIDEO' ? [fs] : Array.prototype.slice.call(fs.querySelectorAll('video'));
          } else {
            list = Array.prototype.slice.call(document.querySelectorAll('video'))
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

    /// Runs at document start in every frame, in the page's own world, before the page's scripts:
    /// a page that sets its own media session handler for `play` or `pause` gets it wrapped, so a
    /// Play/Pause press still reaches the app (`mediaState`, `MediaDoublePress`) and then runs the
    /// page's handler as before. A page that removes its handler gets the browser's back. The
    /// wrapper tells the client world through an event on the window, which the page can send
    /// too: the most a page gains by it is raising the toolbar. A page's own `seekforward`,
    /// `seekbackward` or `seekto` handler is set as it is (it replaces the browser's, C18); one
    /// the page removes brings the browser's back. Does nothing where the Media Session API is
    /// off (Hide What's Playing).
    static let mediaSessionChain = #"""
        (function(){
          var proto = window.MediaSession && window.MediaSession.prototype;
          var original = proto && proto.setActionHandler;
          if (typeof original !== 'function') { return; }
          function tell(type) { try { window.dispatchEvent(new Event('__wbMediaSession.' + type)); } catch (err) {} }
          var seeks = ['seekforward', 'seekbackward', 'seekto'];
          Object.defineProperty(proto, 'setActionHandler', {configurable: true, enumerable: true, writable: true,
            value: function setActionHandler(action, handler) {
              if (seeks.indexOf(action) >= 0 && typeof handler !== 'function') {
                var removed = original.apply(this, arguments);
                tell('reset.' + action);
                return removed;
              }
              if (action !== 'play' && action !== 'pause') { return original.apply(this, arguments); }
              if (typeof handler === 'function') {
                var own = handler;
                return original.call(this, action, function() { tell(action); return own.apply(this, arguments); });
              }
              var done = original.apply(this, arguments);
              tell('reset.' + action);
              return done;
            }});
        })();
        """#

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

    /// Pauses the video while the native player shows it.
    static func pauseVideo(id: String) -> String {
        "(function(){ return window.__wbVideo ? window.__wbVideo.pause(\(JavaScript.stringLiteral(id))) : '0'; })();"
    }

    /// Fills the screen with the page's own video (a `blob:` source AVPlayer cannot open).
    static func fillVideo(id: String) -> String {
        "(function(){ return window.__wbVideo ? window.__wbVideo.fill(\(JavaScript.stringLiteral(id))) : '0'; })();"
    }

    /// Puts a video `fillVideo` enlarged back where it was.
    static let unfillVideo = "(function(){ return window.__wbVideo ? window.__wbVideo.unfill() : '0'; })();"

    /// Moves the video to `time` and sets its `playbackRate` to `rate` after the native player
    /// closes; nil leaves either as it is.
    static func restoreVideo(id: String, time: Double?, rate: Double?) -> String {
        let id = JavaScript.stringLiteral(id)
        let call = "window.__wbVideo.restore(\(id), \(time ?? -1), \(rate ?? -1))"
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
        "a[href],button,input,select,textarea,label,summary,[onclick],[role=button],[role=link],[role=tab],[role=menuitem],[contenteditable=true],[tabindex]"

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
    /// (`PageFunctions.linkName`) is at most 40 characters and has one of the words the kinds use,
    /// with its middle and, for a link, where it goes, as `PageControlScan` JSON. The words are
    /// a loose first pass; `PageControl.kind(named:)` decides. Nothing on the page changes: the
    /// ring's own list (`__wbLinks`) is left alone. `path` names a frame from another origin; nil
    /// is the main frame, in the pointer world like the click.
    static func pageControls(path: String?) -> String {
        """
        (function(path){
          if (path !== null && (\(PageFunctions.framePath))(window) !== path) { return JSON.stringify({kind:'wrongFrame'}); }
          var res = (\(PageFunctions.linkTargets))(window, '\(PageFunctions.linkSelector)', '\(PageFunctions.linkWeakSelector)',
            \(PageFunctions.framePath));
          var out = [], words = /skip|next|atla|sonraki|s\\u0131radaki|ge\\u00e7/i;
          for (var i = 0; i < res.items.length && out.length < 24; i++) {
            var m = res.items[i];
            if (m.o || (m.k !== 'b' && m.k !== 'l')) { continue; }
            var n = '';
            try { n = (\(PageFunctions.linkName))(res.els[i]); } catch (err) {}
            if (!n || n.length > 40 || !words.test(n)) { continue; }
            var el = res.els[i], h = el.tagName === 'A' ? String(el.href || '') : '';
            out.push({n: n, x: (m.l + m.r) / 2, y: (m.t + m.b) / 2, h: h});
          }
          return JSON.stringify({vw: window.innerWidth, sx: window.scrollX, sy: window.scrollY, items: out, frames: res.frames});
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
    /// sends `dblclick`). With `dispatch` false the script answers as usual but sends no events,
    /// and the browser has WebKit click instead (Trusted Clicks, `TrustedClick` in BrowserCore).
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

    /// The click of `click(x:y:detail:)`, run in the frame from another origin that a click in the
    /// frame holding it landed on (`target`). The frame first checks that it is the frame at
    /// `target.path`, else answers `{kind: 'wrongFrame'}`; it scales the point by its own width
    /// over the box's (`PageFunctions.framePoint`). Fields are clicked like anything else: the
    /// text prompt and its fill work only in the main frame and its same-origin frames, so a
    /// field in such a frame gets focus and the click, not the prompt. A frame inside it from yet
    /// another origin answers with a target of its own.
    static func frameClick(_ target: FrameClickTarget, detail: Int = 1) -> String {
        """
        (function(path,x,y,w){
          if ((\(PageFunctions.framePath))(window) !== path) { return JSON.stringify({kind:'wrongFrame'}); }
          var scale = window.innerWidth > 0 && w > 0 ? w / window.innerWidth : 1;
          if (!(scale > 0.05 && scale < 20)) { scale = 1; }
          x /= scale;
          y /= scale;
          var fields = false;
        \(clickBody(detail: detail))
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
          var field = e.closest ? e.closest('input,textarea,select,[contenteditable=true]') : null;
          if (field && fields) {
            var tag = field.tagName.toLowerCase();
            var type = (field.getAttribute('type') || '').toLowerCase();
            if (tag === 'select') {
              window.__wbFocused = field;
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
            if (tag === 'textarea' || field.isContentEditable || (tag === 'input' && textTypes.indexOf(type) >= 0)) {
              window.__wbFocused = field;
              try { field.focus(); } catch (err) {}
              var label = field.getAttribute('aria-label') || field.getAttribute('placeholder') || field.getAttribute('name') || field.getAttribute('title') || '';
              if (!label) { label = (\(PageFunctions.labelText))(field.ownerDocument || document, field); }
              var value = field.isContentEditable ? field.innerText : field.value;
              return JSON.stringify({kind:'text', value:value || '', inputType: field.isContentEditable ? 'text' : (tag === 'textarea' ? 'textarea' : type || 'text'), label:label || '', hasForm: !!field.form, autocomplete: (field.getAttribute('autocomplete') || '').toLowerCase(), origin: location.origin});
            }
          }
          if (\(dispatch)) { try { (\(PageFunctions.mouseClick))(e, view, x, y, \(detail)); } catch (err) {} }
          if (field && field.tagName.toLowerCase() === 'input') { return JSON.stringify({kind:'toggle'}); }
          return JSON.stringify({kind:'click'});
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

    /// The field Enter goes to: the one the browser last filled, the page's focused element, or
    /// the sign-in form's password, whichever is first still a text field; null for none.
    private static let activeField = """
        function(){
          var candidates = [window.__wbFocused, document.activeElement, window.__wbLogin && window.__wbLogin.pass];
          for (var i = 0; i < candidates.length; i++) {
            var f = candidates[i];
            if (!f || !f.isConnected || !f.tagName) { continue; }
            var tag = f.tagName.toLowerCase();
            if (tag === 'input' || tag === 'textarea' || f.isContentEditable) { return f; }
          }
          return null;
        }
        """

    /// Presses Enter in the field the user last clicked (or the page's focused field, or the
    /// sign-in form's password field). Returns "submitted", "sent", or "none" without a field.
    static let sendEnter = """
        (function(){
          var f = (\(activeField))();
          return f ? (\(PageFunctions.pressEnter))(f) : 'none';
        })();
        """

    /// "1" when Send Enter has a field to press Enter in (the menu's context slot).
    static let hasActiveField = "(function(){ return (\(activeField))() ? '1' : '0'; })();"

    /// Dark Pages: inverts light pages (and inverts media back) so they read light-on-dark.
    /// Pages that are already dark are left alone.
    static func darkPages(_ enabled: Bool) -> String {
        """
        (function(on){
          var id = '__wb-dark', el = document.getElementById(id);
          if (!on) { if (el) { el.parentNode.removeChild(el); } return '0'; }
          if (el) { return '1'; }
          function lum(c) {
            var m = (c || '').match(/[\\d.]+/g);
            if (!m || m.length < 3 || (m.length > 3 && parseFloat(m[3]) === 0)) { return null; }
            return (0.299 * m[0] + 0.587 * m[1] + 0.114 * m[2]) / 255;
          }
          var bg = document.body ? lum(getComputedStyle(document.body).backgroundColor) : null;
          if (bg === null) { bg = lum(getComputedStyle(document.documentElement).backgroundColor); }
          if (bg !== null && bg < 0.4) { return 'dark'; }
          var s = document.createElement('style');
          s.id = id;
          s.textContent = 'html{filter:invert(1) hue-rotate(180deg)!important;background:#fff!important}' +
            'img,video,picture,canvas,iframe,embed,object,[style*="background-image"],mark.__wb-find{filter:invert(1) hue-rotate(180deg)!important}';
          (document.head || document.documentElement).appendChild(s);
          return '1';
        })(\(enabled ? "true" : "false"));
        """
    }

    /// Highlights every match of `query` on the page and scrolls to the first. Returns the count.
    /// This, `findCount`, `findStep` and `findClear` run in the client world only
    /// (`BrowserTab.evaluateClientWorld`): the query is what the user typed, and in the page's
    /// world the page would read it by replacing `toLowerCase`
    /// (docs/bugs/2026-11-16-page-reads-typed-address.md).
    static func find(_ query: String) -> String {
        """
        (function(q){
          \(findClearBody)
          q = q.toLowerCase();
          if (!q) { return '0'; }
          if (!document.getElementById('__wb-find-style')) {
            var st = document.createElement('style');
            st.id = '__wb-find-style';
            st.textContent = 'mark.__wb-find{background:#ffd60a!important;color:#000!important;border-radius:3px}' +
              'mark.__wb-find.__wb-current{background:#ff9f0a!important;outline:4px solid #ff9f0a}';
            (document.head || document.documentElement).appendChild(st);
          }
          // Room below the content, so the last matches can scroll clear of the find bar.
          document.documentElement.style.paddingBottom = '45vh';
          var skip = {SCRIPT:1, STYLE:1, NOSCRIPT:1, TEXTAREA:1, INPUT:1, SELECT:1};
          var rendered = \(PageFunctions.isRendered);
          var walker = document.createTreeWalker(document.body || document.documentElement, NodeFilter.SHOW_TEXT, {
            acceptNode: function(n) {
              var p = n.parentNode;
              if (!p || skip[p.nodeName] || !n.nodeValue || n.nodeValue.toLowerCase().indexOf(q) < 0) { return NodeFilter.FILTER_REJECT; }
              return rendered(p) ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT;
            }
          });
          var nodes = [], n;
          while ((n = walker.nextNode())) { nodes.push(n); }
          var marks = [];
          for (var i = 0; i < nodes.length && marks.length < 500; i++) {
            var node = nodes[i];
            var idx;
            while (node && (idx = node.nodeValue.toLowerCase().indexOf(q)) >= 0 && marks.length < 500) {
              var match = node.splitText(idx);
              node = match.splitText(q.length);
              var mark = document.createElement('mark');
              mark.className = '__wb-find';
              match.parentNode.replaceChild(mark, match);
              mark.appendChild(match);
              marks.push(mark);
            }
          }
          window.__wbFind = {marks: marks, index: -1};
          return String(marks.length);
        })(\(JavaScript.stringLiteral(query)));
        """
    }

    /// How many matches `query` has on the page, as `find` would count them, without marking any: the
    /// search screen's Find on This Page row shows it while the person types.
    static func findCount(_ query: String) -> String {
        """
        (function(q){
          q = q.toLowerCase();
          if (!q) { return '0'; }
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
          while (count < 500 && (n = walker.nextNode())) {
            var text = n.nodeValue.toLowerCase(), at = text.indexOf(q);
            while (at >= 0 && count < 500) { count++; at = text.indexOf(q, at + q.length); }
          }
          return String(count);
        })(\(JavaScript.stringLiteral(query)));
        """
    }

    /// Moves to the next (1) or previous (-1) match and scrolls it into view. Returns "current/total".
    static func findStep(_ delta: Int) -> String {
        """
        (function(d){
          var f = window.__wbFind;
          if (!f || !f.marks.length) { return '0/0'; }
          if (f.index >= 0) { f.marks[f.index].className = '__wb-find'; }
          f.index = (f.index + d + f.marks.length) % f.marks.length;
          var m = f.marks[f.index];
          m.className = '__wb-find __wb-current';
          m.scrollIntoView({block: 'center', inline: 'center'});
          return (f.index + 1) + '/' + f.marks.length;
        })(\(delta));
        """
    }

    static let findClear = "(function(){ \(findClearBody) return '1'; })();"

    private static let findClearBody = """
              var old = document.querySelectorAll('mark.__wb-find');
              for (var oi = 0; oi < old.length; oi++) {
                var om = old[oi], parent = om.parentNode;
                while (om.firstChild) { parent.insertBefore(om.firstChild, om); }
                parent.removeChild(om);
                parent.normalize();
              }
              window.__wbFind = null;
              document.documentElement.style.paddingBottom = '';
        """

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

    private static func bundledScript(_ name: String) -> String? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "js") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}
