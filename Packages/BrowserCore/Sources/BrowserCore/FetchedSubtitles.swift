//
//  FetchedSubtitles.swift
//  BrowserCore
//
//  Subtitle files a page's own script fetched and drew itself (docs/engine.md, Video, "Subtitle
//  files the page fetched"). A film site's player fetched its WebVTT file with `fetch()` and drew
//  the cues over the video, so the video had no `<track>` and the native player showed none
//  (docs/bugs/2026-12-13-script-drawn-subtitles-not-in-native-player.md). A hook in the page's
//  world sees the text the page reads from a response and notes the address when the text is a
//  WebVTT or SubRip file; the video bridge keeps the addresses per frame, and the native player
//  offers them as tracks, fetched again with the frame's Referer like any `<track>` file.
//

import Foundation

public enum FetchedSubtitles {
    /// The files kept per frame, the newest: a page that fetches one file per language a viewer
    /// tries keeps a short list; an endless list would be a page's own doing.
    public static let maximumFiles = 8

    /// How much of a body is looked at: the signature and the first cue.
    public static let headLength = 2048

    /// The longest address kept; a longer one is no subtitle file's.
    public static let maximumAddressLength = 4096

    /// A file the page's script read, as the video bridge reports it (`PageVideo.fetchedFiles`).
    public struct File: Decodable, Equatable, Sendable {
        /// Its address after redirects (`Response.url`, `XMLHttpRequest.responseURL`).
        public var src: String
        /// "vtt" or "srt".
        public var format: String

        public init(src: String, format: String) {
            self.src = src
            self.format = format
        }
    }

    /// `function(responseProto, xhrProto, decode, note) -> install`, in the page's own world in
    /// every frame before the page's scripts (`videoShim`). Called there, it only takes what it
    /// needs (`Reflect.apply`, `Object.defineProperty`, the string, regular expression and promise
    /// methods, WebKit's `url`, `readyState` and `responseURL` getters), so a page that replaces
    /// them later changes nothing. `install()` then wraps the reads, not the requests:
    /// `Response.prototype.text` and `arrayBuffer` (the promise the page gets is the one the
    /// method it wraps gave, with one more reaction on it), and the getters of
    /// `XMLHttpRequest.prototype.responseText` and `response`, as they are at that moment, so a
    /// page's own replacement keeps running under the hook. The shim installs it only once its
    /// frame has a video (`whenVideo`): a replaced reader is a function a page can tell from
    /// WebKit's, and a frame without a video has no use for the files
    /// (docs/bugs/2026-12-17-fetched-subtitle-hooks-on-every-page.md).
    /// A body whose first `headLength` characters open a WebVTT file (`WEBVTT` after an optional
    /// byte order mark) or a SubRip one (a number, then a `-->` timing line) is noted as
    /// `note('vtt <address>')` or `note('srt <address>')`; the address is the response's own
    /// (`url`, `responseURL`), http(s) only. WebVTT that names image sprites (`#xywh=`, seek
    /// previews) or carries `X-TIMESTAMP-MAP` (an HLS stream's subtitle segment, which the stream
    /// gives the player itself) is left out. The body decides, not the type: a file the player
    /// cannot read as subtitles is no use whatever it is served as. `decode(buffer)` reads the
    /// first bytes of an `ArrayBuffer` as text (null for anything else). Nothing is read that the
    /// page did not read; a response the page never reads as text is not seen, nor one it read
    /// before `install()`. Each replacement goes in through `PageFunctions.replaceBuiltIn`, as in
    /// `fullscreenRequests`, so a page reads no source of it
    /// (docs/bugs/2026-11-21-video-bridge-names-identify-browser.md); a receiver that is no
    /// response (no `url`) or no request (no `readyState`) goes to WebKit's own, and a getter that
    /// throws (`responseText` of a request whose `responseType` is not text) throws from WebKit's
    /// own, in tail position. A page's own replacement installed before the hook runs under it,
    /// and an error it makes there shows one unnamed `user-script:` frame.
    public static let hook = """
        function(rp, xp, decode, note) {
          'use strict';
          var apply = Reflect.apply, define = Object.defineProperty, describe = Object.getOwnPropertyDescriptor;
          var slice = String.prototype.slice, indexOf = String.prototype.indexOf, then = Promise.prototype.then;
          var exec = RegExp.prototype.exec, test = RegExp.prototype.test;
          var WM = WeakMap, get = WM.prototype.get, set = WM.prototype.set, replace = \(PageFunctions.replaceBuiltIn);
          function pattern(re) { define(re, 'exec', {value: exec}); return re; }
          var vtt = pattern(/^\\uFEFF?WEBVTT(?:[ \\t\\r\\n]|$)/);
          var srt = pattern(/^\\uFEFF?\\s*\\d+[ \\t]*\\r?\\n[ \\t]*\\d{1,2}:\\d{2}:\\d{2}[,.]\\d{1,3}[ \\t]*-->/);
          var web = pattern(/^https?:/i);
          var urlOf = rp && describe(rp, 'url');
          var ready = xp && describe(xp, 'readyState'), responseURL = xp && describe(xp, 'responseURL');
          var checked = new WM();
          function kindOf(text) {
            var head = apply(slice, text, [0, \(headLength)]);
            if (apply(test, vtt, [head])) {
              if (apply(indexOf, head, ['#xywh=']) >= 0 || apply(indexOf, head, ['X-TIMESTAMP-MAP']) >= 0) { return ''; }
              return 'vtt';
            }
            return apply(test, srt, [head]) ? 'srt' : '';
          }
          function look(body, url) {
            try {
              var text = typeof body === 'string' ? body : decode(body);
              if (typeof text !== 'string' || typeof url !== 'string' || url.length > \(maximumAddressLength)
                  || !apply(test, web, [url])) { return; }
              var kind = kindOf(text);
              if (kind) { note(kind + ' ' + url); }
            } catch (err) {}
          }
          function current(o, name, part) { var d = describe(o, name); return d ? d[part] : undefined; }
          return function() {
            if (rp && urlOf && urlOf.get) {
              var address = function(r) { try { return apply(urlOf.get, r, []); } catch (err) { return ''; } };
              var reads = {text() {}, arrayBuffer() {}};
              var reader = function(read) {
                return function(self, args) {
                  var done = apply(read, self, args), url = address(self);
                  try { apply(then, done, [function(body) { look(body, url); }, function() {}]); } catch (err) {}
                  return done;
                };
              };
              var text = current(rp, 'text', 'value'), buffer = current(rp, 'arrayBuffer', 'value');
              if (typeof text === 'function') { replace(rp, 'text', 'value', reads, reader(text), urlOf.get); }
              if (typeof buffer === 'function') { replace(rp, 'arrayBuffer', 'value', reads, reader(buffer), urlOf.get); }
            }
            if (xp && ready && ready.get && responseURL && responseURL.get) {
              var check = function(x, body) {
                try {
                  if (apply(ready.get, x, []) !== 4 || apply(get, checked, [x]) === body) { return; }
                  apply(set, checked, [x, body]);
                  look(body, apply(responseURL.get, x, []));
                } catch (err) {}
              };
              var getters = {get responseText() { return ''; }, get response() { return null; }};
              var body = function(read) {
                return function(self) {
                  var got, ok = true;
                  try { got = apply(read, self, []); } catch (err) { ok = false; }
                  if (!ok) { return apply(read, self, []); }
                  check(self, got);
                  return got;
                };
              };
              var responseText = current(xp, 'responseText', 'get'), response = current(xp, 'response', 'get');
              if (typeof responseText === 'function') {
                replace(xp, 'responseText', 'get', getters, body(responseText), ready.get);
              }
              if (typeof response === 'function') { replace(xp, 'response', 'get', getters, body(response), ready.get); }
            }
          };
        }
        """

