//
//  PlayerCaptions.swift
//  BrowserCore
//
//  The caption lists of page players that keep their subtitles to themselves (C14, docs/engine.md,
//  Video, "Caption lists of page players"). JW Player and video.js (with its own text tracks)
//  load the file of the language the viewer picked and draw it, and give the video no `<track>`;
//  the other languages are only in the player's list. PlayerJS takes its list in the setup
//  object of the page's script. The native player gets each list as tracks with the player's own
//  names, fetched with the frame's Referer like any `<track>` file. Plyr is not here: it gives the
//  video a `<track>` per language, which the native player reads already.
//

import Foundation

public enum PlayerCaptions {
    /// The most tracks taken from one player.
    public static let maximumTracks = 16

    /// The longest name taken; a longer one is no language's.
    public static let maximumLabelLength = 100

    /// One subtitle file in a player's list, as the video bridge reports it (`PageVideo.playerTracks`).
    public struct Track: Decodable, Equatable, Sendable {
        /// The file's address, resolved against the frame's document.
        public var src: String
        /// The name the player shows for it.
        public var label: String
        /// The language, when the player names one.
        public var language: String
        /// "subtitles" or "captions".
        public var kind: String
        /// The player's own default (`default` in a JW Player list).
        public var isDefault: Bool
        /// The player shows this one now: the viewer's choice in the page.
        public var active: Bool
        /// Which player it came from: "jw", "videojs" or "playerjs".
        public var player: String

        public init(
            src: String, label: String = "", language: String = "", kind: String = "subtitles",
            isDefault: Bool = false, active: Bool = false, player: String = ""
        ) {
            self.src = src
            self.label = label
            self.language = language
            self.kind = kind
            self.isDefault = isDefault
            self.active = active
            self.player = player
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            src = try container.decodeIfPresent(String.self, forKey: .src) ?? ""
            let label = try container.decodeIfPresent(String.self, forKey: .label) ?? ""
            self.label = String(label.prefix(maximumLabelLength))
            language = try container.decodeIfPresent(String.self, forKey: .language) ?? ""
            kind = try container.decodeIfPresent(String.self, forKey: .kind) ?? "subtitles"
            isDefault = try container.decodeIfPresent(Bool.self, forKey: .isDefault) ?? false
            active = try container.decodeIfPresent(Bool.self, forKey: .active) ?? false
            player = try container.decodeIfPresent(String.self, forKey: .player) ?? ""
        }

        private enum CodingKeys: String, CodingKey {
            case src, label, language, kind, isDefault, active, player
        }

        /// The track as the native player lists it, or nil for one it cannot use: no http(s)
        /// file, or a kind that is not for reading (chapters, thumbnails).
        public var textTrack: PageTextTrack? {
            guard let url = PageVideo.playable(src) else { return nil }
            let kind = kind.lowercased()
            guard kind == "subtitles" || kind == "captions" else { return nil }
            let language = language.isEmpty ? FetchedSubtitles.language(of: url) : language
            return PageTextTrack(
                kind: kind, label: label, language: language, src: src, isDefault: isDefault,
                isFromPlayer: true, isPlayerChoice: active)
        }
    }

