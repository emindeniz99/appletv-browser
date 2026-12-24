#!/usr/bin/env python3
"""The pages behind docs/research/2026-12-23-large-page-cost.md, and the log of what they measure.

  python3 server.py <port> <results.tsv>

Open it by another name for this Mac than 127.0.0.1 or localhost (one from /etc/hosts): the ads lists
take those two out of the rules that hide elements on every site, so a page there costs less than a
site's.

/page?kind=rows|mixed&n=<elements>&tag=<name>  one page; every byte but the tag is the same for
whoever asks. `rows`: n identical <div>s, siblings of each other. `mixed`: about n elements built as
a site builds them: story cards of 12 elements in sections of 12 cards, each with ids, links and
many different classes, under a style sheet of 300 rules. The elements come out of a <template> in
the page's last script, so none is styled or drawn before the clock starts. &loads=5 loads
the page again by itself, 3 s after each report, so the app is long started by the later ones
(&i counts them; it is the first column after the tag). &split=1 asks for the style and the layout in the page's last script, so the two
are timed apart (they then happen before DOMContentLoaded).

Each load appends one line: tag, i, kind, n, then ms from the moment the elements are in: DOMContentLoaded,
load, the main thread being free after the first frame callback (not the first drawn frame: the
note says why), the longest frame, what the frames after the first took beyond 25 ms
each, added up, until 3 s after the load; the split's style and layout; elements; the
viewport and scale; and which marker elements the block lists' CSS hid (one per list group).
"""
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

MARKERS = {
    "ads": "aff-content-col", "ads2": "wgAdBlockMessage", "ads3": "adsbyrunactive", "annoyances": "zalo-share-button", "badware": "buttonautocl", "privacy": "DCDOr",
    "privacy2": "plugin-daily_count",
}
SCRIPT = """
var q = new URLSearchParams(location.search), end, style = 0, layout = 0, frames = [], dcl = 0, load = 0;
document.getElementById('list').appendChild(document.getElementById('t').content);
var start = performance.now();
if (q.get('split') === '1') {
  var t = performance.now(); getComputedStyle(document.body).color; style = performance.now() - t;
  t = performance.now(); document.body.offsetHeight; layout = performance.now() - t;
}
end = start;
document.addEventListener('DOMContentLoaded', function() { dcl = performance.now() - end; });
addEventListener('load', function() { load = performance.now() - end;
  setTimeout(function() { requestAnimationFrame(function() { setTimeout(report, 3000); }); }, 0); });
function tick() { if (frames.length < 1000) { frames.push(performance.now() - end); requestAnimationFrame(tick); } }
// A message posted from the first frame's callback. It waits for WebKit's drawing, and also for any work
// queued before it, so it says when the main thread is free, not when the frame is seen.
var drawn = 0, channel = new MessageChannel();
channel.port1.onmessage = function() { drawn = performance.now() - end; };
requestAnimationFrame(function() { channel.port2.postMessage(0); });
requestAnimationFrame(tick);
function report() {
  var longest = 0, last = 0, rest = 0, hidden = [];
  frames.forEach(function(f, k) { longest = Math.max(longest, f - last);
    if (k > 1 && f - last > 25) { rest += f - last; } last = f; });
  document.querySelectorAll('[data-marker]').forEach(function(e) {
    if (getComputedStyle(e).display === 'none') { hidden.push(e.dataset.marker); } });
  var i = +(q.get('i') || 1);
  var row = [q.get('tag'), i, q.get('kind'), q.get('n'), dcl, load, drawn, longest, rest, style, layout,
    document.getElementsByTagName('*').length, innerWidth + 'x' + innerHeight + '@' + devicePixelRatio, hidden.join('+') || 'none'];
  fetch('/report', {method: 'POST', body: row.map(function(v) { return typeof v === 'number' ? Math.round(v) : v; }).join('\\t')});
  if (i < +(q.get('loads') || 1)) { q.set('i', i + 1); setTimeout(function() { location.href = location.pathname + '?' + q; }, 3000); }
}
"""


def rows(n):
    return "".join(f"<div>Row {i}</div>" for i in range(n))


