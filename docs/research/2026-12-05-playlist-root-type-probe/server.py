#!/usr/bin/env python3
"""Probe server: the film site's stream shape. python3 server.py <assets> <port>
/hls/film.mp4/<ext>/master.<ext>[?...]  master with two AUDIO renditions and one video variant;
<ext> in txt, m3u8, none (no extension), php (name.php?x=y), mp4 (name.mp4); a path segment
'noaudio' before master drops the AUDIO groups. Media playlists list absolute segment addresses
on http://localhost:<port>/seg/<name>.jpg, TS bytes served as image/jpeg. Logs every request."""
import os
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse

ASSETS = sys.argv[1]
PORT = int(sys.argv[2])
HLS = "application/vnd.apple.mpegurl"


def child(ext, name):
    return {"none": name, "php": f"{name}.php?x=y", "m3u8": f"{name}.m3u8"}.get(ext, f"{name}.{ext}")


def media(source, prefix):
    out = []
    for line in open(os.path.join(ASSETS, source)).read().splitlines():
        if line.endswith(".ts"):
            n = line.rsplit("_", 1)[1][:-3]
            line = f"http://localhost:{PORT}/seg/{prefix}_{n}.jpg"
        out.append(line)
    return "\n".join(out) + "\n"


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        u = urlparse(self.path)
        parts = u.path.split("/")
        sys.stderr.write(f"REQ {self.path} range={self.headers.get('Range')} agent={self.headers.get('User-Agent','')[:30]}\n")
        if u.path.startswith("/seg/"):
            name = parts[-1][:-4]
            kind, n = name.rsplit("_", 1)
            path = os.path.join(ASSETS, ("aud_" if kind == "imageaud1" or kind == "imageaud2" else "video_") + n + ".ts")
            return self.send(open(path, "rb").read(), "image/jpeg")
        if len(parts) >= 5 and parts[1] == "hls":
            ext = parts[3]
            audio = "noaudio" not in parts
            last = parts[-1]
            if last.startswith("master"):
                groups = ',AUDIO="group_closedual"' if audio else ""
                text = "#EXTM3U\n#EXT-X-VERSION:3\n"
                if audio:
                    text += (
                        f'#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="group_closedual",NAME="Turkish",DEFAULT=YES,URI="{child(ext, "sublist_aud1")}"\n'
                        f'#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="group_closedual",NAME="Original Audio",DEFAULT=NO,URI="{child(ext, "sublist_aud2")}"\n'
                    )
                codecs = "avc1.64001f,mp4a.40.2" if audio else "avc1.64001f"
                text += f'#EXT-X-STREAM-INF:BANDWIDTH=2508512,RESOLUTION=1280x720,CODECS="{codecs}"{groups}\n{child(ext, "sublist_2")}\n'
                return self.send(text.encode(), HLS)
            if last.startswith("sublist_aud1"):
                return self.send(media("audio.m3u8", "imageaud1").encode(), HLS)
            if last.startswith("sublist_aud2"):
                return self.send(media("audio.m3u8", "imageaud2").encode(), HLS)
            if last.startswith("sublist_2"):
                return self.send(media("video.m3u8", "image2").encode(), HLS)
        self.send_response(404)
        self.end_headers()

    def send(self, data, kind):
        r = self.headers.get("Range")
        status, start, end = 200, 0, len(data) - 1
        if r and r.startswith("bytes="):
            a, b = r[6:].split("-")
            start = int(a)
            end = min(int(b), len(data) - 1) if b else len(data) - 1
            status = 206
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(end - start + 1))
        self.send_header("Accept-Ranges", "bytes")
        if status == 206:
            self.send_header("Content-Range", f"bytes {start}-{end}/{len(data)}")
        self.end_headers()
        self.wfile.write(data[start:end + 1])

    def log_message(self, *a):
        pass


ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
