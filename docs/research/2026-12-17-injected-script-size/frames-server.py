#!/usr/bin/env python3
"""The frame-heavy page behind docs/research/2026-12-17-injected-script-size.md.

usage: /usr/bin/python3 -I frames-server.py <port> <results.jsonl>

/frames?n=30&runs=8&label=x  a page with n same-origin frames (seq=1: one after another, so no
                             two load at once); when every frame has loaded it
                             posts its timings to /report and loads itself again, `runs` times.
/frame?i=..                  one frame: its first inline script (in <head>, so it runs right after
                             the browser's document-start scripts) reports how long after the
                             first byte of its response it ran.
POST /report                 appends one JSON line to <results.jsonl>.

Every response is no-store, so each load parses the same bytes again.
"""
import http.server, json, sys

port, results = int(sys.argv[1]), sys.argv[2]

PROBE = """<script>
(function(){
  var now = performance.now(), nav = performance.getEntriesByType('navigation')[0];
  window.__probe = {now: now, responseStart: nav ? nav.responseStart : -1,
    domInteractive: nav ? nav.domInteractive : -1};
})();
</script>"""

FRAME = """<!doctype html><html><head>""" + PROBE + """
<script>
window.addEventListener('load', function() {
  var p = window.__probe;
  parent.postMessage({frame: true, firstScript: p.now - p.responseStart}, '*');
});
</script></head><body><p>frame</p></body></html>"""

PAGE = """<!doctype html><html><head>""" + PROBE + """
<title>frames</title></head><body><p id="state">loading</p>
<script>
var q = new URLSearchParams(location.search), n = +q.get('n') || 30, runs = +q.get('runs') || 8;
var run = +q.get('run') || 0, label = q.get('label') || '', seq = q.get('seq') === '1';
var start = performance.now(), frames = [];
window.addEventListener('message', function(e) {
  if (!e.data || !e.data.frame) return;
  frames.push(e.data.firstScript);
  if (frames.length < n) { if (seq) addFrame(frames.length); return; }
  var allLoaded = performance.now();
  var report = {label: label, run: run, n: n, seq: seq, mainFirstScript: window.__probe.now - window.__probe.responseStart,
    framesLoadedMs: allLoaded - start, frameFirstScript: frames, ua: navigator.userAgent};
  fetch('/report', {method: 'POST', body: JSON.stringify(report)}).then(function() {
    document.getElementById('state').textContent = 'run ' + run + ' done';
    if (run + 1 < runs) {
      q.set('run', run + 1);
      setTimeout(function() { location.replace('/frames?' + q.toString()); }, 500);
    } else {
      document.getElementById('state').textContent = 'all runs done';
    }
  });
});
function addFrame(i) {
  var f = document.createElement('iframe');
  f.width = 60; f.height = 40;
  f.src = '/frame?i=' + i + '&run=' + run;
  document.body.appendChild(f);
}
if (seq) { addFrame(0); } else { for (var i = 0; i < n; i++) addFrame(i); }
</script></body></html>"""


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def send(self, body, kind='text/html; charset=utf-8'):
        data = body.encode()
        self.send_response(200)
        self.send_header('Content-Type', kind)
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        path = self.path.split('?')[0]
        if path == '/frames':
            return self.send(PAGE)
        if path == '/frame':
            return self.send(FRAME)
        self.send_error(404)

    def do_POST(self):
        if self.path != '/report':
            return self.send_error(404)
        body = self.rfile.read(int(self.headers.get('Content-Length', 0)))
        with open(results, 'a') as out:
            out.write(json.dumps(json.loads(body)) + '\n')
        self.send('ok', 'text/plain')


http.server.ThreadingHTTPServer(('127.0.0.1', port), Handler).serve_forever()