def mixed(n):
    out = []
    for i in range(max(n // 12, 1)):
        if i % 12 == 0:
            out.append(("</section>" if i else "") + f'<section id="section-{i // 12}" class="grid grid--{i // 12 % 5}">')
        out.append(
            f'<article id="story-{i}" class="card card--{i % 7} topic-{i % 23}"><a class="card__link" href="/story/{i}">'
            f'<div class="card__media ratio-{i % 4}"><span class="badge badge--{i % 9}">New</span></div>'
            f'<h3 class="card__title size-{i % 6}">A headline of a story, number {i}</h3></a>'
            f'<p class="card__text tone-{i % 11}">Two lines of summary text that say what the story is about.</p>'
            f'<div class="meta meta--{i % 3}"><time class="meta__time">10:{i % 60:02}</time>'
            f'<ul class="tags"><li class="tags__item"><a class="tag tag--{i % 53}" href="/tag/{i % 53}">Tag</a></li></ul>'
            "</div></article>")
    return "".join(out) + "</section>"


NAMES = [("card--", 7), ("topic-", 23), ("ratio-", 4), ("badge--", 9), ("size-", 6), ("tone-", 11), ("meta--", 3),
         ("tag--", 53), ("grid--", 5)]
SHEET = "body{margin:40px;font:24px sans-serif;background:#fff;color:#111}.card{padding:8px}.card a{color:#036}" + "".join(
    f".{name}{k % size}{' a' * (k % 2)}{{margin-top:{k % 9}px}}" for k in range(33) for name, size in NAMES)


# What a viewer sees of a consent banner until it is answered, over a page of n mixed elements.
# /banner?kind=<one of these>&n=&tag=: `onetrust` is hidden in advance (prehide) and answered by its
# rule; `coki61` is answered by its rule with nothing hidden in advance; `cosmetic` can only be hidden.
# One line each load: tag, kind, n, ms from the load to the answer, the frames drawn with the banner
# showing before it, and ms from the first of those frames to the answer.
BANNERS = {
    "onetrust": ('<div id="onetrust-banner-sdk" class="b" role="dialog"><button id="onetrust-accept-btn-handler">Accept'
                 ' all</button><button id="onetrust-reject-all-handler">Reject all</button></div>', "onetrust-banner-sdk"),
    "coki61": ('<div id="coki61" class="b"><button class="cok_but1">Reject</button></div>', "coki61"),
    "cosmetic": ('<div class="cc_banner-wrapper" id="cc"><div class="cc_banner b">Cookies. <a class="cc_btn">Got it!</a>'
                 "</div></div>", "cc"),
}
BANNER_SCRIPT = """
var q = new URLSearchParams(location.search), banner = document.getElementById(NAME), load = 0, seen = 0, first = 0, done = false;
document.getElementById('list').appendChild(document.getElementById('t').content);
function gone() { var s = getComputedStyle(banner); return s.display === 'none' || s.opacity === '0' || s.visibility === 'hidden'; }
function answered(how) { if (done) { return; } done = true; var now = performance.now();
  fetch('/report', {method: 'POST', body: ['banner', q.get('tag'), q.get('kind'), q.get('n'), how, Math.round(now - load), seen,
    seen ? Math.round(now - first) : 0].join('\\t')}); }
banner.addEventListener('click', function(e) { if (e.target.tagName === 'BUTTON') { banner.remove(); answered(e.target.textContent.trim()); } });
addEventListener('load', function() { load = performance.now(); setTimeout(function() { answered('never'); }, 12000); });
function look() { if (done) { return; } if (!gone()) { if (!seen) { first = performance.now(); } seen++; }
  else if (q.get('kind') === 'cosmetic') { answered('hidden'); return; } requestAnimationFrame(look); }
requestAnimationFrame(look);
"""


def banner_page(kind, n):
    markup, name = BANNERS[kind]
    return (f"<!doctype html><html><head><meta charset=utf-8><title>{kind}</title><style>{SHEET}"
            ".b{position:fixed;left:0;right:0;bottom:0;padding:40px;background:#222;color:#fff}</style></head><body>"
            f"<template id=t>{mixed(n)}</template><div id=list></div>{markup}"
            f"<script>{BANNER_SCRIPT.replace('NAME', repr(name))}</script></body></html>").encode()


def document(kind, n):
    body = rows(n) if kind == "rows" else mixed(n)
    marks = "".join(f'<div class="{c}" data-marker="{g}">m</div>' for g, c in MARKERS.items())
    return (f"<!doctype html><html><head><meta charset=utf-8><meta name=viewport content='width=device-width'>"
            f"<title>{kind} {n}</title><style>{SHEET}</style></head><body>{marks}<template id=t>{body}</template><div id=list></div>"
            f"<script>{SCRIPT}</script></body></html>").encode()


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlsplit(self.path)
        query = parse_qs(url.query)
        make = {"/page": document, "/banner": banner_page}.get(url.path)
        found = make is not None
        data = make(query["kind"][0], int(query["n"][0])) if make else b""
        self.send_response(200 if found else 404)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):
        line = self.rfile.read(int(self.headers["Content-Length"])).decode()
        with open(sys.argv[2], "a") as log:
            log.write(line + "\n")
        self.send_response(204)
        self.end_headers()

    def log_message(self, *args):
        pass


ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
