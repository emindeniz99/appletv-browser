#!/usr/bin/env python3
"""The pages of docs/research/2027-01-01-fewer-pixels.md.

  python3 server.py <port> <folder of pictures.swift>

/article  a long news article: text, and 60 pictures of 1920 x 1280 drawn 1200 wide, one file each, all
          loaded at once.
/grid     a shop or a photo site: 300 cards, each with a picture 440 wide from a srcset of 480 (1x) and
          960 (2x), loaded as they come near.
/feed     a page of many layers: 150 cards that move (will-change), with shadows, round corners, a
          picture and text, under a blurred bar that stays.
/sharp    lines one pixel of a 4K screen wide, left as a picture and right as a video (stripes.png and
          stripes.mp4, 1920 x 1080, drawn at half that): drawn with fewer pixels they turn grey.
/grow     takes 20 MB more every 0.2 s until its process ends, and nothing once the app has loaded it again;
          ?stop=<MB> stops there.
"""
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

PICTURES = Path(sys.argv[2])
COUNT = len(list(PICTURES.glob("*-1920.jpg")))
WORDS = ("the page is drawn with two pixels for each point and the process that holds it has to keep every tile "
         "near the screen while the viewer goes on reading about the harbour and the people who work there ").split()


def text(seed, words):
    return " ".join(WORDS[(seed * 7 + i * (1 + seed % 5)) % len(WORDS)] for i in range(words)).capitalize() + "."


def page(title, style, body):
    return f"""<!doctype html><meta charset=utf-8><meta name=viewport content="width=device-width"><title>{title}</title>
<style>body {{ font: 30px/1.5 -apple-system, sans-serif; margin: 0; background: #fff; color: #222 }} {style}</style>{body}"""


def article(query):
    parts = []
    for n in range(60):
        parts += [f"<h2>{text(n, 7)}</h2>", f"<p>{text(n, 90)}</p>",
                  f'<figure><img src="/p/{n % COUNT}-1920.jpg?{n}" width=1200 height=800><figcaption>{text(n + 3, 12)}</figcaption></figure>',
                  f"<p>{text(n + 1, 60)}</p>"]
    return page("Article", "main { width: 1200px; margin: 0 auto } figure { margin: 30px 0 }", f"<main>{''.join(parts)}</main>")


def grid(query):
    cards = "".join(
        f'<article><img loading=lazy width=440 height=293 src="/p/{n % COUNT}-480.jpg?{n}" '
        f'srcset="/p/{n % COUNT}-480.jpg?{n} 1x, /p/{n % COUNT}-960.jpg?{n} 2x"><h3>{text(n, 4)}</h3><p>{text(n, 12)}</p></article>'
        for n in range(300))
    return page("Grid", "main { display: grid; grid-template-columns: repeat(4, 440px); gap: 24px; margin: 40px } p { font-size: 22px }",
                f"<main>{cards}</main>")


def feed(query):
    cards = "".join(
        f'<article><img loading=lazy width=300 height=200 src="/p/{n % COUNT}-960.jpg?{n}"><div><h3>{text(n, 6)}</h3><p>{text(n, 40)}</p></div></article>'
        for n in range(150))
    style = ("nav { position: sticky; top: 0; height: 100px; background: #fff8; backdrop-filter: blur(20px); z-index: 2 } "
             "article { display: flex; gap: 24px; margin: 30px auto; padding: 24px; width: 1300px; border-radius: 24px; background: #f4f4f8; "
             "box-shadow: 0 8px 30px #0004; will-change: transform; animation: in 3s infinite alternate } @keyframes in { to { transform: translateY(6px) } }")
    return page("Feed", style, f"<nav></nav>{cards}")


def grow(query):
    stop = int(query.get("stop", ["100000"])[0])
    return page("Grow", "", f"""<h1 id=h></h1><p>{text(1, 300)}</p><script>
      var kept = [], n = 0, noise = new Uint32Array(5 * 262144);
      for (var i = 0; i < noise.length; i++) noise[i] = Math.random() * 4e9; var t = setInterval(function () {{
        if (n >= {stop} || performance.getEntriesByType('navigation')[0].type !== 'navigate') {{ clearInterval(t); document.title = 'Drawn at ' + devicePixelRatio; return; }}
        var a = new Uint32Array(5 * 1048576); for (var i = 0; i < 4; i++) a.set(noise, i * noise.length);
        kept.push(a); n += 20; h.textContent = n + ' MB at ' + devicePixelRatio; }}, 200);</script>""")


def sharp(query):
    return page("Sharp", "img, video { position: absolute; top: 200px; width: 960px; height: 540px } img { left: 0 } video { left: 960px }", f"""
      <h1>{text(2, 9)}</h1><img src="/p/stripes.png"><video src="/p/stripes.mp4" autoplay muted loop playsinline></video>
      <p style="position:absolute;top:760px">{text(3, 40)}</p>""")


PAGES = {"/sharp": sharp, "/article": article, "/grid": grid, "/feed": feed, "/grow": grow}


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        address = urlsplit(self.path)
        if address.path.startswith("/p/") and "/" not in address.path[3:]:
            body, kind = (PICTURES / address.path[3:]).read_bytes(), {"jpg": "image/jpeg", "png": "image/png", "mp4": "video/mp4"}[address.path[-3:]]
        elif address.path in PAGES:
            body, kind = PAGES[address.path](parse_qs(address.query)).encode(), "text/html; charset=utf-8"
        else:
            return self.send_error(404)
        whole, wanted = len(body), self.headers.get("Range", "")
        if wanted.startswith("bytes="):  # WebKit plays a video only from a server that answers these.
            first, _, last = wanted[6:].partition("-")
            first, last = int(first), min(int(last or whole), whole - 1)
            body = body[first:last + 1]
            self.send_response(206)
            self.send_header("Content-Range", f"bytes {first}-{last}/{whole}")
        else:
            self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


class Server(ThreadingHTTPServer):
    def handle_error(self, request, client_address):
        pass  # WebKit drops a picture's connection when the app ends.


Server(("", int(sys.argv[1])), Handler).serve_forever()
