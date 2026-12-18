//
//  PageWorldScripts.swift
//  BrowserCore
//
//  The browser's own scripts that run in the page's world at document start, as the app injects
//  them (`PageScripts` and `PageAddOns` hand these strings to WebKit unchanged). They live here so
//  a package test can run the exact text against stand-in prototypes and list every built-in it
//  replaces (`PageWorldScriptsTests`): a page can tell each one from WebKit's, so each must be on
//  that test's allowed list with its reason
//  (docs/bugs/2026-12-17-fetched-subtitle-hooks-on-every-page.md).
//

import Foundation

public enum PageWorldScripts {
    /// Runs at document start in every frame, in the page's own world, before the page's scripts:
    /// the only script of the browser's there. A page's own full-screen calls and media session
    /// handlers can be caught only in its world, so the shim replaces the video and full-screen
    /// methods (`PageFunctions.fullscreenRequests`) and `setActionHandler`
    /// (`PageFunctions.mediaSessionChain`, with `sessionChain`: where the browser's world runs the
    /// media session's own handlers). When the bridge asks, it reads the caption list of the player around
    /// a video (`PlayerCaptions.reader`), replacing nothing. It leaves no name on `window` and no message handler in the
    /// page's world (so no `window.webkit`): each call is told to the browser's world with an event
    /// whose type starts with `channel` at the video or element in question, composed so it leaves
    /// a shadow root, and that world stops it before any listener of the page's. The channel is
    /// random, so a page cannot name the type and watch its own event vanish, which would tell it
    /// which browser it is in (docs/bugs/2026-11-21-video-bridge-names-identify-browser.md). What
    /// the shim takes here (`Reflect.apply`, `dispatchEvent`, `Event` and the rest) is taken before
    /// the page can replace it, except in a frame whose window the page prepared before the frame's
    /// first document: there the page reads the channel. So the channel is made per main-frame
    /// navigation (`PageWorldNames`), and nothing the shim tells counts as an act of the user's
    /// (docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md). Until 2026-12-01 the whole video
    /// bridge ran here. `webKitFullscreen` (the app's `-WBWebKitFullscreen` test mode) leaves the
    /// video methods WebKit's. The Gamepad API bridge (`PageFunctions.gamepadBridge`, C46) waits
    /// here too, and replaces `getGamepads` at once only with `gamepads` (a game controller was
    /// connected when the page started); otherwise only when the browser's world says one came.
    public static func videoShim(
        channel: String, sessionChain: Bool, webKitFullscreen: Bool, gamepads: Bool = false
    ) -> String {
        """
        (function(){
          'use strict';
          var apply = Reflect.apply, target = EventTarget.prototype, dispatch = target.dispatchEvent;
          var add = target.addEventListener, E = Event, stop = E.prototype.stopImmediatePropagation;
          var queue = window.queueMicrotask;
          var channel = \(JavaScript.stringLiteral(channel));
          function tell(target, kind) {
            return !apply(dispatch, target, [new E(channel + kind, {cancelable: true, composed: true})]);
          }
          function listen(kind, then) {
            apply(add, window, [channel + kind, function(e) { apply(stop, e, []); then(); }, true]);
          }
          function later(then) { apply(queue, window, [then]); }
          // Subtitle files the page's script reads (`FetchedSubtitles.hook`): told at the window
          // with the address as the event's detail, a string, which reaches the bridge's world.
          // The readers are replaced only once the bridge says this frame has a video
          // (`FetchedSubtitles.whenVideo`), so a page without one finds them all WebKit's own.
          var CE = window.CustomEvent, TD = window.TextDecoder, U8 = window.Uint8Array;
          var describe = Object.getOwnPropertyDescriptor;
          var decoder = TD ? new TD('utf-8') : null, decode = decoder && TD.prototype.decode;
          var byteLength = window.ArrayBuffer && Object.getOwnPropertyDescriptor(ArrayBuffer.prototype, 'byteLength');
          function head(buffer) {
            var length = apply(byteLength.get, buffer, []);
            return apply(decode, decoder, [new U8(buffer, 0, Math.min(length, \(FetchedSubtitles.headLength)))]);
          }
          if (CE && decoder && U8 && byteLength) {
            var hookReaders = (\(FetchedSubtitles.hook))(window.Response && Response.prototype,
              window.XMLHttpRequest && XMLHttpRequest.prototype, head, function(detail) {
                apply(dispatch, window, [new CE(channel + 'subtitle', {detail: detail})]);
              });
            listen('subtitle-hook', function() { if (hookReaders) { var install = hookReaders; hookReaders = null; install(); } });
          }
          // The caption list of the player around a video (`PlayerCaptions.reader`), asked by the
          // bridge with an event of the channel at that video, the request's number as its detail;
          // the answer goes back at the window as "<number> <json>".
          if (CE) {
            var targetOf = describe(E.prototype, 'target'), detailOf = describe(CE.prototype, 'detail');
            var readPlayer = (\(PlayerCaptions.reader))(window, function(n, json) {
              apply(dispatch, window, [new CE(channel + 'player-captions-list', {detail: n + ' ' + json})]);
            });
            apply(add, window, [channel + 'player-captions', function(e) {
              apply(stop, e, []);
              var node = targetOf && targetOf.get ? apply(targetOf.get, e, []) : e.target;
              var n = detailOf && detailOf.get ? apply(detailOf.get, e, []) : e.detail;
              if (typeof n === 'string') { readPlayer(node, n); }
            }, true]);
          }
          (\(PageFunctions.fullscreenRequests))(\(webKitFullscreen ? "null" : "window.HTMLVideoElement && HTMLVideoElement.prototype"),
            window.Element && Element.prototype, window.Document && Document.prototype, tell);
          if (\(sessionChain)) {
            (\(PageFunctions.mediaSessionChain))(window.MediaSession && MediaSession.prototype, window, tell, listen, later);
          }
          // The Gamepad API bridge (C46): what the browser's world sends comes as the event's
          // detail, a string.
          var perf = window.performance, pnow = perf && perf.now, dnow = Date.now;
          var padDetail = CE && describe(CE.prototype, 'detail');
          (\(PageFunctions.gamepadBridge))(window.Navigator && Navigator.prototype, window, tell, function(kind, then) {
            apply(add, window, [channel + kind, function(e) {
              apply(stop, e, []);
              return then(padDetail && padDetail.get ? apply(padDetail.get, e, []) : e.detail);
            }, true]);
          }, later, function() {
            return typeof pnow === 'function' ? apply(pnow, perf, []) : apply(dnow, Date, []);
          }, \(gamepads));
        })();
        """
    }

    /// Full Screen Like an iPhone (docs/engine.md, Video), in the page's own world in every frame
    /// before the page's scripts: element full screen answers off, as on an iPhone
    /// (`PageFunctions.iPhoneFullScreen`). Added per page load with the page's site's choice
    /// (`PageAddOns`).
    public static let iPhoneFullScreen =
        "(function(){ 'use strict'; (\(PageFunctions.iPhoneFullScreen))(window.Document && Document.prototype); })();"
}
