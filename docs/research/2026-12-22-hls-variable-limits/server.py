"""A playlist server on the loopback interface for main.swift: /<case>/<n>/master.m3u8 is a master
playlist with EXT-X-DEFINE variables, and every other request is a variant's, printed as its
case and what its address became. For docs/research/2026-12-22-hls-variable-limits.md."""

import re
import socketserver
import sys

HEAD = "#EXTM3U\n#EXT-X-VERSION:8\n"
VARIANT = "#EXT-X-STREAM-INF:BANDWIDTH=1000000,CODECS=\"avc1.4d401f\"\n{}\n"


def define(name, value):
    return f'#EXT-X-DEFINE:NAME="{name}",VALUE="{value}"\n'


def master(case, n):
    if case == "earlier":  # a value that names a variable defined before it
        return HEAD + define("a", "A") + define("b", "b{$a}b") + VARIANT.format("v-{$b}.m3u8")
    if case == "later":  # and one defined after it
        return HEAD + define("b", "b{$a}b") + define("a", "A") + VARIANT.format("v-{$b}.m3u8")
    if case == "count":  # n variables, the address uses the last
        return HEAD + "".join(define(f"v{i}", f"x{i}") for i in range(n)) + VARIANT.format(f"v-{{$v{n - 1}}}.m3u8")
    if case == "uses":  # one variable used n times in an address
        return HEAD + define("a", "A") + VARIANT.format("v-" + "{$a}" * n + ".m3u8")
    if case == "length":  # a value of n characters
        return HEAD + define("a", "A" * n) + VARIANT.format("v-{$a}.m3u8")
    if case == "plain":  # an address of n characters with no variable
        return HEAD + VARIANT.format("v-" + "A" * n + ".m3u8")
    raise ValueError(case)


class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        line = self.rfile.readline(1 << 26).decode("latin1").split(" ")
        while self.rfile.readline(1 << 26) not in (b"\r\n", b"\n", b""):
            pass
        path = line[1] if len(line) > 1 else ""
        found = re.fullmatch(r"/(\w+)/(\d+)/master\.m3u8", path)
        body = b""
        if found:
            body = master(found[1], int(found[2])).encode()
        else:
            where, _, name = path.rpartition("/")
            shown = name if len(name) < 40 else f"{len(name)} characters"
            print(where.strip("/").replace("/", " "), "asked for", shown, flush=True)
        status = "200 OK" if found else "404 Not Found"
        self.wfile.write(
            f"HTTP/1.1 {status}\r\nContent-Type: application/vnd.apple.mpegurl\r\n"
            f"Content-Length: {len(body)}\r\nConnection: close\r\n\r\n".encode() + body)


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


Server(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
