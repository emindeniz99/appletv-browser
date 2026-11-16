# Translating pages on the Apple TV

Research for the roadmap item "Translating pages on the TV", 2026-11-16.
The question: can the app translate a web page on the TV, locally, between
Turkish and English in both directions? And of the ways to translate a page,
which one fits?

## Answer

- **Yes, with Firefox's engine.** Bergamot (the engine behind Firefox
  Translations) runs in the app's web view. In the tvOS simulator it loaded
  a Turkish model in under 0.1 s, translated the first sentence in 0.12 to
  0.15 s and a 525-word article in about 0.5 s, and grew the web content
  process by about 200 MB. Firefox for iOS already ships the same engine in
  a hidden `WKWebView`, so this is a known path, not an experiment.
- **Turkish ↔ English exists in both directions**, in Firefox's release
  channel: about 21 MB per direction, the smallest ("tiny") model tier.
  Quality is usable for reading, clearly below Google and Microsoft (about
  3.5 COMET points lower), and about equal to OPUS-MT's base model.
- **Every other local option is worse on the TV.** OPUS-MT's big models
  through transformers.js took 1.5 to 2.8 GB in the web content process and
  gave nonsense in this setup; NLLB-200 is non-commercial and near 900 MB;
  Chrome's and Edge's built-in Translator API is not in WebKit; Apple's
  Translation framework is unavailable on tvOS. Cloud services translate
  better but send the page's text off the TV.
- **On the Apple TV the web view has no JIT, and that makes it slow.**
  Measured on the owner's Apple TV 4K (2nd generation): a plain loop takes
  18 to 19 ns per iteration in JavaScript and in WebAssembly, against 0.3 to
  1 ns in the simulator, which is the speed of an interpreter. Bergamot then
  translates 12 to 17 words a second: 2.3 to 2.5 s for the first sentence,
  29 to 31 s for the 525-word article. It works, and the page stays usable,
  but a screenful of text takes 10 to 20 s.
