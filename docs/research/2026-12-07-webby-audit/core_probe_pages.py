"""Probe pages for the Webby core audit (docs/research/2026-12-07-webby-audit-core.md).

Run: python3 -I core_probe_pages.py <port>. It binds 127.0.0.1 only, so macOS asks nothing.
Then launch the app in a simulator with `-WBOpenURL http://127.0.0.1:<port>/race` (or /form)
through `mise run wb -- launch --sim <udid> -- ...` and read the screen with `mise run wb -- ui`.

/race   starts a load to http://localhost:<port>/hang after 2 s; /hang answers after 40 s.
/form   a date input, a bare contenteditable, a select with a disabled first option and a plain
        text field (the control), at fixed places; #log at the top shows the clicks that landed.
"""
import http.server
import sys
import time

PORT = int(sys.argv[1])

RACE = f"""<!doctype html><title>Race</title>
<body style="font:40px sans-serif;background:#fff">
<p id=state>Race page on 127.0.0.1. Starting a slow load to localhost in 2 s.</p>
<script>setTimeout(function(){{document.getElementById('state').textContent='Waiting for localhost';
location.href='http://localhost:{PORT}/hang';}},2000);</script></body>"""

FORM = """<!doctype html><title>Form</title>
<body style="font:36px sans-serif;background:#fff;margin:0">
<input id=d type=date style="position:fixed;left:200px;top:300px;width:400px;height:80px;font:36px sans-serif">
<div id=ce contenteditable style="position:fixed;left:760px;top:300px;width:400px;height:80px;border:3px solid #333">edit me</div>
<select id=s style="position:fixed;left:1320px;top:300px;width:400px;height:80px;font:36px sans-serif">
<option disabled selected>Choose one</option><option>Alpha</option><option>Beta</option></select>
<p id=log style="position:fixed;left:200px;top:20px">log:</p>
<input id=t placeholder="plain text" style="position:fixed;left:200px;top:450px;width:400px;height:80px;font:36px sans-serif">
<script>
var log=document.getElementById('log');
function note(t){log.textContent+=' '+t;}
document.getElementById('d').addEventListener('change',function(){note('date='+this.value);});
document.getElementById('d').addEventListener('focus',function(){note('date-focus');});
document.getElementById('d').addEventListener('click',function(){note('date-click');});
document.getElementById('ce').addEventListener('click',function(){note('ce-click');});
document.getElementById('ce').addEventListener('input',function(){note('ce='+this.innerText);});
document.getElementById('s').addEventListener('change',function(){note('select='+this.selectedIndex);});
</script></body>"""


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith("/hang"):
            time.sleep(40)
            body = "<!doctype html><title>Slow</title><p>slow page</p>"
        elif self.path.startswith("/race"):
            body = RACE
        elif self.path.startswith("/form"):
            body = FORM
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


http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