    /// `function(doc, deepVideos, arm) -> sweep`, in the video bridge's world in every frame: calls
    /// `arm()` once, as soon as the frame has a video, so the shim installs `hook` there and
    /// nowhere else. A video is seen by its `loadstart`, caught on the way down at `doc` and at
    /// each shadow root `sweep(roots)` was given (media events are not composed), or by `sweep`
    /// finding one (`deepVideos(doc)`), which the bridge runs at `DOMContentLoaded`, at `load` and
    /// after each click. A video loads before its player reads a subtitle file for it; a file read
    /// earlier is not seen.
    public static let whenVideo = """
        function(doc, deepVideos, arm) {
          var armed = false, watched = new WeakSet();
          function fire() { if (armed) { return; } armed = true; try { arm(); } catch (err) {} }
          function loaded(e) { var t = e.target; if (t && t.localName === 'video') { fire(); } }
          function watch(root) {
            if (armed || !root || watched.has(root)) { return; }
            watched.add(root);
            root.addEventListener('loadstart', loaded, true);
          }
          watch(doc);
          return function(roots) {
            if (armed) { return; }
            try { (roots || []).forEach(watch); if (deepVideos(doc).length) { fire(); } } catch (err) {}
          };
        }
        """

    /// `function(list, detail) -> list`: the video bridge's list of a frame's files after the
    /// hook's `detail` ("vtt <address>" or "srt <address>"): the file moves to the end, the newest,
    /// and the oldest go past `maximumFiles`. Anything else leaves the list as it was.
    public static let keep = """
        function(list, detail) {
          if (typeof detail !== 'string') { return list; }
          var space = detail.indexOf(' '), format = detail.slice(0, space), src = detail.slice(space + 1);
          if ((format !== 'vtt' && format !== 'srt') || !/^https?:/i.test(src) || src.length > \(maximumAddressLength)) {
            return list;
          }
          var out = list.filter(function(f) { return f.src !== src; });
          out.push({src: src, format: format});
          return out.slice(-\(maximumFiles));
        }
        """

    /// The language a file's address names, "" for none. The player has no label for a file the
    /// page fetched, so its name comes from this: a `lang`, `language`, `srclang` or `hl` query
    /// value, else the last word of the file's name (split at `.`, `_` and `-`, the extension
    /// left out), when it is a two-letter ISO 639 code or a three-letter one with a two-letter
    /// form ("film_tr.vtt", "en.vtt", "subs-eng.srt" give "tr", "en", "en"). A tokenised address
    /// names none.
    public static func language(of url: URL) -> String {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        for item in components?.queryItems ?? []
        where ["lang", "language", "srclang", "hl"].contains(item.name.lowercased()) {
            if let value = item.value, let code = isoCode(value) { return code }
        }
        var name = url.lastPathComponent
        if let dot = name.lastIndex(of: "."),
            ["vtt", "srt", "webvtt", "txt"].contains(name[dot...].dropFirst().lowercased())
        {
            name = String(name[..<dot])
        }
        let words = name.split(whereSeparator: { $0 == "." || $0 == "_" || $0 == "-" })
        return words.last.flatMap { isoCode(String($0)) } ?? ""
    }

    private static func isoCode(_ word: String) -> String? {
        let base = word.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? word
        guard (2...3).contains(base.count), base.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        // Three letters only for a language that also has two ("eng", "tur"): ISO 639-3 names
        // thousands, and a token's last word ("tok", "sub") is one of them too often.
        let code = Locale.LanguageCode(base.lowercased())
        guard code.isISOLanguage, let alpha2 = code.identifier(.alpha2), alpha2.count == 2 else { return nil }
        return alpha2
    }
}