    /// `function(win, answer) -> read`, in the page's own world in every frame before the page's
    /// scripts (`PageWorldScripts.videoShim`): `read(node, n)` reads the caption list of the
    /// player around `node` (the video the bridge asked about, or the host of the shadow root it
    /// sits in) and calls `answer(n, json)` once, later, with a JSON array of `Track`s, `[]` for
    /// none.
    ///
    /// - JW Player: the `.jwplayer` element around the video, its player from the page's
    ///   `jwplayer(id)`, the sideloaded files of `getPlaylistItem().tracks` (`file`, `label`,
    ///   `kind`, `default`), and the one shown now from `getCaptionsList()` and
    ///   `getCurrentCaptions()` (0 is Off). JW Player's public API, from its documentation.
    /// - video.js: the `.video-js` element around the video, its player from
    ///   `videojs.getPlayer(element)` (or the element's `player`), and the tracks of
    ///   `textTracks()` that have a file (`src`, `kind`, `label`, `language`, `mode`), else the
    ///   `<track>` stand-ins of `remoteTextTrackEls()` (`src` and their `track`). With WebKit's own
    ///   text tracks video.js gives the video `<track>`s, which carry no `src` here and are read
    ///   as the video's own. The documented API names `src` as an option of a track, not a member;
    ///   video.js 8 keeps it on the track, and the stand-ins are the fallback.
    ///
    /// Each function of the page's it calls (the players' methods, and `Array.from` over
    /// video.js's list, whose items are getters) runs from a promise job, bound with
    /// `Function.prototype.bind`: it finds no frame of this script in its stack and `caller` null,
    /// as a page's media session handler does (`PageFunctions.mediaSessionChain`). Reading a
    /// track's fields does not go that way: JW Player's are plain data, but video.js defines
    /// `kind`, `label` and `mode` as getters, which then run from here. What it uses of the page's world
    /// (`Reflect.apply`, `bind`, `Promise`'s `resolve` and `then`, `closest`, `getAttribute`, the
    /// `baseURI` and `href` getters, `JSON.stringify`) is taken when it is made, at document start.
    /// It replaces nothing and leaves no name. Asked only by the bridge, for a frame's video.
    public static let reader = """
        function(win, answer) {
          'use strict';
          var apply = Reflect.apply, describe = Object.getOwnPropertyDescriptor, define = Object.defineProperty;
          var P = win.Promise, resolve = P && P.resolve, then = P && P.prototype.then, bind = Function.prototype.bind;
          var from = Array.from, AR = Array, stringify = JSON.stringify, slice = String.prototype.slice;
          var test = RegExp.prototype.test, exec = RegExp.prototype.exec, toLower = String.prototype.toLowerCase;
          var EP = win.Element && win.Element.prototype, closest = EP && EP.closest, attr = EP && EP.getAttribute;
          var NP = win.Node && win.Node.prototype, baseURI = NP && describe(NP, 'baseURI');
          var U = win.URL, href = U && describe(U.prototype, 'href');
          var web = /^https?:/i;
          define(web, 'exec', {value: exec});
          // A page function, called from a promise job with at most one argument; `done(result)`, or
          // `done(undefined)` when it threw.
          function call(fn, self, arg, done) {
            var bound = arg === undefined ? apply(bind, fn, [self]) : apply(bind, fn, [self, arg]);
            var job = apply(then, apply(resolve, P, []), [bound]);
            apply(then, job, [function(r) { done(r); }, function() { done(undefined); }]);
          }
          function text(x, max) { return typeof x === 'string' ? apply(slice, x, [0, max]) : ''; }
          function address(file) {
            if (typeof file !== 'string' || !file) { return ''; }
            try {
              var url = new U(file, apply(baseURI.get, win.document, [])), s = apply(href.get, url, []);
              return s.length <= \(FetchedSubtitles.maximumAddressLength) && apply(test, web, [s]) ? s : '';
            } catch (err) { return ''; }
          }
          function add(out, src, label, language, kind, isDefault, active, player) {
            var k = apply(toLower, text(kind, 20) || 'subtitles', []);
            if (out.length >= \(maximumTracks) || (k !== 'subtitles' && k !== 'captions')) { return; }
            src = address(src);
            if (!src) { return; }
            out[out.length] = {src: src, label: text(label, \(maximumLabelLength)), language: text(language, 35), kind: k,
                               isDefault: isDefault === true, active: active === true, player: player};
          }
          function jw(node, done) {
            var api = win.jwplayer, box = apply(closest, node, ['.jwplayer']);
            if (!box || typeof api !== 'function') { done([]); return; }
            var id = apply(attr, box, ['id']);
            call(api, undefined, id || box, function(p) {
              if (!p || typeof p.getPlaylistItem !== 'function') { done([]); return; }
              call(p.getPlaylistItem, p, undefined, function(item) {
                function finish(shown) {
                  var out = [], list = item && item.tracks, n = list && typeof list.length === 'number' ? list.length : 0;
                  for (var i = 0; i < n && i < 64; i++) {
                    var t = list[i];
                    if (!t || typeof t !== 'object') { continue; }
                    var label = text(t.label, \(maximumLabelLength));
                    add(out, t.file, label, t.language, t.kind || 'captions', t['default'] === true || t['default'] === 'true',
                        !!shown && label === shown, 'jw');
                  }
                  done(out);
                }
                if (typeof p.getCaptionsList !== 'function' || typeof p.getCurrentCaptions !== 'function') { finish(''); return; }
                call(p.getCaptionsList, p, undefined, function(captions) {
                  call(p.getCurrentCaptions, p, undefined, function(index) {
                    var shown = '';
                    try {
                      var entry = typeof index === 'number' && index > 0 && captions ? captions[index] : null;
                      shown = entry ? text(entry.label, \(maximumLabelLength)) : '';
                    } catch (err) {}
                    finish(shown);
                  });
                });
              });
            });
          }
          function videojs(node, done) {
            var api = win.videojs, box = apply(closest, node, ['.video-js']);
            if (!box || !api || (typeof api !== 'function' && typeof api !== 'object')) { done([]); return; }
            // A list of the player's (`name`), as an array; `each(item, out)` reads one.
            function read(p, name, each, then) {
              if (typeof p[name] !== 'function') { then([]); return; }
              call(p[name], p, undefined, function(list) {
                if (!list || typeof list !== 'object') { then([]); return; }
                call(from, AR, list, function(items) {
                  var out = [], n = items ? items.length : 0;
                  for (var i = 0; i < n && i < 64; i++) { if (items[i] && typeof items[i] === 'object') { each(items[i], out); } }
                  then(out);
                });
              });
            }
            function got(p) {
              if (!p || typeof p !== 'object') { done([]); return; }
              read(p, 'textTracks', function(t, out) {
                if (typeof t.src !== 'string') { return; }
                add(out, t.src, t.label, t.language, t.kind, t['default'] === true, t.mode === 'showing', 'videojs');
              }, function(out) {
                if (out.length) { done(out); return; }
                // Its `<track>` stand-ins, for a video.js whose tracks keep no `src`.
                read(p, 'remoteTextTrackEls', function(e, list) {
                  var t = e.track && typeof e.track === 'object' ? e.track : e;
                  add(list, e.src, t.label, t.language || e.srclang, t.kind, e['default'] === true, t.mode === 'showing',
                      'videojs');
                }, done);
              });
            }
            var getPlayer = api.getPlayer;
            if (typeof getPlayer === 'function') { call(getPlayer, api, box, got); } else { got(box.player); }
          }
          return function(node, n) {
            var left = 2, all = [];
            function done(list) {
              for (var i = 0; list && i < list.length && all.length < \(maximumTracks); i++) { all[all.length] = list[i]; }
              left -= 1;
              if (left === 0) { answer(n, apply(stringify, JSON, [all])); }
            }
            if (!node || !closest || !attr || !baseURI || !baseURI.get || !href || !href.get || !then) { answer(n, '[]'); return; }
            try { jw(node, done); } catch (err) { done([]); }
            try { videojs(node, done); } catch (err) { done([]); }
          };
        }
        """

