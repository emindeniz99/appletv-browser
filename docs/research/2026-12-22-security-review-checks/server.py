"""Pages for page.swift, on the loopback interface only: / is an empty page, /x/<name> a picture,
printed when asked for. For docs/audits/2026-12-22-review-since-1203.md."""

import http.server
import sys

PICTURE = (
    b"GIF89a\x01\x00\x01\x00\x80\x00\x00\x00\x00\x00\x00\x00\x00!\xf9\x04\x01\x00\x00\x00\x00,"
    b"\x00\x00\x00\x00\x01\x00\x01\x00\x00\x02\x02D\x01\x00;"
)


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        is_picture = self.path.startswith("/x/")
        if is_picture:
            print(self.path, flush=True)
        body = PICTURE if is_picture else b"<!doctype html><title>page</title><body>page</body>"
        self.send_response(200)
        self.send_header("Content-Type", "image/gif" if is_picture else "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass


http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
