#!/usr/bin/python3 -I
"""Serves the page translation probe.

/probe/   this folder (the page, the workers, the texts)
/b/       Bergamot's glue, wasm and models   (<root>/bergamot)
/tjs/     transformers.js's dist folder       (<root>/tjs/transformers/package/dist)
/ort/     ONNX Runtime Web's dist folder      (<root>/tjs/ort/package/dist)
/tjs3/, /ort3/  the same for transformers.js 3.8.1 (<root>/tjs3/...)
/models/  ONNX models by repository name      (<root>/opusmt)
POST /result appends one JSON line to <out>/results.jsonl, with the time.

Usage: /usr/bin/python3 -I serve.py <root> <out> [port] [--isolate] [--lan]
--isolate sends COOP and COEP headers, so the page may use threads.
--lan listens on every interface, for the Apple TV (the default is 127.0.0.1).
"""
import json
import os
import sys
import time
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT, OUT = sys.argv[1], sys.argv[2]
PORT = int(sys.argv[3]) if len(sys.argv) > 3 and sys.argv[3].isdigit() else 8466
ISOLATE = "--isolate" in sys.argv
HOST = "0.0.0.0" if "--lan" in sys.argv else "127.0.0.1"
MOUNTS = {
    "/probe/": HERE,
    "/b/": os.path.join(ROOT, "bergamot"),
    "/tjs/": os.path.join(ROOT, "tjs/transformers/package/dist"),
    "/ort/": os.path.join(ROOT, "tjs/ort/package/dist"),
    "/tjs3/": os.path.join(ROOT, "tjs3/transformers/package/dist"),
    "/ort3/": os.path.join(ROOT, "tjs3/ort/package/dist"),
    "/models/": os.path.join(ROOT, "opusmt"),
}


class Handler(SimpleHTTPRequestHandler):
    extensions_map = {**SimpleHTTPRequestHandler.extensions_map,
                      ".wasm": "application/wasm", ".mjs": "text/javascript",
                      ".js": "text/javascript"}

    def translate_path(self, path):
        path = path.split("?", 1)[0]
        for prefix, folder in MOUNTS.items():
            if path.startswith(prefix):
                rest = os.path.normpath(path[len(prefix):]).lstrip("/")
                if rest.startswith(".."):
                    return "/nonexistent"
                full = os.path.join(folder, rest)
                return os.path.join(full, "index.html") if os.path.isdir(full) else full
        return "/nonexistent"

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        if ISOLATE:
            self.send_header("Cross-Origin-Opener-Policy", "same-origin")
            self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
            self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        super().end_headers()

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        with open(os.path.join(OUT, "results.jsonl"), "a") as f:
            f.write(json.dumps({"t": time.time(), **json.loads(body)}) + "\n")
        self.send_response(204)
        self.end_headers()

    def log_message(self, *args):
        pass


ThreadingHTTPServer((HOST, PORT), Handler).serve_forever()
