//
//  FrameProbe.swift
//  BrowserCore
//
//  A developer probe for sites whose player will not start: `-WBFrameProbe YES` adds a script to
//  every frame, in WebKit's default client world, that reports what the frame does with media
//  (frames it adds, its video and audio elements, the stream and script requests it makes,
//  whether Media Source exists, its uncaught errors, the clicks its player receives). The app
//  writes each report to the diagnostics log as one line. Off unless the launch argument is
//  given; never in a private tab unless `-WBTestPrivate` is given too (docs/testing.md).
//
//  Addresses leave the frame as `scheme://host` only, and the app cuts every address left in a
//  message (an error's text, say) down to the same before writing it (docs/privacy.md).
//

import Foundation

public enum FrameProbe {
    /// The script message handler; only the client world has it, so a page cannot post to it.
    public static let messageName = "__wbFrameProbe"

    /// One frame sends at most this many reports; the last one says the rest are dropped.
    public static let frameLimit = 150

    /// What one report becomes in the diagnostics log, or nil for a message that is not a
    /// report: `Frame sub player.example: video ev=error src=https://cdn.example …`. Every
    /// address in the text is cut to its scheme and host.
    public static func line(message body: Any, frameHost: String, isMainFrame: Bool) -> String? {
        guard let message = body as? [String: Any], let kind = message["kind"] as? String,
            let detail = message["detail"] as? String, kind.count <= 20,
            kind.allSatisfy({ $0.isLetter })
        else { return nil }
        let host = frameHost.isEmpty ? "-" : frameHost
        return "Frame \(isMainFrame ? "main" : "sub") \(host): \(kind) \(redactAddresses(detail))"
    }

    /// `text` with every address in it (`https://…`, `blob:https://…`, `//host/…`) cut to its
    /// scheme and host, so a path, query or fragment with a token never reaches the log.
    public static func redactAddresses(_ text: String) -> String {
        var result = ""
        var rest = Substring(text)
        // An address and everything up to the next space, quote or bracket.
        let addressPattern = #/(?i)(blob:)?(https?|wss?|ftp):\/\/[^\s'"<>()\[\]]+/#
        while let match = rest.firstMatch(of: addressPattern) {
            result += rest[..<match.range.lowerBound]
            let address = String(rest[match.range])
            result += shortened(address)
            rest = rest[match.range.upperBound...]
        }
        return result + rest
    }

    private static func shortened(_ address: String) -> String {
        var prefix = ""
        var body = address
        if body.lowercased().hasPrefix("blob:") {
            prefix = "blob:"
            body = String(body.dropFirst(5))
        }
        guard let components = URLComponents(string: body), let scheme = components.scheme,
            let host = components.host, !host.isEmpty
        else {
            // Not an address URLComponents reads: keep the scheme alone.
            return prefix + (body.split(separator: ":").first.map { "\($0)://?" } ?? "?")
        }
        let port = components.port.map { ":\($0)" } ?? ""
        return "\(prefix)\(scheme.lowercased())://\(host)\(port)"
    }

    /// How many probe lines one tab writes for one page, so a busy page cannot push everything
    /// else out of the 256 KB log. The count starts over when the next page commits.
    public struct Budget: Sendable {
        public static let perPage = 400

        public enum Admission: Equatable, Sendable {
            /// Write the line.
            case write
            /// Write this notice instead, once: the page used its budget.
            case notice(String)
            /// Write nothing.
            case drop
        }

        private var written = 0

        public init() {}

        public mutating func admit() -> Admission {
            written += 1
            if written <= Self.perPage { return .write }
            if written == Self.perPage + 1 {
                return .notice("Frame probe: \(Self.perPage) lines for this page; the rest are dropped")
            }
            return .drop
        }

        public mutating func reset() { written = 0 }
    }

