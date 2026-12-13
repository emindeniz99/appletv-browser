#!/usr/bin/env python3
"""A small HLS server that fails in the ways docs/research/2026-12-13-player-error-recovery.md
asks about, for probe.swift (AVPlayer on macOS) to play.

The media is a VOD stream of 2 s MPEG-TS segments made by make_media.sh: `index.m3u8` and
`seg<N>.ts` in the directory given with --media. Every mode is a path prefix:

  /ok/index.m3u8            the stream as it is
  /dead/index.m3u8          segment 5 (10-12 s) answers 404, always
  /gap/index.m3u8           the same, with #EXT-X-GAP before segment 5 in the playlist
  /redundant/master.m3u8    two variants of the same bandwidth; the first one's segments
                            answer 404 from segment 3 on, the second one's play
  /pathway/master.m3u8      the same two variants with PATHWAY-ID "A" and "B" and no
                            EXT-X-CONTENT-STEERING tag (what the browser's rewrite leaves)
  /outage/index.m3u8        every segment request drops the connection from 8 s to 8 + --outage s
                            (15 by default) after
                            the first segment request, then segments answer again
  /expire/index.m3u8        segment addresses carry a token that answers 403 once 12 s have
                            passed since the playlist was fetched (a signed address that expired)
  /gap8/index.m3u8          /gap with EXT-X-VERSION 8, in case the version decides

/outage and /expire pace their segments, so the player keeps fetching while it plays.
  /live/index.m3u8          a live playlist: a sliding window of 4 segments, one new every 2 s

Run it on the loopback address only. It names no address in its log, only the path.
"""

import argparse
import http.server
import os
import socketserver
import threading
import time
import urllib.parse

SEGMENT = 2.0
OUTAGE = 15.0  # seconds /outage refuses segments; --outage sets it
STATE = {"first_segment": {}, "playlist": {}}
LOCK = threading.Lock()


def media_playlist(count, prefix, gap_at=None, token=None, live_start=None, version=3):
    lines = ["#EXTM3U", f"#EXT-X-VERSION:{version}", "#EXT-X-TARGETDURATION:2"]
    if live_start is None:
        lines += ["#EXT-X-PLAYLIST-TYPE:VOD", "#EXT-X-MEDIA-SEQUENCE:0"]
        indices = range(count)
    else:
        # A window of four segments that moves on one segment every 2 s, looping the media.
        newest = int((time.time() - live_start) / SEGMENT) + 3
        first = max(0, newest - 3)
        lines += [f"#EXT-X-MEDIA-SEQUENCE:{first}"]
        indices = range(first, newest + 1)
    for n in indices:
        if gap_at is not None and n == gap_at:
            lines.append("#EXT-X-GAP")
        lines.append(f"#EXTINF:{SEGMENT:.3f},")
        name = f"seg{n % count}.ts"
        lines.append(f"{prefix}{name}" + (f"?t={token}" if token else ""))
    if live_start is None:
        lines.append("#EXT-X-ENDLIST")
    return "\n".join(lines) + "\n"


def master_playlist(pathways):
    lines = ["#EXTM3U", "#EXT-X-VERSION:3"]
    for name in ("a", "b"):
        attrs = 'BANDWIDTH=800000,RESOLUTION=320x180,CODECS="avc1.42c015,mp4a.40.2"'
        if pathways:
            attrs += f',PATHWAY-ID="{name.upper()}"'
        lines += [f"#EXT-X-STREAM-INF:{attrs}", f"{name}/index.m3u8"]
    return "\n".join(lines) + "\n"


class Handler(http.server.BaseHTTPRequestHandler):
    media = ""
    count = 0
    live_start = time.time()

    def log_message(self, fmt, *args):
        print(f"{time.strftime('%H:%M:%S')} {self.command} {urllib.parse.urlsplit(self.path).path} {args[1] if len(args) > 1 else ''}", flush=True)

    def send_body(self, status, body, kind):
        data = body.encode() if isinstance(body, str) else body
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def segment(self, name):
        path = os.path.join(self.media, name)
        if not os.path.isfile(path):
            return self.send_body(404, "no such segment", "text/plain")
        with open(path, "rb") as f:
            self.send_body(200, f.read(), "video/mp2t")

    def do_GET(self):
        url = urllib.parse.urlsplit(self.path)
        parts = url.path.strip("/").split("/")
        query = urllib.parse.parse_qs(url.query)
        mode, rest = parts[0], parts[1:]
        playlist_type = "application/vnd.apple.mpegurl"
        name = rest[-1] if rest else ""
        if mode in ("redundant", "pathway") and name == "master.m3u8":
            return self.send_body(200, master_playlist(mode == "pathway"), playlist_type)
        if name == "index.m3u8":
            with LOCK:
                STATE["playlist"][mode] = time.time()
            if mode in ("gap", "gap8"):
                version = 8 if mode == "gap8" else 3
                return self.send_body(200, media_playlist(self.count, "", gap_at=5, version=version), playlist_type)
            if mode == "expire":
                return self.send_body(200, media_playlist(self.count, "", token=str(int(time.time()))), playlist_type)
            if mode == "live":
                return self.send_body(200, media_playlist(self.count, "", live_start=self.live_start), playlist_type)
            return self.send_body(200, media_playlist(self.count, ""), playlist_type)
        if not name.startswith("seg"):
            return self.send_body(404, "not found", "text/plain")
        index = int(name[3:].split(".")[0])
        if mode in ("dead", "gap", "gap8") and index == 5:
            return self.send_body(404, "gone", "text/plain")
        if mode in ("redundant", "pathway") and rest[0] == "a" and index >= 3:
            return self.send_body(404, "gone", "text/plain")
        if mode in ("outage", "expire"):
            # Paced like a network that only just keeps up: segment n is not answered before
            # (n - 4) segments' time after the first one, so AVFoundation holds about 8 s ahead
            # and keeps fetching while it plays. Without this a local server hands over the
            # whole film in a second and no later fault is ever seen.
            with LOCK:
                first = STATE["first_segment"].setdefault(mode, time.time())
            wait = first + (index - 4) * SEGMENT - time.time()
            if wait > 0:
                time.sleep(wait)
        if mode == "outage":
            if 8 <= time.time() - first < 8 + OUTAGE:
                self.close_connection = True
                self.connection.shutdown(2)
                return
        if mode == "expire":
            issued = int(query.get("t", ["0"])[0])
            if time.time() - issued > 12:
                return self.send_body(403, "expired", "text/plain")
        return self.segment(name)


class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--media", required=True)
    parser.add_argument("--port", type=int, default=8491)
    parser.add_argument("--outage", type=float, default=15, help="seconds /outage refuses segments")
    args = parser.parse_args()
    global OUTAGE
    OUTAGE = args.outage
    Handler.media = args.media
    Handler.count = len([n for n in os.listdir(args.media) if n.startswith("seg") and n.endswith(".ts")])
    print(f"serving {Handler.count} segments on 127.0.0.1:{args.port}", flush=True)
    Server(("127.0.0.1", args.port), Handler).serve_forever()


if __name__ == "__main__":
    main()
