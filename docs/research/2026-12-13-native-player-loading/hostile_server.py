#!/usr/bin/env python3
"""A media server that answers byte ranges badly, one misbehaviour per address.

Usage: python3 -I hostile_server.py [--port 8476]

Every address is /media/<mode>.mp4 and serves the same synthetic file (SIZE bytes, byte i is
i % 251, so a client can check what it got at any offset). The modes are the server behaviours
listed in docs/research/2026-12-13-native-player-loading.md; `MODES` below says what each does.
/state returns the request count per mode and token as JSON; /state?reset clears it.
Standard library only. It serves nothing but its own synthetic bytes.
"""

import argparse
import gzip
import json
import re
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

SIZE = 2 * 1024 * 1024
BODY = bytes(i % 251 for i in range(SIZE))
CAP = 16 * 1024

MODES = {
    "good": "206 with a true Content-Range for every Range; 200 without one",
    "ignore-range": "200 and the whole file whatever Range says",
    "cap": f"206 with at most {CAP} bytes per answer and a true Content-Range",
    "no-content-range": "206 without a Content-Range header",
    "star-total": "206 with Content-Range bytes a-b/* (total unknown)",
    "wrong-start": "206 from byte 0, whatever start was asked, and says so",
    "gzip": "gzip when the request accepts it: 200, the whole file, compressed Content-Length",
    "accept-ranges-none": "Accept-Ranges: none and 200 to every request",
    "drop": "promises the asked length, sends half of it, closes the connection",
    "changing": "a different total length on every request (a file replaced, another node)",
    "referer": "404 unless the Referer starts with ?need= (hotlink protection on every range)",
    "origin-required": "403 unless the request carries an Origin header",
    "token": "the address works for ?uses=N requests per ?t= token, then 404",
    "expires": "410 once the time passes ?exp= (seconds since the epoch)",
    "redirect": "302 to a signed address on mode signed, valid for ?ttl= seconds (default 2)",
    "signed": "403 once ?sig= (seconds since the epoch) is older than ?ttl=",
    "parallel": "429 with Retry-After while another request of this mode is in flight",
    "slow": "sends 1 KB per 0.5 s",
}

STATE = {"requests": {}}
LOCK = threading.Lock()
IN_FLIGHT = {"parallel": 0}


def count(key):
    with LOCK:
        STATE["requests"][key] = STATE["requests"].get(key, 0) + 1
        return STATE["requests"][key]