    /// Runs at document start in every frame, in the default client world: it sees the frame's
    /// DOM but not its JavaScript, so it cannot change how the page behaves. It reads, and posts
    /// `{kind, detail}` for:
    ///
    /// - `frame`: once, whether this is the top frame, the referrer's origin, whether
    ///   `MediaSource`, `ManagedMediaSource` and `WebKitMediaSource` exist, and what
    ///   `canPlayType` says about HLS.
    /// - `dom`: at DOMContentLoaded, load, and 3 s and 10 s after load, the number of videos,
    ///   audios and frames, the player libraries recognised by their markup, and whether Answer
    ///   Cookie Banners' script is in the frame (`consent`: its sender, in this world too).
    /// - `iframe`: a frame added or pointed elsewhere, as the origin it loads.
    /// - `video` / `audio`: a media element's event (loadstart, play, pause, error …) with its
    ///   source's origin and extension, `readyState`, `networkState`, the time, whether it is
    ///   muted and the error code.
    /// - `request`: a media request (playlist, segment, file, subtitles, key) from resource
    ///   timing, as initiator, origin and extension, once per origin and extension; `script`:
    ///   each script's origin and file name; `api`: each fetch or XHR origin, once.
    /// - `error` / `rejection` / `loaderror`: uncaught errors (message and source origin),
    ///   unhandled rejections (message) and elements that failed to load.
    /// - `click`: pointerdown, mousedown and click on a player element or anywhere in a subframe,
    ///   with `isTrusted` and the target's tag, id and classes.
    ///
    /// Each distinct report is sent once, and a frame sends at most `frameLimit`.
    public static let script = #"""
        (function(){
          if (window.__wbFrameProbeOn) { return; }
          window.__wbFrameProbeOn = true;
          var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.__wbFrameProbe;
          if (!handler) { return; }
          var limit = 150, sent = 0, seen = {};
          function post(kind, detail, key) {
            var text = String(detail).slice(0, 300);
            key = kind + ' ' + (key === undefined ? text : key);
            if (seen[key] || sent >= limit) { return; }
            seen[key] = true;
            sent++;
            if (sent === limit) { kind = 'limit'; text = 'this frame sent ' + limit + ' reports; the rest are dropped'; }
            try { handler.postMessage({kind: kind, detail: text}); } catch (err) {}
          }
          function origin(u) {
            if (!u) { return '-'; }
            try {
              var x = new URL(String(u), location.href);
              if (x.protocol === 'blob:') { return 'blob:' + origin(x.pathname); }
              if (x.protocol === 'http:' || x.protocol === 'https:') { return x.protocol + '//' + x.host; }
              return x.protocol;
            } catch (err) { return '?'; }
          }
          function ext(u) {
            try {
              var m = /\.([a-z0-9]{1,5})$/i.exec(new URL(String(u), location.href).pathname);
              return m ? m[1].toLowerCase() : '-';
            } catch (err) { return '-'; }
          }
          function label(el) {
            if (!el || el.nodeType !== 1) { return String(el && el.nodeName || '-'); }
            var s = el.tagName.toLowerCase();
            if (el.id) { s += '#' + el.id; }
            var c = typeof el.className === 'string' ? el.className.trim().split(/\s+/).slice(0, 3).join('.') : '';
            if (c) { s += '.' + c; }
            return s.slice(0, 90);
          }
          var hls = '?';
          try { hls = document.createElement('video').canPlayType('application/vnd.apple.mpegurl') || 'no'; } catch (err) {}
          post('frame', 'top=' + (window.top === window ? 'yes' : 'no') + ' referrer=' + origin(document.referrer) +
            ' MediaSource=' + typeof window.MediaSource + ' ManagedMediaSource=' + typeof window.ManagedMediaSource +
            ' WebKitMediaSource=' + typeof window.WebKitMediaSource + ' hls=' + hls);

          var players = [['.jwplayer,.jw-wrapper', 'jwplayer'], ['.video-js', 'video.js'], ['.plyr', 'plyr'],
            ['.art-video-player', 'artplayer'], ['.dplayer', 'dplayer'], ['media-player,[data-media-player]', 'vidstack'],
            ['.mejs__container', 'mediaelement'], ['[data-player],.clappr-player', 'clappr'], ['.flowplayer', 'flowplayer'],
            ['.fluid_video_wrapper', 'fluidplayer'], ['.shaka-video-container', 'shaka'], ['#player,.player', '#player']];
          function dom(when) {
            try {
              var found = players.filter(function(p) { return document.querySelector(p[0]); }).map(function(p) { return p[1]; });
              post('dom', when + ' videos=' + document.getElementsByTagName('video').length +
                ' audios=' + document.getElementsByTagName('audio').length +
                ' iframes=' + document.getElementsByTagName('iframe').length + ' players=' + (found.join(',') || '-') +
                ' consent=' + (typeof window.autoconsentSendMessage === 'function' ? 'yes' : 'no'),
                when);
            } catch (err) {}
          }
          document.addEventListener('DOMContentLoaded', function() { dom('ready'); });
          window.addEventListener('load', function() {
            dom('load');
            setTimeout(function() { dom('load+3s'); }, 3000);
            setTimeout(function() { dom('load+10s'); }, 10000);
          });

          function frameEl(el) {
            if (el && el.tagName === 'IFRAME') {
              var src = el.getAttribute('src');
              post('iframe', origin(src ? el.src : 'about:blank') + ' ' + label(el));
            }
          }
          try {
            new MutationObserver(function(records) {
              records.forEach(function(r) {
                if (r.type === 'attributes') { frameEl(r.target); return; }
                for (var i = 0; i < r.addedNodes.length; i++) {
                  var n = r.addedNodes[i];
                  if (n.nodeType !== 1) { continue; }
                  frameEl(n);
                  if (n.getElementsByTagName) { Array.prototype.forEach.call(n.getElementsByTagName('iframe'), frameEl); }
                }
              });
            }).observe(document, {subtree: true, childList: true, attributes: true, attributeFilter: ['src']});
          } catch (err) {}

          ['loadstart', 'loadedmetadata', 'canplay', 'play', 'playing', 'pause', 'ended', 'volumechange', 'waiting',
            'stalled', 'suspend', 'abort', 'emptied', 'error'].forEach(function(type) {
            document.addEventListener(type, function(e) {
              var m = e.target;
              if (!m || (m.tagName !== 'VIDEO' && m.tagName !== 'AUDIO')) { return; }
              var src = m.currentSrc || m.src || '';
              var error = m.error ? m.error.code + (m.error.message ? ' ' + m.error.message : '') : '-';
              post(m.tagName.toLowerCase(), 'ev=' + type + ' src=' + origin(m.getAttribute('src') ? m.src : '') +
                ' current=' + origin(m.currentSrc) + ' ext=' + ext(src) + ' ready=' + m.readyState +
                ' network=' + m.networkState + ' time=' + (m.currentTime || 0).toFixed(1) +
                ' muted=' + (m.muted || m.volume === 0 ? 'yes' : 'no') + ' error=' + error +
                ' sources=' + m.getElementsByTagName('source').length + ' ' + label(m));
            }, true);
          });

          var media = /^(m3u8|mpd|mp4|m4v|mov|ts|m4s|aac|webm|mkv|vtt|srt|key)$/;
          try {
            new PerformanceObserver(function(list) {
              list.getEntries().forEach(function(e) {
                var o = origin(e.name), x = ext(e.name), t = e.initiatorType;
                var status = e.responseStatus ? ' status=' + e.responseStatus : '';
                if (media.test(x)) {
                  post('request', t + ' ' + o + ' .' + x + status, t + ' ' + o + ' ' + x + status);
                } else if (t === 'script') {
                  var file = '-';
                  try { file = new URL(e.name).pathname.split('/').pop() || '-'; } catch (err) {}
                  if (!/^[\w.\-]{1,60}$/.test(file)) { file = '?'; }
                  post('script', o + ' ' + file);
                } else if (t === 'fetch' || t === 'xmlhttprequest') {
                  post('api', t + ' ' + o + status);
                }
              });
            }).observe({type: 'resource', buffered: true});
          } catch (err) {}

          window.addEventListener('error', function(e) {
            var t = e.target;
            if (t && t !== window && t.tagName) {
              post('loaderror', label(t) + ' ' + origin(t.src || t.href || t.currentSrc));
              return;
            }
            post('error', (e.message || '-') + ' at ' + origin(e.filename) + ':' + (e.lineno || 0));
          }, true);
          window.addEventListener('unhandledrejection', function(e) {
            var r = e.reason, text = '-';
            try { text = r && r.message ? (r.name ? r.name + ': ' : '') + r.message : String(r); } catch (err) {}
            post('rejection', text);
          });

          var sub = window.top !== window;
          function playerish(el) {
            for (var i = 0; el && el.nodeType === 1 && i < 8; i++, el = el.parentElement) {
              var s = el.tagName + ' ' + (el.id || '') + ' ' + (typeof el.className === 'string' ? el.className : '');
              if (/VIDEO|IFRAME|play|video|jw-|vjs|plyr|vds|media/i.test(s)) { return true; }
            }
            return false;
          }
          ['pointerdown', 'mousedown', 'click'].forEach(function(type) {
            window.addEventListener(type, function(e) {
              if (!sub && !playerish(e.target)) { return; }
              var target = e.target, key = type + ' ' + Date.now() + ' ' + Math.random();
              // After the page's own handlers, to see whether one of them cancelled it.
              setTimeout(function() {
                post('click', type + ' trusted=' + e.isTrusted + ' ' + label(target) +
                  (e.defaultPrevented ? ' prevented' : ''), key);
              }, 0);
            }, true);
          });
        })();
        """#
}
