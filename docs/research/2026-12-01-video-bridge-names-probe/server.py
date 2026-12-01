#!/usr/bin/env python3
"""Pages for the video bridge names probe (Probe.swift), on 127.0.0.1 only.

/m?cfg=<name>  the page under test: a video, a same-origin frame (/child) and its own first
               script, which records into window.__R what a page can learn (see PAGE below)
/child         a same-origin frame with nothing of its own
/v.mp4         a 5 s test video, rendered with ffmpeg on the first run into $TMPDIR

Usage: server.py [port]   (default 8791)
"""
import http.server
import os
import subprocess
import sys
import tempfile
from urllib.parse import urlparse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8791
VIDEO = os.path.join(tempfile.gettempdir(), "wb-video-names-probe.mp4")

# The page's own first script. Each key of __R is one thing a page can check:
#  webkit      typeof window.webkit (a script message handler in the page's world makes it)
#  order       which document-start scripts ran first in this frame, from session storage
#  names       the names on window that start with "__"
#  extra       names on window that a fresh same-origin about:blank frame's window lacks
#  blankSync   in that fresh frame, read at once: did the browser's page-world script run there
#              (its mark), is window.webkit there, and is the frame's webkitEnterFullscreen native
#  heard       which of the page's own listeners for the shim's event type heard it, when the
#              page calls video.webkitEnterFullscreen() (a page that knows the type)
#  shim        what the shim saw: whether its event came back cancelled
#  pageDispatch the page dispatching that type itself: returned, defaultPrevented, heard
#  shapes      name, length, own properties, prototype, toString and `new` of native functions,
#              of the shim's replacements and of a method shorthand and a plain function
#  callBad     webkitEnterFullscreen called on a plain object: message and stack
#  toString    the page's toString checks: on the video method, on toString itself, and from
#              the fresh frame's realm
#  pip         Picture in Picture and full screen as the video reports them after its metadata
PAGE = r"""<!doctype html><meta charset=utf-8><title>probe</title><body>
<script>
(function () {
  var R = window.__R = {cfg: location.search};
  var T = new URLSearchParams(location.search).get('t') || 'none';
  var str = Function.prototype.toString;
  function src(fn) { try { return str.call(fn).replace(/\s+/g, ' ').slice(0, 70); } catch (e) { return 'throws ' + e.message; } }
  function shape(fn) {
    if (typeof fn !== 'function') { return String(fn); }
    var s = {name: fn.name, length: fn.length, own: Object.getOwnPropertyNames(fn).join(','),
             proto: Object.prototype.hasOwnProperty.call(fn, 'prototype'), src: src(fn)};
    try { new fn(); s.newErr = 'none'; } catch (e) { s.newErr = e.constructor.name + ': ' + e.message; }
    return s;
  }
  function desc(o, k) {
    var d = o && Object.getOwnPropertyDescriptor(o, k);
    if (!d) { return 'none'; }
    return {enumerable: d.enumerable, configurable: d.configurable, writable: d.writable, set: !!d.set,
            get: d.get ? shape(d.get) : null, value: d.value ? shape(d.value) : null};
  }
  R.webkit = typeof window.webkit;
  try { R.order = sessionStorage.getItem('order'); } catch (e) { R.order = 'err'; }
  R.names = Object.getOwnPropertyNames(window).filter(function (n) { return /^__/.test(n); });
  R.symbols = Object.getOwnPropertySymbols(window).map(String);
  // Data properties of window that are neither WebKit's interface objects nor the few built-in
  // values: what a script of the browser's would add.
  R.plain = Object.getOwnPropertyNames(window).filter(function (n) {
    if (/^\d+$/.test(n) || n === '__R') { return false; }
    var d = Object.getOwnPropertyDescriptor(window, n);
    if (!d || !('value' in d)) { return d && ((d.get && src(d.get).indexOf('[native code]') < 0) || (d.set && src(d.set).indexOf('[native code]') < 0)); }
    var x = d.value;
    if (typeof x === 'function') { return src(x).indexOf('[native code]') < 0; }
    if (x === window || x === null || x === undefined || typeof x === 'number') { return false; }
    return typeof x !== 'object' || Object.prototype.toString.call(x) === '[object Object]' || Array.isArray(x);
  });
  // webkitSupportsFullscreen before a video has data: with no source, preload=none, just made.
  var bare = document.createElement('video'), lazy = document.createElement('video');
  lazy.preload = 'none'; lazy.src = '/v.mp4';
  R.early = {bare: bare.webkitSupportsFullscreen, lazy: lazy.webkitSupportsFullscreen,
             bareDisplaying: bare.webkitDisplayingFullscreen};
  var f = document.createElement('iframe');
  f.style.display = 'none';
  document.body.appendChild(f);
  var w = f.contentWindow;
  var theirs = Object.getOwnPropertyNames(w);
  R.extra = Object.getOwnPropertyNames(window).filter(function (n) { return theirs.indexOf(n) < 0 && n !== '__R'; });
  R.blankSync = {pmark: w.__pmark, webkit: typeof w.webkit,
                 eft: src(w.HTMLVideoElement.prototype.webkitEnterFullscreen)};
  var v = document.getElementById('v') || (function () {
    var el = document.createElement('video'); el.id = 'v'; el.src = '/v.mp4'; el.muted = true; el.playsInline = true;
    el.width = 640; document.body.appendChild(el); return el;
  })();
  var heard = [];
  window.addEventListener(T + 'v', function () { heard.push('window-capture'); }, true);
  v.addEventListener(T + 'v', function () { heard.push('target'); });
  window.addEventListener(T + 'v', function () { heard.push('window-bubble'); });
  try { v.webkitEnterFullscreen(); } catch (e) { heard.push('threw ' + e.message); }
  R.heard = heard.slice();
  R.shim = window.__probeShim ? window.__probeShim.slice() : null;
  var own = new Event(T + 'v', {cancelable: true, bubbles: true});
  var returned = v.dispatchEvent(own);
  R.pageDispatch = {returned: returned, defaultPrevented: own.defaultPrevented, heard: heard.slice(R.heard.length)};
  var vp = HTMLVideoElement.prototype;
  R.shapes = {
    eft: shape(vp.webkitEnterFullscreen), eftFrame: shape(w.HTMLVideoElement.prototype.webkitEnterFullscreen),
    supports: desc(vp, 'webkitSupportsFullscreen'), displaying: desc(vp, 'webkitDisplayingFullscreen'),
    supportsMode: shape(vp.webkitSupportsPresentationMode),
    requestFullscreen: shape(Element.prototype.requestFullscreen),
    setActionHandler: window.MediaSession ? shape(MediaSession.prototype.setActionHandler) : 'none',
    toString: shape(Function.prototype.toString), toStringDesc: desc(Function.prototype, 'toString'),
    shorthand: shape(({webkitEnterFullscreen() {}}).webkitEnterFullscreen),
    shorthandGet: desc({get webkitSupportsFullscreen() { return true; }}, 'webkitSupportsFullscreen'),
    plain: shape(function enter() {})
  };
  try { vp.webkitEnterFullscreen.call({}); R.callBad = 'no throw'; }
  catch (e) { R.callBad = e.message + ' | ' + String(e.stack).replace(/\n/g, ' / '); }
  try { str.call({}); } catch (e) { R.toStringBad = e.message + ' | ' + String(e.stack).replace(/\n/g, ' / '); }
  R.toString = {method: src(vp.webkitEnterFullscreen), self: src(Function.prototype.toString),
                fromFrame: (function () { try { return w.Function.prototype.toString.call(vp.webkitEnterFullscreen).replace(/\s+/g, ' ').slice(0, 70); } catch (e) { return 'throws ' + e.message; } })(),
                selfFromFrame: (function () { try { return w.Function.prototype.toString.call(Function.prototype.toString).replace(/\s+/g, ' ').slice(0, 70); } catch (e) { return 'throws ' + e.message; } })()};
  v.addEventListener('loadedmetadata', function () {
    R.pip = {enabled: document.pictureInPictureEnabled, hasRequest: 'requestPictureInPicture' in vp,
             supportsPiP: v.webkitSupportsPresentationMode ? v.webkitSupportsPresentationMode('picture-in-picture') : 'none',
             supportsFS: v.webkitSupportsPresentationMode ? v.webkitSupportsPresentationMode('fullscreen') : 'none',
             supportsFullscreen: v.webkitSupportsFullscreen, displaying: v.webkitDisplayingFullscreen,
             mode: v.webkitPresentationMode};
    if (v.requestPictureInPicture) {
      try { v.requestPictureInPicture().then(function () { R.pip.request = 'resolved'; }, function (e) { R.pip.request = e.name + ': ' + e.message; }); }
      catch (e) { R.pip.request = 'threw ' + e.message; }
    }
  });
  setTimeout(function () {
    R.blankLater = {pmark: w.__pmark, webkit: typeof w.webkit, eft: src(w.HTMLVideoElement.prototype.webkitEnterFullscreen)};
    var g = document.createElement('iframe'); g.src = 'about:blank'; g.style.display = 'none';
    g.onload = function () { R.blankSrc = {pmark: g.contentWindow.__pmark, webkit: typeof g.contentWindow.webkit}; };
    document.body.appendChild(g);
    R.childPage = (function () { try { var c = document.querySelector('iframe[src="/child"]').contentWindow; return {pmark: c.__pmark, cmark: c.__cmark}; } catch (e) { return 'err ' + e.message; } })();
  }, 1000);
})();
</script>
<div id=box><video id=v src="/v.mp4" muted playsinline width=640></video></div>
<iframe src="/child" width=300 height=100 allowfullscreen></iframe>
</body>"""

CHILD = ("<!doctype html><meta charset=utf-8><body><div id=cbox><video id=cv src='/v.mp4' muted playsinline "
         "width=200></video></div></body>")


def ensure_video():
    if os.path.exists(VIDEO):
        return
    subprocess.run(
        ["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc=size=640x360:rate=30:duration=5",
         "-c:v", "libx264", "-pix_fmt", "yuv420p", "-movflags", "+faststart", "-y", VIDEO],
        check=True)


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def send(self, body, kind="text/html; charset=utf-8"):
        data = body if isinstance(body, bytes) else body.encode()
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        url = urlparse(self.path)
        if url.path == "/m":
            return self.send(PAGE)
        if url.path == "/child":
            return self.send(CHILD)
        if url.path == "/v.mp4":
            with open(VIDEO, "rb") as f:
                return self.send(f.read(), "video/mp4")
        self.send_response(404)
        self.end_headers()


if __name__ == "__main__":
    ensure_video()
    print(f"serving on 127.0.0.1:{PORT}", flush=True)
    http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
