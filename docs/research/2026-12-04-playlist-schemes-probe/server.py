"""Throwaway measuring probe for docs/bugs/2026-12-04-playlist-file-addresses.md. Not part of
the app. Serves playlists whose nested addresses use file:, data:, localhost, a LAN address and
http from https, and logs every request with its Host, Referer and Cookie (GET /log, /reset).

Needs ./assets beside it: the test server's HLS copy (build/test-pages/hls/*), assets/enc (an
AES-128 copy made with ffmpeg -hls_key_info_file: enc.m3u8, e000.ts, key.bin), assets/fmp4 (an
fMP4 copy: init.mp4, f000.m4s) and assets/sub.vtt.
Run: /usr/bin/python3 -I server.py <the Mac's LAN address>, then ./runner <case> ... (Runner.swift).
"""
import base64, http.server, json, os, ssl, subprocess, sys, threading, urllib.parse

HERE = os.path.dirname(os.path.abspath(__file__))
E = os.path.join(HERE, "assets")
LAN = sys.argv[1] if len(sys.argv) > 1 else "127.0.0.2"
H, L, N, S = "http://127.0.0.1:8411", "http://localhost:8412", f"http://{LAN}:8412", "https://127.0.0.1:8413"
LOG = []

def b64(path):
    with open(path, "rb") as f:
        return base64.b64encode(f.read()).decode()

def media(segs, head="", version=3, dur="8.333333"):
    lines = ["#EXTM3U", f"#EXT-X-VERSION:{version}", "#EXT-X-TARGETDURATION:9", "#EXT-X-PLAYLIST-TYPE:VOD"]
    if head:
        lines.append(head)
    for s in segs:
        lines += [f"#EXTINF:{dur},", s]
    return "\n".join(lines + ["#EXT-X-ENDLIST", ""])

def segs(base, via, n=4):
    return [f"{base}/a/seg{i:03d}.ts?via={via}" for i in range(n)]

INF = '#EXT-X-STREAM-INF:BANDWIDTH=218982,RESOLUTION=1280x720,CODECS="avc1.64001f,mp4a.40.2"'

def master(variant, subs=None):
    lines = ["#EXTM3U", "#EXT-X-VERSION:3"]
    inf = INF
    if subs:
        lines.append(
            f'#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",NAME="English",LANGUAGE="en",DEFAULT=YES,AUTOSELECT=YES,URI="{subs}"'
        )
        inf += ',SUBTITLES="s"'
    return "\n".join(lines + [inf, variant, ""])

def subpl(via, base=H):
    return "\n".join(["#EXTM3U", "#EXT-X-TARGETDURATION:30", "#EXT-X-PLAYLIST-TYPE:VOD", "#EXTINF:30,",
                      f"{base}/a/sub.vtt?via={via}", "#EXT-X-ENDLIST", ""])

def enc(key_uri, via):
    return media([f"{H}/a/enc/e000.ts?via={via}"],
                 head=f'#EXT-X-KEY:METHOD=AES-128,URI="{key_uri}",IV=0x00000000000000000000000000000000',
                 dur="8.066667")

def fmp4(map_uri, via):
    return media([f"{H}/a/fmp4/f000.m4s?via={via}"], head=f'#EXT-X-MAP:URI="{map_uri}"', version=7, dur="8.066667")

# Files on disk that a file: address points at; each lists http addresses that say they were read.
FILES = {
    "v-file.m3u8": media(segs(H, "variantfile")),
    "s-file.m3u8": subpl("subfile"),
}
for name, text in FILES.items():
    with open(os.path.join(E, name), "w") as f:
        f.write(text)