- **Recommendation, revised after the TV run: close call, the owner
  decides.** Either Bergamot built as native code in the app (same engine
  and models, no JIT needed, more work; not measured), or a cloud service as
  an opt-in mode. Bergamot in the web view as it is works today, slowly, as
  a fallback. See [Recommendation](#recommendation).

## The options compared

All on the same criteria. "Measured" means in this note's probe; otherwise
the source is cited.

| | Bergamot (Firefox) | OPUS-MT (transformers.js) | NLLB-200 distilled 600M | Argos Translate | Chrome / Edge Translator API | Apple Translation via the iPhone | Cloud (Google, DeepL, Microsoft) |
|---|---|---|---|---|---|---|---|
| Runs on the TV | Yes, in the web view (measured) | Yes in principle; 1.5 to 2.8 GB of memory (measured) | Would need about 900 MB of model files | No browser build (CTranslate2) | No: not in WebKit | No: needs a native iPhone app | No: on the vendor's servers |
| tr→en quality (FLORES, BLEU / COMET) | 33.2 / 86.55 | tc-big: 37.6 BLEU (model card); base: 31.6 / 87.00 | 25.9 / 79.63 | 23.9 / 78.80 | Not published | Not published | Google 42.6 / 90.19, Microsoft 42.8 / 90.07 |
| en→tr quality | 30.2 / 87.51 | tc-big: 31.4 BLEU (model card) | 21.5 / 86.38 | 18.7 / 78.28 | Not published | Not published | Google 27.4 / 90.90, Microsoft 36.8 / 90.89 |
| Files per direction | 21 MB, plus a 5 MB engine | 236 to 531 MB (int8 ONNX), plus a 14 MB engine | About 900 MB for all languages (int8 ONNX) | 121 to 125 MB per direction | Chrome downloads a pack on first use | Apple downloads, on the phone | None |
| Speed | 590 to 970 words/s in the simulator; 12 to 17 on the Apple TV (no JIT) | Not comparable: output was nonsense | Not measured | Not measured | – | – | Network round trip |
| Memory | +190 to 220 MB in a web content process | 1.5 to 2.8 GB peak | Not measured | – | – | On the phone | None |
| Privacy | Nothing leaves the TV after the model download | Same | Same | Same | Local in Chrome / Edge | Page text goes to the phone over the LAN | Page text goes to the vendor |
| Code licence | MPL-2.0 | Apache-2.0 (transformers.js), MIT (ONNX Runtime) | Apache-2.0 / MIT | MIT | Closed (TranslateKit) | Apple's SDK | Commercial service |
| Model licence | MPL-2.0 | CC-BY-4.0 | **CC-BY-NC-4.0** (no commercial use) | Not stated per package | Closed | Apple's | Terms of service |
| Maintenance | Mozilla maintains engine and models (Firefox, Firefox for iOS) | Models from 2022; ONNX ports by third parties | Meta, 2022, not updated | One maintainer | Google / Microsoft | Apple | Vendor |

Quality figures are from Mozilla's evaluation of the release models
(`evaluation/bleu-results.md` and `comet-results.md` in
`mozilla/firefox-translations-models`), on its `flores-test` set; NLLB and
Argos are rows of the same tables, and "base" is its `opusmt` row. The
OPUS-MT tc-big BLEU figures are from Helsinki-NLP's model cards, on
FLORES-101 devtest: a different run on a similar set, so compare loosely.
COMET is the better guide; a gap of 3 to 4 points is large.

## 1. Bergamot: language pairs and models

Read from Firefox's Remote Settings on 2026-11-16
(`https://firefox.settings.services.mozilla.com/v1/buckets/main/collections/translations-models/records`,
742 records).

- **109 directions in the release channel**, all to or from English: 54
  languages into English, 55 out of English. Firefox translates between two
  other languages by going through English (two models).
- **Turkish:** `tr→en` and `en→tr`, version 1.0, both released (no channel
  filter). No newer Turkish model exists, not even in Nightly.

  | Direction | Model | Shortlist | Vocabulary | Total | Published |
  |---|---|---|---|---|---|
  | tr→en | 17.1 MB | 4.7 MB | 0.8 MB | 22.6 MB | 2024-03-05 |
  | en→tr | 17.1 MB | 3.3 MB | 0.8 MB | 21.2 MB | 2024-08-23 |

- **Tiers:** the 17 MB models are the "tiny" tier ("the fastest and the
  smallest models but with lower translation quality", in the models
  repository's README). 63 directions have a 32 MB version 2 model and 4 a
  44 MB one. Turkish has only the tiny tier; a larger Turkish model would be
  a drop-in replacement if Mozilla trains one.
- **Engine:** `bergamot-translator.wasm` v0.6.0, 4.96 MB (record in the
  `translations-wasm` collection, licence field "MPL-2.0").
- **Licences:** the engine is MPL-2.0. The models repository
  (`mozilla/firefox-translations-models`, archived on 2025-12-15, the
  models now live in Mozilla's cloud storage and Remote Settings) is
  MPL-2.0 as a whole, and the records carry no other licence, so the models
  are MPL-2.0 too. The models are data the app passes to the engine; MPL's
  conditions apply to them as files (keep the notice, say where they come
  from).
- **Quality in practice**, from the probe's article (written for it). tr→en:
  "The old lighthouse with the north nose was closed in the spring after
  about a hundred and forty years of service" ("burun" is a cape, not a
  nose). en→tr: "Kuzey pelerinindeki eski deniz feni…" ("cape" became the
  garment). Most sentences read correctly; names of places and less common
  senses go wrong, as expected of the tiny tier. Inline markup survives:
  `<a>`, `<b>` and `<i>` came back around the right words, with one stray
  `<b>` added.

## 2. How Firefox wires it, and what is reusable

Firefox for iOS 146 and later translates pages with this engine, in
WebKit. Read at `mozilla-mobile/firefox-ios` commit `82c13be1`
(2026-11-06):

- **The engine runs in a hidden `WKWebView`** (`TranslationsEngine.swift`),
  separate from the page. It loads `translations://app/TranslationsEngine.html`
  through a `WKURLSchemeHandler` (`TranslationsSchemeHandler.swift`), so the
  engine page, its worker, the wasm and the models share one origin and no
  site's Content Security Policy applies. Routes: `/translator` returns the
  wasm, `/models?from=&to=` the model records, `/models-buffer?recordId=`
  one model file.
- **The worker** (`translations-engine.worker.js`, Gecko's file with a few
  shims) loads `bergamot-translator.js` (the Emscripten glue), builds a
  `TranslationModel` per direction and a `BlockingService`, and translates
  batches with `html: true`, so inline markup keeps its place. It is
  single-threaded (`cpu-threads: 0`) and needs no `SharedArrayBuffer` or
  cross-origin isolation. On WebKit it uses the wasm's own matrix code
  ("Using fallback gemm implementation" in the probe's log); desktop Firefox
  has a faster built-in (`mozIntGemm`) that WebKit lacks.
- **The page side** (`TranslationsEntrypoint.js`, a user script at document
  start) runs Gecko's DOM walker `translations-document.sys.mjs` (6,769
  lines) with shims for Gecko-only APIs (`TranslationsHelpers.mjs`:
  `Node.ownerGlobal`, `flattenedTreeParentNode`, `Cu.isDeadWrapper`, …). The
  walker groups text into blocks, translates what is in the viewport first
  (four `IntersectionObserver`s), follows changes with a
  `MutationObserver`, and also translates attributes such as `title` and
  `placeholder`. Messages go page → app → engine web view and back through
  two script message handlers.
- **Models** come from Remote Settings through Mozilla's Rust client
  (`ASTranslationModelsFetcher.swift`), which checks each attachment's
  SHA-256 against its record and caches it. Firefox for iOS pre-fetches
  English → device language.
- **Page language** is detected with Apple's `NLLanguageRecognizer`
  (`LanguageDetector.swift`), which the tvOS SDK has (tvOS 12 and later).

**What this app could reuse:** the wasm and models as they are; the
Emscripten glue as it is; the worker, the walker and the shims either
unchanged (as Firefox for iOS bundles them with webpack) or as a reference
for a smaller walker of our own. The Swift side is small and better written
fresh against this app's structure.

**What MPL-2.0 would require of this repository** (the repository is MIT;
MPL is file-level copyleft, section 3):

- Each MPL file we ship keeps its MPL header and stays MPL-2.0, and a change
  to it is MPL-2.0 too. Our own files that only load or call it stay MIT
  (MPL 3.3, "Larger Work").
- When the app is distributed, its users must be told where to get the
  source of those files (MPL 3.2): the wasm's upstream (`mozilla/translations`
  at the release's revision), and the JS files' source, which is the files
  themselves. A notice in `THIRD_PARTY_NOTICES.md` and a row in
  `docs/SOURCES.md` cover it, as for autoconsent (MPL-2.0, vendored
  unchanged).
- Nothing else in the app becomes MPL.

## 3. Proof in the simulator

The probe is in
[`2026-11-16-page-translation-probe/`](2026-11-16-page-translation-probe/):
a page (`index.html`), a Bergamot worker (`bergamot-worker.js`, our own
code, with Firefox's model settings), an OPUS-MT worker
(`opusmt-worker.mjs`), the test texts (`texts.js`, about 500 words in each
language, written for it), a server (`serve.py`, which also takes the page's
results by `POST /result`), a runner that samples memory (`run.sh`,
`summarize.py`) and `fetch.sh`, which downloads and checks the third-party
files outside the repository. Nothing third-party is committed.

```bash
probe=docs/research/2026-11-16-page-translation-probe
$probe/fetch.sh <root>                       # Bergamot only; add --opusmt for the rest
/usr/bin/python3 -I $probe/serve.py <root> <out> 8466 &
$probe/run.sh <sim-udid> <out> b-entr-1 'engine=bergamot&pair=entr&pause=2000'
```

**Setup.** App: Debug build of main at `a3d3b4b2`, on the pool simulator
WB-Pool-tv1 (tvOS 27.2), launched afresh for each run with `-WBOpenURL`
(normal tab), so each run has a new web content process. Files came from
the local server, so download time is not a network figure. Memory is
`footprint`'s phys_footprint of the run's `com.apple.WebKit.WebContent`
process, sampled about four times a second, with a 2 s pause (not timed)
after each step. The Mac's load average was 35 to 41 from other agents'
builds and tests. Times are the Mac's CPU.

### Bergamot, three runs per direction

| | en→tr | tr→en |
|---|---|---|
| Engine start (compile + initialise the wasm) | 24 to 60 ms | 18 to 46 ms |
| Model load (copy into wasm memory, build the model) | 58 to 78 ms | 64 to 90 ms |
| First sentence (17 to 21 words, includes the first allocation) | 122 to 132 ms | 119 to 147 ms |
| A later sentence | 49 to 57 ms | 49 to 61 ms |
| Paragraph with inline markup (`html: true`) | 19 ms | 16 to 19 ms |
| Article, 14 paragraphs one at a time (525 / 363 words) | 541 to 550 ms | 459 to 615 ms |
| Words per second (source words) | 955 to 970 | 590 to 791 |
| Same article in one batch | 575 to 594 ms | 619 to 669 ms |
| Web content process before the engine | 70 to 82 MB | 72 to 79 MB |
| After the model is loaded | 141 to 160 MB | 156 to 158 MB |
| Peak | 269 to 284 MB | 284 to 304 MB |
| After the run | 258 to 263 MB | 262 to 283 MB |

Most of the growth comes at the first translation: the engine's wasm
memory grows to 161 MB (its log), of which Marian's 128 MB workspace is the
largest part. In the product the engine has its own hidden web view, so
this memory sits in a second web content process, not in the page's.

### OPUS-MT through transformers.js

One run each, the same page and sampler, single-threaded wasm (the page is
not cross-origin isolated).

| Model (int8 ONNX) | Files | Load | Peak memory | Output |
|---|---|---|---|---|
| `Xenova/opus-mt-tc-big-tr-en` | 298 MB | 2.9 s | 1.53 GB | One word repeated to the length limit |
| `onnx-community/opus-mt-tc-big-tr-en` | 531 MB | 4.3 s | 2.75 GB | Unrelated words |
| `onnx-community/opus-mt-en-trk-ONNX` (base size, `>>tur<<`) | 236 MB | 2.7 s | 1.80 GB | Mixed Turkic languages and symbols |

transformers.js 4.3.2 with ONNX Runtime Web 1.31.0-dev. The en-trk model
gave the same nonsense in Chromium (the desktop app's browser pane), so the
fault is in the exported models or the library, not WebKit; with
transformers.js 3.8.1 the tr-en model had not finished one paragraph after
15 minutes. I did not find the cause. The quality column of the table above
is therefore the model cards', not this probe's. Memory and size do not
depend on the cause, and they rule OPUS-MT's ONNX ports out on a TV: an
Apple TV 4K (2nd generation) has 3 GB of memory in all.

### What the simulator does and does not predict

- **It predicts** that the engine runs in this WebKit (the same build as
  the TV's, 8625.2.8.13.1), that the models load, that markup survives, and
  the memory: wasm memory and the model sizes do not depend on the CPU.
- **It does not predict speed.** The simulator runs on the Mac's CPU. The
  owner's Apple TV 4K (2nd generation) has an A12, slower per core.
  Bergamot here is single-threaded; a guess, not a measurement, is 3 to 5
  times the times above: about 0.3 to 0.7 s for a first sentence and 1.5 to 3 s for
  this article. That is still fast enough, because the walker translates
  what is on screen first.
- **It does not show whether the TV gives the web content process a JIT.**
  The web platform note found the JIT on in the simulator only. Without it,
  wasm runs in WebKit's interpreter, tens of times slower, and translation
  would take minutes. This is the one result that could change the
  recommendation.
- **It does not show tvOS's memory limit** for a web content process. The
  PDF reader note measured 300 to 370 MB peaks on the TV-sized page without
  trouble, but in the simulator.

### The measurement to run on the Apple TV

No app change is needed: the main build on the TV opens the probe page.
With the TV lock held, from a checkout:

```bash
probe=docs/research/2026-11-16-page-translation-probe
$probe/fetch.sh <root>
/usr/bin/python3 -I $probe/serve.py <root> <out> 8466 --lan &
scripts/lock.sh run appletv "translation probe" 900 -- bash -c '
  for run in 1 2 3; do
    for pair in entr tren; do
      xcrun devicectl device process launch --device <apple-tv-udid> --terminate-existing \
        --payload-url "appletvbrowser://open?url=http%3A%2F%2F<mac-lan-ip>%3A8466%2Fprobe%2F%3Fengine%3Dbergamot%26pair%3D$pair%26pause%3D2000%26run%3Dtv-$pair-$run" \
        "$(scripts/bundle-id.sh)" -- -WBTestPrivate YES
      sleep 60
    done
  done'
python3 -I $probe/summarize.py <out> tv-entr-1    # timings; memory needs the trace below
```

For memory, record the same runs with Instruments' Activity Monitor and
read `com.apple.WebKit.WebContent`'s memory:

```bash
xcrun xctrace record --template "Activity Monitor" --device <apple-tv-udid> \
  --time-limit 120s --output tv-translation.trace
```

What decides it: words per second above about 100 means the JIT is on and
the feature is practical; under about 20 means no JIT, and the
recommendation falls to "wait". A private tab leaves nothing behind; the
page writes nothing to storage. Afterwards, close the probe tab only if the
relaunch did not drop it (`--terminate-existing` does).

### First attempt on the Apple TV (2026-11-16): no numbers

Run at 22:27 to 22:36 local time on the owner's Apple TV 4K (2nd
generation, tvOS 27.2.1, 3.16 GB of memory as Instruments reports it), with
the installed main build `a3d3b4b`, under the `appletv` lock, the probe in
a private tab (`-WBTestPrivate YES`). It gave no timings and no memory, so
the JIT question is still open:

- The first launch opened the probe and its worker started (the page showed
  "start", screenshot at 22:28). One of the page's reports reached the
  server (the second run's "start" mark, 22:30). No later step was
  reported: no "fetched", no result, in five runs of two minutes each. The
  page did not finish loading on the later launches.
- From 22:26 on, the Mac's network did not carry the traffic. Instruments
  stopped after 1.7 s with "Device got disconnected, ending recording". By
  22:34, no HTTP server on the Mac answered on its LAN address, not even to
  a request from the Mac itself: the probe server, a fresh copy of it, a
  one-line Bun server and three other local servers on other ports all
  accepted the connection and never answered, while every one of them
  answered on 127.0.0.1. Nothing on the Mac's side was changed to work
  around it (its firewall allows the Python used).
- So the attempt says nothing about the TV's speed. The cause is on the
  Mac's network path, not in the probe or the app.
- One observation to check next time: on the first launch the TV ran its
  web content process as `com.apple.WebKit.WebContent.EnhancedSecurity`;
  on a later launch it was the plain `com.apple.WebKit.WebContent`. Which
  page the first one served was not found. WebKit's Enhanced Security
  variant is a hardened process, and whether it has a JIT is not known
  here; if pages land in it, translation speed depends on it.

To repeat: first check that the TV can load a page from the Mac
(`curl http://<mac-lan-ip>:8466/probe/` from another machine, or the probe
page itself), then run the loop above. The TV was left as found: the app was
not running before and was quit after, which closed the private tab.

### Apple TV results (2026-11-16, 23:23 to 23:50)

Same TV, build and private tab as above, after the Mac's network was back.
The probe page now starts with a **JIT check**: it times a JavaScript loop
and a hand-written WebAssembly loop of 10 million iterations, best of three,
and reports nanoseconds per iteration. With a JIT both run under about 1 ns
on Apple's chips; an interpreter takes 10 to 50 ns
([`2026-11-15-web-platform-support.md`](2026-11-15-web-platform-support.md)).

The LAN path still lost data (the page's reports reached the Mac 5 to 50 s
late, and a 26 MB download took 65 s), so the main runs avoided it:
`make-tv-probe.py` builds a `-WBPageProbe` expression that runs the same
worker on `https://example.com` in a private tab, downloads the engine and
models from the places the app would use (Mozilla's CDN, the glue from
GitHub, both with `Access-Control-Allow-Origin: *`), and opens
`https://example.org/#r=<numbers>` when done; the result stays in the
fragment, which no server sees, and the app's diagnostics log records it
(`Probe on example.org: …`). It was checked in the simulator first:

```bash
probe=docs/research/2026-11-16-page-translation-probe
python3 -I $probe/make-tv-probe.py > expr.txt
scripts/lock.sh run appletv "translation probe" 900 -- \
  xcrun devicectl device process launch --device <apple-tv-udid> --terminate-existing \
    --payload-url "appletvbrowser://open?url=https%3A%2F%2Fexample.com%2F%3Fpair%3Dentr" \
    "$(scripts/bundle-id.sh)" -- -WBTestPrivate YES -WBPageProbe "$(cat expr.txt)"
WB_ATV_UDID=<apple-tv-udid> scripts/device/log.sh | grep "Probe on example"
```

As written, the lock covers only the launch. Put the launch and a wait
for the `example.org` line (about 90 s per direction) in one `bash -c`
under the lock, as the loop for the table above did.

| | en→tr, LAN page (http, by IP) | en→tr, example.com (https) | tr→en, example.com (https) | Simulator, same check |
|---|---|---|---|---|
| Web content process | `WebContent.EnhancedSecurity` | `WebContent` | `WebContent` | `WebContent` |
| JS loop, ns per iteration | 19.0 | 19.3 | 19.1 | 0.6 to 1.0 |
| Wasm loop, ns per iteration | 18.9 | 19.1 | 18.0 | 0.3 |
| Download, 26 MB | 65 s (the Mac, over the LAN) | 0.7 s (CDN) | 1.6 s (CDN) | – |
| Engine start | 116 ms | 69 ms | 96 ms | 18 to 60 ms |
| Model load | 763 ms | 720 ms | 727 ms | 58 to 90 ms |
| First sentence | 2,470 ms | 2,426 ms | 2,339 ms | 119 to 147 ms |
| A later sentence | 2,331 ms | 2,287 ms | 2,270 ms | 49 to 61 ms |
| Paragraph with markup | 781 ms | 781 ms | 768 ms | 16 to 19 ms |
| Article, a paragraph at a time | 30.9 s (525 words) | 31.0 s (525 words) | 29.2 s (363 words) | 0.46 to 0.62 s |
| Words per second | 17 | 17 | 12 | 590 to 970 |
| Article in one batch | 38.2 s | 38.3 s | 41.4 s | 0.58 to 0.67 s |

The en→tr translations matched the simulator's word for word (first
sentence and markup paragraph of the LAN run compared).

- **No JIT, in either process.** 19 ns per iteration is the interpreter.
  An A12 is slower than the Mac per core, but by a small factor, not 20 to
  60 times. The LAN page (plain http, an IP address) ran in WebKit's
  `EnhancedSecurity` process and the https page in the normal one; both were
  equally slow, so the hardened process is not the cause. The web content
  process on this tvOS does not get a JIT, as far as these pages show.
- **Memory:** Instruments gave one sample before its recording stopped
  again (after 1.2 s, as in the first attempt): the web content process at
  216 to 225 MiB physical footprint, 13 s into the en→tr run, at 99.6% CPU
  while translating. That matches the simulator (peaks 269 to 304 MB with
  the page). A full curve was not recorded.
- **The screen saver stops a run.** The fifth run (en→tr again) started at
  23:42:53; the TV's screen saver came on a second later (the app logged its
  privacy cover, and a screenshot showed the aerial), the app went to the
  background and the run never finished. Runs longer than a minute or so
  need the screen saver off or a key press. A real translation of a long
  page would stop the same way if the screen saver starts; it starts only
  after the remote is left alone, so a reader is unlikely to hit it.
- **One run was outside the lock.** The single LAN launch held the lock
  only from 23:28:51 to 23:28:52, while it started the app; the page then
  ran until about 23:35 with the lock free. No one else took the lock
  meanwhile (`devlock log appletv`). The first loop at 23:23 failed to
  launch while an Instruments recording of all processes was starting; the
  later loop started Instruments only after the launch.
- The TV was left as found: the app was not running at 23:23 and was quit
  at 23:50, which closed the private tab. No setting was changed.

## 4. Where models live, and privacy

- **Bundle Turkish, fetch the rest.** The owner reads Turkish and English,
  so the two Turkish directions (44 MB) and the engine (5 MB) can ship in
  the app: 49 MB, against 112 MB for today's Debug build. Bundled files
  cannot be purged and work offline. Other languages download on demand.
- **Downloads come from Mozilla's CDN**
  (`https://firefox-settings-attachments.cdn.mozilla.net/<location>`), using
  the records' `location`. Each record carries the file's SHA-256 and size;
  the app checks both before use. The records themselves are signed with
  Mozilla's content signature, which the app would not verify; instead, the
  app ships a list of the records it accepts (name, version, SHA-256), so a
  changed record on the server cannot introduce a new file. Updating the
  list is an app update.
- **Downloaded models go in `Library/Caches/Translations/`**, the only
  place tvOS keeps app files, and it may empty it
  ([`storage.md`](../storage.md)); a purged model is fetched again on next
  use.
- **Privacy:** the page's text never leaves the TV. The only network
  traffic is the model download, which tells Mozilla's CDN the TV's address
  and which language pair, once per pair, with no cookies. Bundled Turkish
  models remove even that for the owner's languages. In a private tab
  nothing about the translation is stored (the choice "translate this site"
  lives in `PrivateSession`, per the privacy rules), and the diagnostics log
  must not name the page.

## 5. The other options

- **OPUS-MT** (Helsinki-NLP, CC-BY-4.0) is the strongest open alternative
  in quality: the tc-big models score 4 BLEU above Bergamot tr→en and 1
  above en→tr. But they are about 230 million parameters; their ONNX ports
  are 300 to 530 MB per direction and took 1.5 to 2.8 GB in the web view.
  The base-size model (`opus-mt-tr-en`) is no
  better than Bergamot (Mozilla's COMET: 87.00 against 86.55 tr→en) and has
  no maintained browser build for Turkish. Bergamot's models are small
  students distilled from large teacher models; that is why they fit.
- **NLLB-200 distilled 600M** (Meta): its licence is CC-BY-NC-4.0, which
  forbids commercial use; the int8 ONNX files are about 900 MB; Mozilla's
  evaluation puts it below Bergamot in both directions (tr→en COMET 79.63).
  Ruled out.
- **Argos Translate**: CTranslate2 models (121 to 125 MB per Turkish
  direction) with no browser build, 8 to 10 COMET points below Bergamot for
  Turkish. Ruled out.
- **Chrome's and Edge's built-in Translator API** (`Translator.create()`):
  Chrome 138 ships it on desktop only, with Google's closed TranslateKit
  library and per-pair language packs fetched by the component updater
  (`chrome/browser/on_device_translation`); Edge has its own, announced in
  2026, with models downloaded on first use. Neither is in WebKit, and neither the
  library nor the models may be redistributed. What to learn from them:
  one engine shared by every site, language packs per pair downloaded on
  demand, and the network used only for that download. Chrome's own page
  translation (the translate bubble) and Edge's still send page text to
  Google's and Microsoft's cloud services.
- **Apple's Translation framework through the iPhone.** `TranslationSession`
  is unavailable on tvOS 27.2 but available on iOS 18 and later, on device,
  with Turkish. The phone remote is a web page in the phone's browser, and a
  web page cannot call it, so this needs a native iPhone app: the TV sends
  the page's text blocks to the app over the LAN (the remote's encrypted
  channel would carry them), the app translates and sends them back, and the
  TV's walker swaps them in. Costs: a second app to build, sign and install,
  a phone that must be awake, nearby and running the app, and a round trip
  per batch. Quality for Turkish is not published. A cheaper variant: the
  phone's browser panel runs Bergamot itself (it has wasm too, on a faster
  chip), but the phone must keep the panel open, which iOS does not
  guarantee in the background.
- **Cloud services** (Google Cloud Translation, DeepL, Microsoft
  Translator): the best quality (COMET about 90 to 91 in both directions)
  and no model on the TV. What leaves the TV: every text block of the page
  (in private tabs too, unless refused there), the language pair, an API
  key that identifies the account, and the TV's address. Each needs an
  account and a key stored in the app, has a monthly free allowance in the
  hundreds of thousands to a few million characters and a price per million
  characters after that (check the vendor's current page), and stops when
  the network does.

## Recommendation

Revised after the Apple TV run. The web view on the TV has no JIT, so
Bergamot in WebAssembly runs at 12 to 17 words a second: the first sentence
in about 2.4 s, a screenful of text in 10 to 20 s, a 525-word article in
31 s. It works and the page stays usable (the engine has its own worker),
but it is slow enough that the owner would wait on every page. That makes
it a **close call between two options, and the owner decides**:

**A. Bergamot as native code in the app.** The same engine and the same
21 MB models, compiled from `bergamot-translator` (C++, MPL-2.0, on
Marian, MIT) into the app instead of into wasm, so no JIT is needed.
Upstream builds natively on Arm (translateLocally ships a macOS build; on
macOS it uses Apple's Accelerate, which tvOS has; Arm needs a `ruy` build
fix script). Not tried for tvOS and not measured: native code on the A12
should run at roughly the simulator's wasm speed or better, tens of times
the TV's wasm speed, but that is an estimate. Cost: a C++ build of
bergamot-translator and Marian for tvOS (CMake into an Xcode target or an
XCFramework), a small Swift bridge, then the same page walker, language
detection and models as below. About three weeks, the first week of it
the build, which may fail; the app grows by the engine's native code
(a few MB, not measured) plus the models. Its source files are MPL-2.0
like the wasm path, so the same notice rules apply.

**B. A cloud service, opt-in.** Fast on any TV and better for Turkish
(about 3.5 COMET points), but every translated page's text goes to Google,
Microsoft or DeepL, it needs an account and a key in the app, costs money
past the free allowance, and fails offline. It fits as a per-page choice
the owner turns on, never in private tabs unless the owner allows it.

**Bergamot in the web view, as measured, is the fallback**: everything in
it except the engine host is shared with A (walker, language detection,
models, menu), so it can be built first and swapped for the native engine
later. Its plan:

1. Engine host: a hidden web view loading a `translations://` page through
   a scheme handler, serving the wasm, the glue and the models, with the
   SHA-256 list and the download store. About 2 days.
2. Page side: a walker in a content world. Write a small one (blocks,
   `html: true`, viewport first, a `MutationObserver`, "Show original"),
   about 500 lines, with Firefox's walker as the reference; or bundle
   Firefox's 6,769-line file with Firefox for iOS's shims unchanged. The
   small one is easier to test and to keep within the privacy rules. About
   3 to 5 days.
3. Page language with `NLLanguageRecognizer`, the page menu item
   ("Translate to Türkçe" / "to English"), and tests. About 2 days.

In all about two weeks, 49 MB of app size for Turkish ↔ English, and about
200 to 225 MB of memory while a page is translated (225 MiB measured on the
TV).

My lean, if the owner wants one: try A's build for a few days first (it
keeps everything on the TV, which the cloud cannot), with B as the answer
if the native build does not work on tvOS.

Neither Apple's framework through the phone nor OPUS-MT is close: the first
needs a second app and a phone at hand, the second does not fit in the TV's
memory.

## Not measured

- A full memory curve on the Apple TV: Instruments stopped after about a
  second each time; one sample (225 MiB) was taken.
- Bergamot as native code, on the TV or anywhere: the speed of option A is
  an estimate.
- OPUS-MT's quality and speed in a working setup: all three ONNX ports gave
  nonsense, in WebKit and in Chromium.
- Apple Translation's and Chrome's on-device quality for Turkish (nothing
  published), and NLLB and Argos speed.
- A whole real page through a walker: the probe translates paragraphs, not
  a live DOM. Firefox for iOS shows the walker works in WebKit.
- Bergamot with threads: the release wasm is single-threaded.

## Sources

- Firefox Remote Settings, collections `translations-models` and
  `translations-wasm`, read 2026-11-16 (the hashes in `fetch.sh` are from
  them).
- `mozilla/firefox-translations-models` (archived 2025-12-15): `LICENSE`
  (MPL-2.0), `README.md` (tiers), `evaluation/bleu-results.md`,
  `evaluation/comet-results.md`.
- `mozilla-mobile/firefox-ios` at `82c13be1`:
  `firefox-ios/Client/Frontend/Translations/` (engine, scheme handler,
  routes, language detector), `.../UserScripts/TranslationsEngine/`,
  `.../AtDocumentStart/TranslationsEntrypoint.js`,
  `firefox-ios/Client/Assets/CC_Script/` (`bergamot-translator.js`,
  `translations-engine.worker.js`, `translations-document.sys.mjs`,
  `TranslationsHelpers.mjs`), `ASTranslationModelsFetcher.swift`.
- `XapaJIaMnu/translateLocally` README (native builds of bergamot-translator,
  Accelerate on macOS, the Arm `ruy` fix); browser.mt "Bergamot C++
  Library" docs (native build flags).
- Firefox source docs, "Translations" overview (pivoting through English,
  platforms); `toolkit/components/translations/bergamot-translator/moz.yaml`
  (upstream `mozilla/translations`, v0.6.0, MPL-2.0).
- Mozilla support, "Translate webpages in Firefox for iOS" (version 146).
- Helsinki-NLP model cards `opus-mt-tc-big-tr-en`, `opus-mt-tc-big-en-tr`
  (CC-BY-4.0, FLORES-101 scores); Hugging Face repositories of the ONNX
  ports named above, at the revisions in `fetch.sh`.
- `facebook/nllb-200-distilled-600M` (CC-BY-NC-4.0);
  `Xenova/nllb-200-distilled-600M` (ONNX sizes).
- `argosopentech/argospm-index` `index.json` (Turkish packages 1.5).
- Chrome for Developers, "Client-side translation with AI" (Translator API,
  Chrome 138, desktop only, language packs); Chromium
  `chrome/browser/on_device_translation/` and
  `chrome/browser/component_updater/translate_kit_component_installer.cc`;
  Microsoft Learn, "Translator API" for Edge.
- This repository: [`2026-11-15-web-platform-support.md`](2026-11-15-web-platform-support.md)
  (wasm features, JIT in the simulator),
  [`2026-11-14-tvos-26-27-apis.md`](2026-11-14-tvos-26-27-apis.md)
  (Translation unavailable on tvOS),
  [`2026-11-15-pdf-engines.md`](2026-11-15-pdf-engines.md) (web content
  memory on TV-sized pages), [`storage.md`](../storage.md),
  [`remote.md`](../remote.md).
