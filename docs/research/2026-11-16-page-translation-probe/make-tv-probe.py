"""Prints a `-WBPageProbe` expression that runs the Bergamot probe on the
Apple TV with no server on the Mac.

Opened on https://example.com/?pair=entr (or tren) in a private tab, the
expression times a JS loop and a wasm loop (the JIT check) and returns that
at once. It then downloads the glue from Firefox for iOS on GitHub and the
wasm and models from Mozilla's CDN (the same files and hashes as fetch.sh),
runs bergamot-worker.js in a blob worker and, when done, opens
https://example.org/#r=<result>. The result is only in the fragment, which
is never sent to a server; on that page the expression returns it, and the
app logs it ("Probe on example.org: ...").

Usage: python3 -I make-tv-probe.py > expr.txt
"""
import json
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
CDN = "https://firefox-settings-attachments.cdn.mozilla.net/main-workspace/"
FILES = {  # path the worker asks for -> CDN location (fetch.sh has the hashes)
    "/b/bergamot-translator.wasm": "translations-wasm/05082c31-aee8-4249-9e01-c1865afd7520.wasm",
    "/b/model.entr.intgemm.alphas.bin": "translations-models/f48948a5-06b1-465b-a0dc-ea1a1a52323d.bin",
    "/b/lex.50.50.entr.s2t.bin": "translations-models/ed96fb89-d560-415b-9391-e5dc8edd13fa.bin",
    "/b/vocab.entr.spm": "translations-models/462a6fc1-0f2d-4b61-ae3f-147bd9f9d588.spm",
    "/b/model.tren.intgemm.alphas.bin": "translations-models/553d0a23-6940-49f5-8b2e-155b08897db7.bin",
    "/b/lex.50.50.tren.s2t.bin": "translations-models/0c8e7a90-9172-4987-aab2-ed027e0ff3aa.bin",
    "/b/vocab.tren.spm": "translations-models/b99302c1-af69-4781-930f-d8dec82b8ec9.spm",
}
GLUE = ("https://raw.githubusercontent.com/mozilla-mobile/firefox-ios/"
        "82c13be184d12fb1447a74a58f78c19ecc4151ea/firefox-ios/Client/Assets/"
        "CC_Script/bergamot-translator.js")

texts = open(os.path.join(HERE, "texts.js")).read()
worker = open(os.path.join(HERE, "bergamot-worker.js")).read()
worker = re.sub(r'importScripts\([^)]*\);', "", worker)
cdn_map = {k: CDN + v for k, v in FILES.items()}
prelude = ("const CDN_MAP = %s; const realFetch = self.fetch.bind(self);"
           " self.fetch = (u, ...a) => realFetch(CDN_MAP[u] || u, ...a);\n" % json.dumps(cdn_map))

index = open(os.path.join(HERE, "index.html")).read()
jit = index[index.index("function jitCheck()"):index.index('if (q.get("jit")')]

expr = """(function () {
%(jit)s
  if (location.hash.indexOf("#r=") === 0) return decodeURIComponent(location.hash.slice(3));
  var j = jitCheck();
  if (location.host !== "example.com" || location.protocol !== "https:") return JSON.stringify({ jit: j, protocol: location.protocol });
  var pair = new URLSearchParams(location.search).get("pair") || "entr";
  var done = function (r) { location.href = "https://example.org/#r=" + encodeURIComponent(JSON.stringify(r)); };
  fetch(%(glue)s).then(function (x) { return x.text(); }).then(function (glue) {
    var src = %(texts)s + "\\n" + glue + "\\n" + %(prelude)s + %(worker)s;
    var w = new Worker(URL.createObjectURL(new Blob([src], { type: "text/javascript" })));
    w.onerror = function (e) { done({ jit: j, error: "worker: " + e.message }); };
    w.onmessage = function (m) {
      // Numbers only: the diagnostics log shortens long values.
      if (m.data.result) {
        var r = m.data.result, keep = { pair: pair, ok: r.ok, error: r.error, js: j.jsNsPerIter, wasm: j.wasmNsPerIter };
        ["fetchMs", "wasmInitMs", "modelLoadMs", "firstSentenceMs", "secondSentenceMs", "htmlMs",
          "articleMs", "articleWords", "wordsPerSecond", "articleBatchMs"].forEach(function (k) {
          if (typeof r[k] === "number") keep[k] = Math.round(r[k]);
        });
        // The page's timer intervals while the worker ran (20 ms asked for):
        // what the engine's busy core does to the page on the TV.
        frames.sort(function (x, y) { return x - y; });
        keep.frames = frames.length;
        keep.frameP50 = Math.round(frames[Math.floor(frames.length / 2)] || 0);
        keep.frameP95 = Math.round(frames[Math.floor(frames.length * 0.95)] || 0);
        keep.framesOver50 = frames.filter(function (x) { return x > 50; }).length;
        sampling = false;
        done(keep);
      }
    };
    // rAF did not run in the simulator here, so a 20 ms timer: its interval
    // shows how long the page's main thread was kept from running.
    var frames = [], sampling = true, last = performance.now();
    var timer = setInterval(function () {
      var t = performance.now(); frames.push(t - last); last = t;
      if (!sampling) clearInterval(timer);
    }, 20);
    w.postMessage({ pair: pair, pause: 0 });
  }).catch(function (e) { done({ jit: j, error: String(e) }); });
  return JSON.stringify({ jit: j, started: pair });
})()""" % {"jit": jit, "glue": json.dumps(GLUE), "texts": json.dumps(texts),
            "prelude": json.dumps(prelude), "worker": json.dumps(worker)}
print(expr)