ZERO_KEY = base64.b64encode(bytes(16)).decode()
CASES = {
    # Controls: everything over http on the page's host.
    "plain": media(segs(H, "plain")),
    "master-http": master(f"{H}/c/plain.m3u8"),
    "key-http": enc(f"{H}/a/enc/key.bin?via=keyhttp", "keyhttp"),
    "key-badkey": enc(f"data:application/octet-stream;base64,{ZERO_KEY}", "keybad"),
    "map-http": fmp4(f"{H}/a/fmp4/init.mp4?via=maphttp", "maphttp"),
    "sub-http": master(f"{H}/c/plain.m3u8", subs=f"{H}/c/s-http.m3u8"),
    "s-http": subpl("subhttp"),
    # Segments.
    "seg-file": media([f"file://{E}/seg{i:03d}.ts" for i in range(4)]),
    "seg-data": media([f"data:video/mp2t;base64,{b64(os.path.join(E, 'seg000.ts'))}"]),
    "seg-local": media(segs(L, "seglocal")),
    "seg-lan": media(segs(N, "seglan")),
    "seg-http": media(segs(H, "httpfromhttps")),  # opened from the https port
    # Variant playlists.
    "variant-file": master(f"file://{E}/v-file.m3u8"),
    "variant-data": master("data:application/vnd.apple.mpegurl;base64,"
                           + base64.b64encode(media(segs(H, "variantdata")).encode()).decode()),
    "variant-local": master(f"{L}/c/v-local.m3u8"),
    "v-local": media(segs(H, "variantlocal")),
    "variant-http": master(f"{H}/c/v-http.m3u8"),  # opened from the https port
    "v-http": media(segs(H, "variantfromhttps")),
    # Keys.
    "key-file": enc(f"file://{E}/enc/key.bin", "keyfile"),
    "key-data": enc(f"data:application/octet-stream;base64,{b64(os.path.join(E, 'enc', 'key.bin'))}", "keydata"),
    "key-local": enc(f"{L}/a/enc/key.bin?via=keylocal", "keylocal"),
    # Subtitles.
    "sub-file": master(f"{H}/c/plain.m3u8", subs=f"file://{E}/s-file.m3u8"),
    "sub-data": master(f"{H}/c/plain.m3u8", subs="data:application/vnd.apple.mpegurl;base64,"
                       + base64.b64encode(subpl("subdata").encode()).decode()),
    "sub-local": master(f"{H}/c/plain.m3u8", subs=f"{L}/c/s-local.m3u8"),
    "s-local": subpl("sublocal"),
    # Initialization sections.
    "map-file": fmp4(f"file://{E}/fmp4/init.mp4", "mapfile"),
    "map-data": fmp4(f"data:video/mp4;base64,{b64(os.path.join(E, 'fmp4', 'init.mp4'))}", "mapdata"),
    "map-local": fmp4(f"{L}/a/fmp4/init.mp4?via=maplocal", "maplocal"),
    # Redirects from an http segment address.
    "redirect-file": media([f"{H}/redir?to=" + urllib.parse.quote(f"file://{E}/seg{i:03d}.ts", safe="") for i in range(4)]),
    "redirect-data": media([f"{H}/redir?to=" + urllib.parse.quote(f"data:video/mp2t;base64,{b64(os.path.join(E, 'seg000.ts'))}", safe="")]),
}

class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_GET(self):
        url = urllib.parse.urlparse(self.path)
        if url.path == "/log":
            return self.reply(200, json.dumps(LOG).encode(), "application/json")
        if url.path == "/reset":
            LOG.clear()
            return self.reply(204, b"", "text/plain")
        LOG.append({
            "port": self.server.server_address[1], "host": self.headers.get("Host", ""), "path": self.path[:120],
            "referer": self.headers.get("Referer", ""), "cookie": self.headers.get("Cookie", ""),
            "agent": self.headers.get("User-Agent", "")[:40], "range": self.headers.get("Range", ""),
        })
        if url.path == "/redir":
            to = urllib.parse.parse_qs(url.query)["to"][0]
            return self.reply(302, b"", "text/plain", [("Location", to)])
        if url.path.startswith("/m/"):
            name = url.path[3:].removesuffix(".mp4")
            if name in CASES:
                return self.reply(200, CASES[name].encode(), "application/vnd.apple.mpegurl")
        if url.path.startswith("/c/"):
            name = url.path[3:].removesuffix(".m3u8")
            if name in CASES:
                return self.reply(200, CASES[name].encode(), "application/vnd.apple.mpegurl")
        if url.path.startswith("/a/"):
            path = os.path.normpath(os.path.join(E, url.path[3:]))
            if path.startswith(E) and os.path.isfile(path):
                with open(path, "rb") as f:
                    data = f.read()
                kind = {"ts": "video/mp2t", "m4s": "video/iso.segment", "mp4": "video/mp4", "vtt": "text/vtt",
                        "bin": "application/octet-stream", "m3u8": "application/vnd.apple.mpegurl"}
                return self.reply(200, data, kind.get(path.rsplit(".", 1)[-1], "application/octet-stream"))
        return self.reply(404, b"no", "text/plain")

    def reply(self, status, body, kind, headers=()):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        for k, v in headers:
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

def serve(host, port, tls=False):
    server = http.server.ThreadingHTTPServer((host, port), Handler)
    if tls:
        cert, key = os.path.join(HERE, "cert.pem"), os.path.join(HERE, "key.pem")
        if not os.path.exists(cert):
            subprocess.run(["/usr/bin/openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "30",
                            "-subj", "/CN=127.0.0.1", "-keyout", key, "-out", cert], check=True, capture_output=True)
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(cert, key)
        server.socket = context.wrap_socket(server.socket, server_side=True)
    threading.Thread(target=server.serve_forever, daemon=True).start()

serve("127.0.0.1", 8411)
serve("0.0.0.0", 8412)
serve("127.0.0.1", 8413, tls=True)
print("ready", flush=True)
threading.Event().wait()