def parse_range(header, size):
    """(start, end) inclusive for `bytes=a-b`, `bytes=a-` or `bytes=-n`; None without a Range."""
    match = re.fullmatch(r"bytes=(\d*)-(\d*)", (header or "").strip())
    if not match or (not match.group(1) and not match.group(2)):
        return None
    if not match.group(1):
        return max(0, size - int(match.group(2))), size - 1
    start = int(match.group(1))
    end = int(match.group(2)) if match.group(2) else size - 1
    return start, min(end, size - 1)


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def handle(self):
        # A player that has read what it needs closes the connection mid-body, as AVFoundation
        # cancels a request to the end once it has enough; that is not an error here.
        try:
            super().handle()
        except (BrokenPipeError, ConnectionResetError):
            pass

    def answer(self, status, body=b"", headers=(), length=None):
        self.send_response(status)
        for name, value in headers:
            self.send_header(name, value)
        self.send_header("Content-Length", str(len(body) if length is None else length))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        url = urlparse(self.path)
        query = {k: v[0] for k, v in parse_qs(url.query).items()}
        if url.path == "/state":
            with LOCK:
                if "reset" in query:
                    STATE["requests"].clear()
                body = json.dumps(STATE).encode()
            return self.answer(200, body, [("Content-Type", "application/json")])
        match = re.fullmatch(r"/media/([a-z-]+)\.mp4", url.path)
        if not match or match.group(1) not in MODES:
            return self.answer(404, b"no such mode", [("Content-Type", "text/plain")])
        mode = match.group(1)
        count(mode + (":" + query["t"] if "t" in query else ""))
        if mode == "parallel":
            with LOCK:
                busy = IN_FLIGHT["parallel"] > 0
                if not busy:
                    IN_FLIGHT["parallel"] += 1
            if busy:
                return self.answer(429, b"error code: 1015", [("Retry-After", "5"), ("Content-Type", "text/plain")])
            try:
                time.sleep(0.3)
                return self.media(mode, query)
            finally:
                with LOCK:
                    IN_FLIGHT["parallel"] -= 1
        return self.media(mode, query)

    def media(self, mode, query):
        now = time.time()
        if mode == "referer" and not (self.headers.get("Referer") or "").startswith(query.get("need", "\0")):
            return self.answer(404, b"Hotlinking is not allowed.", [("Content-Type", "text/plain")])
        if mode == "origin-required" and not self.headers.get("Origin"):
            return self.answer(403, b"no origin", [("Content-Type", "text/plain")])
        if mode == "token":
            used = STATE["requests"].get("token:" + query.get("t", ""), 0)
            if used > int(query.get("uses", "1")):
                return self.answer(404, b"The token is used up.", [("Content-Type", "text/plain")])
        if mode == "expires" and now > float(query.get("exp", "0")):
            return self.answer(410, b"expired", [("Content-Type", "text/plain")])
        if mode == "redirect":
            ttl = query.get("ttl", "2")
            host = self.headers.get("Host") or "127.0.0.1"
            location = f"http://{host}/media/signed.mp4?sig={int(now)}&ttl={ttl}"
            return self.answer(302, b"", [("Location", location)])
        if mode == "signed" and now - float(query.get("sig", "0")) > float(query.get("ttl", "2")):
            return self.answer(403, b"signature expired", [("Content-Type", "text/plain")])

        size = SIZE + (int(now * 1000) % 7919 if mode == "changing" else 0)
        body = BODY if size == SIZE else bytes(i % 251 for i in range(size))
        common = [("Content-Type", "video/mp4"), ("ETag", f'"{size}"')]
        asked = parse_range(self.headers.get("Range"), size)
        accepts_gzip = "gzip" in (self.headers.get("Accept-Encoding") or "")

        if mode == "gzip" and accepts_gzip:
            packed = gzip.compress(body, compresslevel=1)
            return self.answer(200, packed, common + [("Content-Encoding", "gzip")])
        if asked is None or mode in ("ignore-range", "accept-ranges-none"):
            ranges = "none" if mode == "accept-ranges-none" else "bytes"
            return self.answer(200, body, common + [("Accept-Ranges", ranges)])
        start, end = asked
        if start >= size:
            return self.answer(416, b"", common + [("Content-Range", f"bytes */{size}")])
        if mode == "wrong-start":
            start = 0
        if mode == "cap":
            end = min(end, start + CAP - 1)
        part = body[start : end + 1]
        total = "*" if mode == "star-total" else str(size)
        headers = common + [("Accept-Ranges", "bytes")]
        if mode != "no-content-range":
            headers.append(("Content-Range", f"bytes {start}-{end}/{total}"))
        if mode == "drop":
            self.answer(206, part[: len(part) // 2], headers, length=len(part))
            self.close_connection = True
            return
        if mode == "slow":
            self.send_response(206)
            for name, value in headers:
                self.send_header(name, value)
            self.send_header("Content-Length", str(len(part)))
            self.end_headers()
            for offset in range(0, len(part), 1024):
                self.wfile.write(part[offset : offset + 1024])
                self.wfile.flush()
                time.sleep(0.5)
            return
        return self.answer(206, part, headers)


def serve(port=0):
    """Starts the server on 127.0.0.1 in a thread; returns it (its port is server.server_port)."""
    server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    server.daemon_threads = True
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--port", type=int, default=8476)
    args = parser.parse_args()
    server = ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
    print(f"http://127.0.0.1:{args.port}/media/<mode>.mp4")
    for name, what in MODES.items():
        print(f"  {name:20} {what}")
    server.serve_forever()
