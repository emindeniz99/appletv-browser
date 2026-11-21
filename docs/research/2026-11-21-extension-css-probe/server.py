#!/usr/bin/env python3
"""Pages for the extension CSS probe (Probe.swift), on 127.0.0.1 only.

/top     a page with #t, an iframe on the same host and one on localhost (the
         same server under another name); state() reports what each document
         sees of the sheets
/frame   a frame that posts its state to the page every 200 ms
/slow    /top, answered after 3 s (a load still under way)

Usage: server.py [port]   (default 8790)
"""
import http.server
import sys
import time
from urllib.parse import urlparse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8790

# What a document reports: #t's colour and background, and every place the page
# could find a probe sheet: its style sheets, adopted sheets and style elements.
MINE = """
function mine() {
  var t = document.getElementById('t');
  var s = getComputedStyle(t);
  var leak = 0;
  var scan = function (sheet) {
    try { for (var r of sheet.cssRules) { if (r.cssText.indexOf('wbprobe') >= 0) { leak++; } } } catch (e) {}
  };
  for (var sheet of document.styleSheets) { scan(sheet); }
  for (var sheet of document.adoptedStyleSheets) { scan(sheet); }
  return { color: s.color, bg: s.backgroundColor, sheets: document.styleSheets.length,
    adopted: document.adoptedStyleSheets.length, styles: document.querySelectorAll('style').length, leak: leak };
}
"""


def top(port):
    return f"""<!doctype html><meta charset=utf-8><title>probe</title>
<style>#t {{ color: rgb(0, 0, 0); }}</style>
<p id=t class=f>top</p>
<iframe id=same src="/frame?n=same"></iframe>
<iframe id=other src="http://localhost:{port}/frame?n=other"></iframe>
<script>
{MINE}
window.persisted = 'no';
addEventListener('pageshow', function (e) {{ if (e.persisted) {{ window.persisted = 'yes'; }} }});
window.docId = Math.random().toString(36).slice(2, 8);
var framesSeen = {{}};
addEventListener('message', function (e) {{ if (e.data && e.data.n) {{ framesSeen[e.data.n] = e.data.s; }} }});
function state() {{
  return JSON.stringify({{ doc: docId, url: location.pathname + location.search, persisted: persisted, top: mine(),
    same: framesSeen.same, other: framesSeen.other, late: framesSeen.late }});
}}
function addFrame() {{
  var f = document.createElement('iframe');
  f.src = '/frame?n=late';
  document.body.appendChild(f);
}}
</script>"""


FRAME = f"""<!doctype html><meta charset=utf-8><p id=t class=f>frame</p>
<script>
{MINE}
var n = new URLSearchParams(location.search).get('n');
setInterval(function () {{ parent.postMessage({{ n: n, s: mine() }}, '*'); }}, 200);
</script>"""


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        path = urlparse(self.path).path
        if path == "/slow":
            time.sleep(3)
            body = top(PORT)
        elif path == "/top":
            body = top(PORT)
        elif path == "/frame":
            body = FRAME
        else:
            self.send_response(404)
            self.end_headers()
            return
        data = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, format, *args):
        sys.stderr.write("server: " + format % args + "\n")


http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