    /// `function(doc) -> [Track]`, in the video bridge's world: the subtitle list a PlayerJS player
    /// was set up with, read from the frame's inline scripts. PlayerJS keeps its player in a
    /// variable of the page's own choosing, so the bridge reads the setup object's text instead:
    /// in a script that names `Playerjs`, the string of a `subtitle` key, "[Name]address" items
    /// one after another, commas between them or not ("[English]//site.example/en.vtt,[Türkçe]
    /// //site.example/tr.vtt"), each address cut at " or " (PlayerJS's backup address); without
    /// any brackets, addresses split at commas, with no name. The item named by
    /// `default_subtitle` is the active one. PlayerJS's documentation gives the format; its code
    /// is closed. A list in a file the script loads, or in the video's own address
    /// ("video.m3u8(subtitle:[…]…)"), is not read. Runs in the bridge's world, so the page sees
    /// nothing of it.
    public static let playerJSConfig = #"""
        function(doc) {
          var out = [], scripts = doc.scripts || [], base = doc.baseURI;
          function unescape(s) {
            return s.replace(/\\u([0-9a-fA-F]{4})/g, function(m, h) { return String.fromCharCode(parseInt(h, 16)); })
              .replace(/\\(.)/g, '$1');
          }
          function add(label, file, chosen) {
            if (out.length >= \#(maximumTracks)) { return; }
            file = file.split(/\s+or\s+/)[0].trim();
            try { file = new URL(file, base).href; } catch (err) { return; }
            if (!/^https?:/i.test(file) || file.length > \#(FetchedSubtitles.maximumAddressLength)) { return; }
            label = label.trim().slice(0, \#(maximumLabelLength));
            out.push({src: file, label: label, language: '', kind: 'subtitles', isDefault: false,
                      active: !!chosen && label.toLowerCase() === chosen.toLowerCase(), player: 'playerjs'});
          }
          var key = /(^|[{,\s])["']?subtitle["']?\s*:\s*(["'])((?:\\.|(?!\2)[^\\])*)\2/g;
          var def = /(^|[{,\s])["']?default_subtitle["']?\s*:\s*(["'])((?:\\.|(?!\2)[^\\])*)\2/;
          for (var i = 0; i < scripts.length && i < 64 && out.length < \#(maximumTracks); i++) {
            var s = scripts[i];
            if (s.src) { continue; }
            var text = String(s.textContent || '').slice(0, 262144);
            if (text.indexOf('Playerjs') < 0) { continue; }
            var d = def.exec(text), chosen = d ? unescape(d[3]) : '', m;
            key.lastIndex = 0;
            while ((m = key.exec(text)) && out.length < \#(maximumTracks)) {
              var value = unescape(m[3]), item = /\[([^\]]*)\]\s*([^\[,]+)/g, named = false, n;
              while ((n = item.exec(value))) { named = true; add(n[1], n[2], chosen); }
              if (!named) { value.split(',').forEach(function(file) { if (file.trim()) { add('', file, ''); } }); }
            }
          }
          return out;
        }
        """#
}
