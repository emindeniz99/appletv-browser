# Page translation: the plan

Design for the roadmap item "Translating pages on the TV", 2026-11-21.
Nothing here is built.

**The owner's choice (2026-11-21):** Bergamot, Firefox's engine and models,
in a web view, translating as you read with the visible part first; and
alongside it, a trial of a few days of Bergamot built as native code, since
the two share most of the work. "Let's make a good plan; the implementation
can wait."

**The owner's answers (2026-11-22)** to the six questions, in
[The owner's answers](#the-owners-answers): a Translate Into setting of its
own; started from the page menu, or per site with Translate Automatically;
the site's next pages in the tab translated too; other languages downloaded
on request, so M4 is in; the web view engine only, so the native trial (T)
and M5 are dropped; the row after Reader. The build still waits.

It builds on two research notes, which hold the measurements:
[`2026-11-16-page-translation.md`](../research/2026-11-16-page-translation.md)
(the engines compared, the probe, the Apple TV run) and
[`2026-11-17-tv-jit.md`](../research/2026-11-17-tv-jit.md) (why the TV's
web content has no JIT). The numbers this plan rests on, all measured on the
owner's Apple TV 4K (2nd generation, tvOS 27.2): 12 to 17 words a second, the
first sentence in about 2.4 s, a 525-word article in 31 s, the model loaded
in 0.7 s, 216 to 225 MiB in the web content process while translating, and
the page's own main thread not slowed (a 20 ms timer at a 25 ms 95th
percentile).

## Contents

1. [What still holds, checked on 2026-11-21](#what-still-holds-checked-on-2026-11-21)
2. [Architecture and data flow](#architecture-and-data-flow)
3. [Models](#models)
4. [Privacy](#privacy)
5. [The native trial](#the-native-trial)
6. [Tests and budgets](#tests-and-budgets)
7. [Milestones](#milestones)
8. [Risks](#risks)
9. [The owner's answers](#the-owners-answers)
10. [Not verified](#not-verified)
11. [Sources](#sources)

## What still holds, checked on 2026-11-21

| The research notes said | On 2026-11-21 |
| --- | --- |
| The engine is `bergamot-translator.wasm` v0.6.0, 4.96 MB, MPL-2.0, from Remote Settings' `translations-wasm` | Still v0.6.0. Firefox now reads a second collection, `translations-wasm-v2`: one record, release v0.6.0 at revision `1de4a085`, first used by Firefox 144.0a1, last changed 2025-10-14, the file zstd-compressed to 1.2 MB and 4,960,506 bytes unpacked, licence field MPL-2.0. The old collection keeps a version 3.0 record of 2025-06-04, the same size with another hash. |
| The models are in `translations-models` | Firefox now also reads `translations-models-v2`: zstd files, a new `architecture` field (`tiny`, `base-memory`), the collection made on 2025-07-25. Turkish has version 3.0 records of 2025-09-26, both directions, `tiny`. Their unpacked SHA-256s equal the 2024 version 1.0 files' (tr→en `bd18594a…` for the model), so these are the same models, packed again. No larger Turkish model exists in either collection. |
| tr→en 22.6 MB, en→tr 21.2 MB | The same unpacked. To download: 14.1 MB and 14.5 MB as zstd. |
| Files come from `firefox-settings-attachments.cdn.mozilla.net/<location>` | The same: it is the server's `attachments.base_url`. |
| The models are MPL-2.0 | `mozilla/translations` (training pipeline and inference engine, with `inference/marian-fork` and `inference/wasm`; MPL-2.0; active) says its model files are "distributed under the MPL 2.0 license". `browsermt/bergamot-translator` is MPL-2.0 and not archived. |
| Firefox for iOS translates in WebKit | Yes. It shipped in 146 (December 2025), and 152 (June 2026) added languages. Its `Client/Frontend/Translations` folder has `Engine`, `LanguageDetector`, `SchemeHandler` and `Service`. |
| Apple's Translation framework is unavailable on tvOS | Apple's documentation lists `TranslationSession` for iOS 18, iPadOS 18, Mac Catalyst 26 and macOS 15, and not tvOS. `NLLanguageRecognizer` is there from tvOS 12. |
| Bergamot builds natively on Arm | translateLocally ships Mac builds that cover the M1, with Apple's Accelerate and a `fix_ruy_build.sh` step "only necessary when compiling on ARM". No source found shows a tvOS or iOS build. In 2022 Mozilla gave up a native engine inside Firefox after its security review flagged "the number of third-party dependencies" of Marian. |

One new constraint: Apple's Compression framework has no zstd (LZ4, zlib,
LZMA, LZFSE, Brotli and four Apple formats). The pinned Python, 3.14.10,
has `compression.zstd` in its standard library (run through `mise exec` on
2026-11-21), and fzstd (MIT, about 8 kB) decodes zstd in JavaScript.

## Architecture and data flow

```
Tab's web view (the page's web content process)
  WebKit's client world: the walker ──posts──► page handler (client world only)
                                                     │
App process:  BrowserTab ──► TranslationService ─────┘
              (language check, queue, cache, document token)
                     │ evaluateJavaScript                ▲ replies
                     ▼                                   │
Engine host: a hidden web view (its own web content process)
  wbtranslate://engine/engine.html ── worker ── bergamot-translator.wasm + models
                                                     │
              TranslationService ──► BrowserTab ──► evaluateClientWorld("apply …")
```

The page never talks to the engine. The app carries every batch, checks it,
and decides what goes back into the page.

### The pieces and where they live

| Piece | Where | Modelled on |
| --- | --- | --- |
| The engine's contract: prepare a pair, translate a batch, cancel an owner's work, stop | `TranslationEngine` protocol, `Browser/Engine/TranslationEngine.swift` | the native trial implements the same protocol |
| The engine host | `WebTranslationEngine`, same file | `ExtensionBackground` (a hidden web view in the window), `PDFViewerEngine.swift` |
| The `wbtranslate:` scheme | `TranslationSchemeHandler` (a `WebKitURLSchemeHandler`), same file | `PDFViewerSchemeHandler` |
| Which addresses the scheme answers | `TranslationEngineRoute.resource(for:)` and its Content-Security-Policy, BrowserCore | `PDFViewer.resource(for:)` |
| The engine's page and worker | `Browser/Resources/Translations/` (`engine.html`, `engine.js`, `engine-worker.js`), ours | the probe's `bergamot-worker.js` (our code) |
| The engine, its glue and the Turkish models | `Browser/Resources/Translations.bundle`, git-ignored, filled at build time | `PDFjs.bundle` |
| The pinned list of files | `Vendor/translations/models.json`, with `README.md` | `Vendor/pdfjs/` |
| The fetch at build time | `scripts/translations/fetch.py`, `mise run translations`, run by `scripts/xcodebuild.sh`; a "Check Translations" build phase | `mise run pdfjs`, "Check PDF.js" |
| Model files on the TV | `TranslationModelStore`, `Browser/Engine/TranslationModelStore.swift` | add-on code's hash check at first use |
| Per-tab state and the message routes | `TranslationService` (`Browser/Browser/TranslationService.swift`), and `BrowserTab` | `BrowserTab.evaluateClientWorld`, `checkReaderable` |
| The walker | `TranslationScript`, BrowserCore | `ReaderScript`, `ReadingScript` |
| Message parsing, field by field | `TranslationMessage`, BrowserCore | `PDFViewer.Message` |
| What runs next | `TranslationQueue`, BrowserCore | – |
| The page's language | `PageLanguage`, BrowserCore; `ReadAloudVoice.language` moves onto it | `ReadAloudVoice.language` |
| The pair, through English when needed | `TranslationModels`, BrowserCore | – |
| The menu row | `PageMenuRow.translate`, `BrowserAction.translate` and `.showOriginal` (`MenuLayout.swift`), `TranslationOffer.row`, `PageMenuView` | `ReaderOffer.row` |
| Translate Automatically for a site | `SitePreferences` (a new key, `tr`), `PrivateSiteChoices` | `rd`, Use Reader Automatically |
| Translate Into | a setting, `settings.translateInto` | Website Language |
| The script for sites set to translate | `PageAddOns.scripts(for:isPrivate:log:)` | the reading script |
| Whether this WebKit can translate | `WebKitRuntime.canTranslate` | `WebKitRuntime.canOpenPDFs` |

### The engine host

- **One for the app**, made on the first Translate, never at launch.
- **A hidden web view**, one point, transparent, in the window, since WebKit
  throttles a web view outside one (`ExtensionBackground` does the same).
  It gets a store in memory (`nonPersistentDataStore`) and its own content
  controller with one handler, `translationEngine`, which takes messages
  only from its own page's main frame on `wbtranslate://engine/`. The
  engine runs in this view's web content process, so the page's process
  never holds the models, and a crash or a memory ending there costs only
  the engine.
- **Its own scheme, `wbtranslate:`.** Firefox for iOS calls its scheme
  `translations:`; ours follows the app's `wbpdf:` and `wbext:`. The scheme
  is set only on the engine's configuration, so no tab can load it or probe
  for it. The `wbext:` handler sits on every tab and needed a 404 rule
  against probing
  ([`extension-wbext-fingerprint`](../bugs/2026-11-15-extension-wbext-fingerprint.md));
  this one needs none.
- **Routes**: `/engine.html`, `/engine.js`, `/engine-worker.js`,
  `/bergamot-translator.js` (Firefox's Emscripten glue, unchanged),
  `/bergamot-translator.wasm`, `/models/<from><to>/<file>`.
  `TranslationEngineRoute.resource(for:)` refuses what `PDFViewer` refuses:
  another host, port or user, `..`, an empty part, a backslash, a control
  character.
- **No network.** Every answer carries
  `default-src 'none'; script-src 'self' 'wasm-unsafe-eval'; worker-src 'self'; connect-src 'self'`,
  the worker's too. The PDF reader's content rule list that blocks every
  `http`, `https`, `ws`, `wss` and `ftp` address (`PDFViewerRules`) becomes
  shared and goes on this view too. The navigation delegate keeps the main
  frame on `wbtranslate://engine/`.
- **The worker** is ours, about 150 lines, grown from the probe's
  `bergamot-worker.js`: one `BlockingService` with `cpu-threads: 0`,
  `html: true`, Firefox's model settings, one `TranslationModel` per
  direction (two for a pair through English).
- **It stops** at a memory warning (the first thing the app frees), and two
  minutes after its queue empties with no translated tab on screen. The
  next Translate starts it again: about 0.1 s for the engine and 0.7 s for
  the model on the TV.
- **Without the bridge parts it needs** (URL scheme handlers,
  `nonPersistentDataStore`, content worlds) the Translate row is dimmed and
  the bridge check's log line names what is missing.

### The page side: the walker

Four ways to write the walker, compared:

| | Our own walker (chosen) | Firefox's `translations-document.sys.mjs` with Firefox for iOS's shims | The archived Firefox Translations add-on's walker, or TranslateLocally's fork | Google's or Microsoft's page script |
| --- | --- | --- | --- | --- |
| Size | 600 to 800 lines (estimate) | 6,769 lines plus the shims (`TranslationsHelpers.mjs`) | an add-on content script | – |
| Proven on real sites | no; our test pages and a site list | yes: Firefox and Firefox for iOS | until 2023 | yes |
| The app's isolation rules (below) | written for them | written for Gecko's privileged actors; each DOM write would need reading and likely changing | written for an extension's isolated world, close | sends the text to the vendor |
| Upkeep | ours | follow each Firefox release's file and shims | `mozilla/firefox-translations` archived on 2023-09-04; the fork is community-kept | – |
| Licence | MIT, ours; MPL-2.0 for a file that ports a Firefox function | MPL-2.0 | MPL-2.0 | the vendor's terms |
| Testable in JavaScriptCore with stand-in elements, as the page scripts are | yes | hard: Gecko APIs, four `IntersectionObserver`s | partly | – |

**Chosen: our own**, with Firefox's walker as the reference for its rules.
**Runner-up: Firefox's file**, as Firefox for iOS bundles it. Both send the
engine blocks of simple HTML with ids, so a switch would touch only the
walker. Switch if our walker fails on more of the site list than Firefox's
does.

What the walker does:

- **World.** WebKit's default client world, in the main frame. It shares
  the page's DOM and none of its JavaScript. It goes in only when asked:
  through `evaluateClientWorld` when you press Translate, or, for a site set
  to Translate Automatically, as a client-world script at document end
  from `PageAddOns`. Other pages never get it.
- **Blocks.** A block is an element whose children are text and inline
  elements. It skips `script`, `style`, `noscript`, `template`, `code`,
  `pre`, `kbd`, `samp`, `var`, `svg`, `math`, form fields, `[contenteditable]`,
  `[translate="no"]`, `.notranslate`, elements whose `lang` is already the
  target, and text that is not rendered. It translates `title`, `alt`,
  `placeholder`, `aria-label` and the label of `input` buttons.
- **Where.** The document and open shadow roots; Reader's closed root,
  which the same world holds as `__wbReader.root`. Not in v1: closed roots
  of the page (the pointer world could reach them on tvOS 27) and frames
  (Reading and Dark Pages are main frame only too).
- **What it sends.** Each block as HTML of its text and inline elements,
  each element with its own tag and one id the walker gives it, no other
  attribute, text escaped.
- **What it writes back.** The reply is parsed in an inert document
  (`DOMParser` in the client world). For each id the walker moves the
  page's own element into its new place and sets the text of the page's own
  text nodes. It drops every tag, attribute and id it did not send. Nothing
  the engine writes becomes an element or an attribute in the page: the
  probe saw the engine add one stray `<b>`, and a hostile page could try to
  make it produce more.
- **No node is removed.** A text node with nothing left is set to `""`
  and stays, so a framework that holds its nodes keeps working. Google
  Translate wraps text in `<font>` elements instead, which breaks React
  pages.
- **The original** of each node, its value and its children's order, sits
  in a `WeakMap` in the client world. Show Original writes it back.
- **Changes.** One `MutationObserver` in the client world. It ignores the
  walker's own writes, takes new or changed text 0.4 s after the page goes
  quiet, and stops translating a node again after three changes in one
  document.
- **Limits.** 50,000 source words per document; one block per batch, at
  most 8 KB of HTML.

### Visible part first

`TranslationQueue` (BrowserCore) orders the work:

1. The blocks on screen, top to bottom. An `IntersectionObserver` in the
   client world reports which blocks are there.
2. Reader's article while it shows, and Read Aloud's next three blocks.
3. The band ahead: two screens below the view and one above.
4. Nothing else. Scrolling moves blocks into the bands, so text gets queued
   as you go.

At 12 to 17 words a second the engine runs three to four times faster than
reading (about 4 words a second), so after the first screen it stays ahead.
Translating the rest of a long page in the background would keep a core at
100% for minutes, so the wasm path never does it. With a native engine the
band can be the whole page.

Only the tab on screen runs; a background tab's queue waits. A navigation,
Show Original or closing the tab cancels the tab's batches, and the engine
drops a batch whose owner has gone. When the system prefers reduced
resource use (`ReducedResourceUse`), only the blocks on screen run.

### The messages

- The walker posts to a handler added only in the client world, so the
  page's `webkit.messageHandlers` has no such name. The app takes a message
  only from the tab's main frame in that world, carrying the token the
  walker got when it went in (a random value per document, held in the
  client world).
- A reply goes back through `evaluateClientWorld` and applies only while
  the walker still has that token, so a reply never lands in the next
  document (the sign-in prompt's lesson,
  [`privacy.md`](../privacy.md#sign-in-prompts-and-autofill)).
- `TranslationMessage` reads each field and its size; anything else is
  dropped.

### The page's language

- **The page.** The walker sends the root's `lang` and up to 2,000
  characters of the text on screen. `PageLanguage` applies Read Aloud's rule:
  `lang`, unless `NLLanguageRecognizer` is at least 90% sure of another
  language; with no `lang`, the recognizer's answer; with fewer than 50
  characters, `lang` or nothing. Read Aloud's `ReadAloudVoice.language`
  moves onto the same function, so the two agree.
- **Each block.** Before a block goes to the engine, the app checks one of
  40 characters or more with the recognizer and skips it when it is at
  least 90% the target language. An English quotation on a Turkish page
  stays as it is.
- **The target** is Translate Into: Automatic (the App Language), English
  or Türkçe ([question 1](#the-owners-answers)).
- **The pair** is direct where Mozilla has a model and goes through English
  otherwise. Turkish and English are direct both ways.

### The page menu, settings and strings

A twelfth row, `PageMenuRow.translate`, after Reader: Translate is a reading
action, and Website Settings stays last. DESIGN.md's "No Translate"
paragraph (The page menu) is replaced in M2.

| The page | The row (`TranslationOffer.row`) |
| --- | --- |
| In another language, with a model | Translate to Türkçe (or English) |
| Translating or translated | Show Original |
| Already in the target language | Translate, dimmed |
| Language unknown, or no model | Translate, dimmed, with "No translation for this language" (Download in M4) |
| This WebKit cannot translate | Translate, dimmed |

- Identifiers: `page.translate`, `page.showOriginal`.
- While the text on screen is being translated, a native capsule in the
  reading pill's style says "Translating". Nothing goes into the page.
- Website Settings > Reading gets Translate Automatically (Default, Off,
  On), beside Use Reader Automatically.
- Settings > General gets Translation: Translate Into, and in M4 Downloaded
  Languages.
- The phone's Page tab gets Translate and Show Original (M3).

Turkish puts a suffix on the language name that changes with the name
(Türkçe**ye**, İngilizce**ye**), so each target gets its own catalog entry
instead of a format string. The Turkish below is a draft for the owner:

| English | Türkçe (draft) |
| --- | --- |
| Translate to English | İngilizceye Çevir |
| Translate to Turkish | Türkçeye Çevir |
| Translate | Çevir |
| Show Original | Orijinali Göster |
| Translating | Çevriliyor |
| Translated from English | İngilizceden çevrildi |
| Translated from Turkish | Türkçeden çevrildi |
| No translation for this language | Bu dil için çeviri yok |
| This page couldn't be translated. | Bu sayfa çevrilemedi. |
| Translate Automatically | Otomatik Çevir |
| Translation | Çeviri |
| Translate Into | Çeviri Dili |

## Models

### Which pairs, and bundled

Turkish to English and English to Turkish first, both in the app. The owner
reads both languages, so the TV never has to ask the network for them.

| | Model | Shortlist | Vocabulary | Unpacked | As zstd |
| --- | --- | --- | --- | --- | --- |
| tr→en (v3.0, `tiny`) | 17,140,836 B | 4,662,492 B | 811,353 B | 22.6 MB | 14.1 MB |
| en→tr (v3.0, `tiny`) | 17,141,051 B | 3,261,300 B | 798,793 B | 21.2 MB | 14.5 MB |
| Engine (v0.6.0) | | | | 4.96 MB | 1.2 MB |
| In all | | | | 48.8 MB | 29.8 MB |

The app ships them unpacked: 48.8 MB more, against 112 MB for a Debug build
today. Bundled files survive a purge and work offline.

### How they come in

The way PDF.js comes in ([`Vendor/pdfjs/README.md`](../../Vendor/pdfjs/README.md)):
nothing third-party is in the repository.

- `Vendor/translations/models.json` pins each file: its Remote Settings
  record id, name and version, the zstd file's location and SHA-256, and the
  unpacked size and SHA-256.
- `scripts/translations/fetch.py` (standard library only, run with `-I`)
  downloads the zstd files from Mozilla's CDN, checks their hash, unpacks
  them with `compression.zstd`, checks the unpacked hash, and writes
  `Browser/Resources/Translations.bundle`. `mise run translations` runs it,
  `mise run setup` and `scripts/xcodebuild.sh` call it, and a "Check
  Translations" build phase stops a build whose copy is missing or differs.
- The glue, `bergamot-translator.js`, comes from Firefox's source at the
  revision whose `moz.yaml` names the wasm's release, pinned by SHA-256. M1
  checks that the glue's imports and the wasm's exports match.
- On the TV the app's code signature covers the bundled files, so they need
  no hash at run time. A downloaded file (M4) is hashed before its first use
  in each launch, as add-on code is.

### Updates

The pinned list changes only with an app update, under the seven-day rule
(a record must be at least seven days old). `scripts/translations/check.py`
compares the list with Remote Settings and prints what changed; it joins the
roadmap's Ongoing list, once a month. Mozilla signs its records with a
content signature; the app never reads records, so the TV has nothing to
verify. A record Mozilla changes or removes cannot bring a file in: the TV
accepts only the hashes the app ships.

### Other languages (M4, wanted by the owner on 2026-11-22)

- On request only, after a question with the size ("Download Japanese,
  14 MB?"). Never in the background.
- The v2 file from the CDN through `CappedFetch` (`browserEphemeral`: no
  cookies, no cache), at most 40 MB a file and 5 minutes.
- Unpacked in the engine's page with fzstd, so no third-party decoder runs
  in the app's process; the input's hash is pinned anyway. Runner-up:
  zstd's own C library in the app.
- Stored in `Library/Caches/Translations/<from><to>/`: Caches, because an
  install into `Application Support` failed on the TV on 2026-11-07
  ([`storage.md`](../storage.md#userscripts-and-extensions)). At most
  200 MB; the least recently used pair goes first. A pair tvOS purged asks
  again.

### Storage and the defaults budget

| What | Where | Size |
| --- | --- | --- |
| Translate Into | the keep suite, `settings.translateInto` (a tag; none for Automatic) | a few bytes of the settings' 10 KB room |
| Translate Automatically per site | `settings.sitePreferences`, key `tr` | 8 KB share for 200 sites; `DefaultsBudgetTests` gets a case with every site carrying it |
| The same in a private tab | `PrivateSiteChoices`, memory only | – |
| Which models are downloaded | no record: the files and the pinned list are the record; least recent use from the files' dates | – |
| Translations already made | memory only, 4 MB, normal and private tabs apart, never written | – |
| Downloaded models | `Library/Caches/Translations/`, shared by every profile, as the block lists are | at most 200 MB |

Both new stored values are optional fields, so no migration step
([`storage.md`](../storage.md#migrations)). The site key syncs and is backed
up with the rest of the site's record.

### Licences and provenance

| Part | Licence | How it comes in |
| --- | --- | --- |
| `bergamot-translator.wasm` v0.6.0 | MPL-2.0 (the record's field) | fetched at build time, unchanged |
| `bergamot-translator.js`, the glue | MPL-2.0 as Firefox ships it; M1 reads its header | the same |
| The Turkish models | MPL-2.0 (`mozilla/translations`' README) | the same |
| Our engine page, worker and walker | MIT, the repository's | written here; headers name the Firefox files they follow |
| fzstd (M4) | MIT | npm with a lockfile, as PDF.js |

The built app is GPL-3.0 as a whole
([`THIRD_PARTY_NOTICES.md`](../../THIRD_PARTY_NOTICES.md)). MPL-2.0 lets its
files sit in a GPL-3.0 work (section 3.3: the GPL is a "Secondary
License") unless a file carries the notice "Incompatible With Secondary
Licenses". M1 checks every MPL file for that notice. Each MPL file keeps its
header and stays MPL-2.0; users must be told where its source is (section
3.2): a row in `THIRD_PARTY_NOTICES.md` and in
[`SOURCES.md`](../SOURCES.md) names `mozilla/translations` at the release's
revision and the models' Remote Settings records, as autoconsent's row does.

Third-party code is read before it comes in: an audit,
`docs/audits/<date>-bergamot.md`, covers the glue line by line (network
calls, `eval`, `new Function`, `importScripts`) and lists the wasm's
imports, which must be only what the glue gives it.

## Privacy

### What leaves the TV

Nothing, through M3. The page's text goes from the page's web content
process to the app and to the engine's process, all on the TV. The engine's
page can fetch nothing (its policy and rule list), and its store lives in
memory.

From M4, a model download is the one request, and it becomes a row in
[`privacy.md`](../privacy.md#requests-the-app-makes-itself)'s table:

| Request | When | Goes to | What it tells them | Private tab |
| --- | --- | --- | --- | --- |
| A translation model | You choose Translate for a pair the TV lacks and answer Download | `firefox-settings-attachments.cdn.mozilla.net`, Mozilla's file CDN: three files a direction | The TV's IP address, the time, the app's user agent (`WebBrowser/0.1.0 (tvOS 27.2)`) and the file names. Remote Settings lists those names publicly, so they name the language pair. No cookies, no page, no text. | The same question, the same request; the model stays in Caches like any other, since it names a language and no site |

The app never asks `firefox.settings.services.mozilla.com` for records: the
list ships in the app.

### Private tabs

A translation in a private tab writes nothing. Translate Automatically set
there lives in `PrivateSession`; its translations sit in the private cache,
which goes with the last private tab; the diagnostics line names the page
through `DiagnosticsLog.page`, so a private tab's never appears. The engine
serves normal and private tabs from one page that keeps nothing between
batches, in a store in memory.

### What a page can see

The page and the walker share the DOM, so the page sees what changes in
it. The rule for everything else is the page sweep's of 2026-11-16: the page
must not read what the browser adds. Reader
([`reader-open-shadow-root`](../bugs/2026-11-16-reader-open-shadow-root.md)),
Find on Page ([`find-on-page-shows-query`](../bugs/2026-11-16-find-on-page-shows-query.md)),
the lists' CSS ([`page-sees-advanced-css`](../bugs/2026-11-16-page-sees-advanced-css.md)),
the sites' CSS ([`page-sees-site-rules-style`](../bugs/2026-11-16-page-sees-site-rules-style.md))
and extensions' CSS ([`extension-css-in-adopted-sheets`](../bugs/2026-11-16-extension-css-in-adopted-sheets.md))
were each fixed by taking the browser's state out of the page's reach, and
the bootstrap's names are still open
([`bootstrap-names-identify-browser`](../bugs/2026-11-21-bootstrap-names-identify-browser.md)).

| What | The page sees it? | Why |
| --- | --- | --- |
| The translated text in its elements and in `title`, `alt`, `placeholder`, `aria-label` | yes | it is the feature, in the page's own DOM |
| When each part changed, so the order (what is on screen first) | yes, through its own `MutationObserver` | the same |
| The target language | yes, from the text | `Accept-Language` already tells it the viewer's language |
| Show Original pressed | yes, as the text going back | the same |
| The original kept for Show Original, the queue, the token | no | `WeakMap`s and values in the client world |
| The walker's handler name | no | the handler is added only in the client world |
| An added element, class, style element, attribute or `lang` change | none is added | the walker's rule; `/translate-attack` checks it |
| Markup the engine made | never inserted | the walker copies text into the page's own nodes and drops the rest |
| The engine, its scheme, the models | no | another web view and process; the scheme exists only there |
| The language sample | no | the app runs the recognizer |
| That the browser translates, before you press Translate | no | the walker is not in the page until then |

What a page can do, and what stops it:

- Feed text to burn the engine's time: the 50,000-word budget per document
  and the three-change cap per node.
- Post to a handler or forge a reply: it has no handler in its world, and
  the app checks the frame, the world and the token.
- Make the engine fetch: the engine's policy and rule list allow nothing.
- Fight the walker by writing its text again: the observer translates it up
  to three times, then leaves it.
- Learn that translation is on before it starts: nothing to learn.

### With the other features

| Feature | With translation |
| --- | --- |
| Reader | Readability copies the document as it is, translated parts included; the walker then translates Reader's article through `__wbReader.root`, before the page under it. Show Original puts both back. Hide Reader drops the root from the walker. |
| Read Aloud | Reads what Reader shows. Its next three blocks jump the queue, and it waits for a block's translation before speaking it; the engine (12 to 17 words a second) is faster than speech. Its language is the target. |
| Dark Pages | Untouched: the walker writes text, never styles. |
| Find on Page | Finds what is shown. While the bar is open, a batch that changes text makes the bar count again (`tabPageDidChange`, which already moves the ring). |
| Reading | Untouched; its observer reads new elements, and the walker adds none. |
| Smart focus and the pointer | Read the page afresh on each move, so they see the new labels. |
| Userscripts and extensions | They share the DOM and see the translation. Text they add gets translated; a script that rewrites text meets the three-change cap. They cannot reach the walker's world. |
| Back and Forward | A page from the back-forward cache comes back translated, with its walker; the tab takes its state from the walker on `pageshow`. |
| Idle tabs | A freed tab loads its page again, untranslated, and continues as [question 3](#the-owners-answers) decides. |
| PDFs, the native player's subtitles | Not translated. |

## The native trial

**Dropped by the owner on 2026-11-22** ([question 5](#the-owners-answers)):
the web view engine keeps ahead of reading, and native code would run page
text in the app's own process. The section stays as the plan to pick up if
the first screen's wait (6 to 17 s for 100 to 200 words) bothers in use.

**What it builds.** `bergamot-translator` as the record names it (release
v0.6.0 at revision `1de4a085`, to be found on day 1 in `mozilla/translations`'
`inference/`), with Marian, sentencepiece and ruy for the integer matrix
work (intgemm is x86 only) and Accelerate, which tvOS has, for the rest.
CMake for `appletvos` and `appletvsimulator` arm64, static libraries in one
XCFramework, git-ignored like `PDFjs.bundle`. The C++ build takes about 30
minutes on a consumer machine (browser.mt's docs), under
`scripts/lock.sh run xcode-build`.

**How the app would call it.** A C header of five functions (make a
service, load a model from the three files, translate a string with or
without HTML, free a string, free a model). The C++ side catches every
exception. A Swift `NativeTranslationEngine` implements `TranslationEngine`
on a thread of its own, never the main actor, with `nonisolated` callbacks
(AGENTS.md's Swift 6 rule). It reads the same model files from
`Translations.bundle`.

**What it measures**, on the Mac first, then the TV, with the probe's
525-word article (`texts.js`) and a spike flag that logs the result, as
`-WBPageProbe` did:

- words a second, the first sentence's time and the model's load time, with
  one and with two threads (the A12 has two performance cores);
- the app process's peak memory and what it gives back
  (`phys_footprint`, which the app can read of itself);
- the output against the wasm engine's, sentence by sentence;
- the size it adds to the app;
- a fuzz run: libFuzzer with Address Sanitizer on the Mac build of the same
  C entry point, plain text and HTML, two hours;
- the third-party code it links: each library, its licence, its lines.

**Why the fuzz run and the code count.** The native engine would run page
text through C++ in the app's own process, which holds every profile's
cookies, the Keychain copy and the phone remote's keys. The PDF reader left
CoreGraphics for PDF.js in a sandboxed web view for this reason
([`pdf-parsed-in-app-process`](../bugs/2026-11-15-pdf-parsed-in-app-process.md)),
and Mozilla's 2022 review rejected a native Marian in Firefox over its
dependencies. A crash or a memory ending in the engine would also end the
app, not only the engine's web view.

**Go or no-go.** Go needs every row:

| | Go | No-go |
| --- | --- | --- |
| Build | tvOS device and simulator builds from pinned sources by one script, with any local patch listed, by the end of day 2 | no tvOS build by the end of day 2 |
| Speed on the TV | 100 words a second or more: a 150-word screen in 1.5 s, six times or more the wasm engine | under 60 words a second (between 60 and 100: the owner's call) |
| Output | the same sentences as the wasm engine for at least 95% of the article, the rest read and found no worse | worse output |
| Memory | the app grows by 250 MB or less while translating, and gives back all but 50 MB when the engine stops; no memory ending in 30 minutes of translating with a video page open | a memory ending |
| Fuzzing | two hours with no finding, or findings only in the HTML path, which the app then never calls | a finding in the plain-text path |
| Size | 15 MB or less of native code | more |
| Dependencies | listed with licences, all GPL-3.0-compatible | a licence the app cannot ship |

**How long.** Four working days at most, on a branch of its own
(`spike/native-bergamot`) that is never merged as it is:

1. A native build on the Mac (arm64) translating the article: it proves the
   ruy and Accelerate path and gives a number.
2. The tvOS build, the XCFramework, a run in the simulator.
3. The TV: speed, memory, output.
4. The fuzz run, the size and the code count, and the write-up in
   `docs/research/<date>-native-bergamot.md`.

It runs beside M1 and M2. It needs only the model files (from M1's fetch
script, or the probe's `fetch.sh`) and the probe's article.

**What a no-go wastes.** The build script and a C shim of about 200 lines.
The walker, the queue, the messages, the language detection, the menu, the
model files and every test belong to the web view path, which carries on
as planned. **What a go adds** (M5): the XCFramework in the build (a
`mise run` step and a check phase), the audit of the linked code, the
notices, a TV check, and the engine choice of
[question 5](#the-owners-answers). The walker's band ahead
grows to the whole page.

## Tests and budgets

### Package tests (BrowserCore, Swift Testing)

- `TranslationEngineRouteTests`: each route; every refusal `PDFViewer`'s
  tests hold; the policy text.
- `TranslationModelsTests`: the pinned list reads; every bundled file is in
  it; pairs, direct and through English; a file with a wrong hash refused.
- `TranslationMessageTests`: each field and its size; a message from a
  subframe, another world or an old token dropped.
- `TranslationQueueTests`: on screen before the band ahead, Reader and Read
  Aloud before both, a background tab waiting, cancellation on navigation,
  the word budget, the three-change cap, reduced resource use.
- `PageLanguageTests`: `lang` against the recognizer at 90%, a template's
  `lang="en"` over Turkish text, short text; Read Aloud's existing cases
  still pass through the shared function.
- `TranslationOfferTests`: each row state, in and out of Reader.
- The walker in JavaScriptCore against stand-in elements, as the page
  scripts' rules are tested: blocks, the skip rules, escaping, the reply
  mapping dropping unknown tags, attributes and ids, no node removed, Show
  Original exact.
- `SitePreferences` and `PrivateSiteChoices` with the new key, and records
  without it; `DefaultsBudgetTests` with every site carrying it.

### UI tests and test pages

A new class, `TranslationTests`, and a case in `PageIsolationTests`. The
pages go into `scripts/test-server.py` and
[`test-pages.md`](../test-pages.md) as rows 51 to 51c:

| Row | Page | What it checks |
| --- | --- | --- |
| 51 | `/translate`: an English article with inline links, bold and italics, `title`, `alt` and `placeholder`, a `code` block, a `translate="no"` part, a field with typed text, a long tail below the screen, a 20 ms timer and a muted looping video; `?lang=tr` in Turkish; `?wrong-lang=1` Turkish text under `lang="en"`. It reports the text of chosen nodes, the timer's median and 95th percentile and the video's dropped frames (`getVideoPlaybackQuality`) to `/translate/state` every second | the visible block first and the tail only after a scroll; markup kept; the skips; Show Original exact; the language rule |
| 51a | `/translate-dynamic`: adds a paragraph every 2 s; rewrites one node every second, as a framework's render would | new text translated; the rewritten node left after three changes |
| 51b | `/translate-attack`: before anything runs it wraps `MutationObserver`, `IntersectionObserver`, `DOMParser`, the `Node` setters, `JSON` and the `webkit.messageHandlers` getter, defines custom elements, notes every name on `window`, posts forged replies to guessed handler names, and writes text that looks like markup (`<img src=x onerror=…>`) into a paragraph. It reports `names`, `handlers`, `forged`, `injected`, `attrs`, `styles` and `lang` | all `0`, `lang` unchanged |
| 51c | `/translate` in a private tab | no file under the app's Caches or Preferences names the test host, and nothing in the defaults (as `TabHistoryTests.testPrivateTabLeavesNoSnapshotOnDisk` checks) |

Also in `TranslationTests`: Reader on a translated page and Read Aloud's
language (`Read Aloud: N blocks in tr`), Find on Page counting translated
words, Back to a page from the back-forward cache, Translate Automatically,
and no request from the engine (the test server serves the only page, and
its log must show nothing else).

The site list for the walker, by hand in the simulator and then on the TV:
an English and a Turkish Wikipedia article, a BBC News and a BBC Türkçe
article, YouTube's watch page (comments), Hacker News, Reddit. Each gets
works, partly or broken in the milestone's done entry.

### On the Apple TV

A new [`device-checklist.md`](../device-checklist.md) item, 79, grows with
each milestone:

- M1: the engine host loads and translates the probe's article at the
  probe's speed (12 to 17 words a second), and the log shows no blocked
  request from it.
- M2: on `/translate` from the Mac and on a real article: the times below,
  the timer, the video, Show Original, a relaunch. The screen saver stopped
  a long probe run on 2026-11-16, so the check also covers coming back from
  it: the queue resumes.
- M3: Reader and Read Aloud in Turkish, Find, Translate Automatically, the
  phone's row, a private tab.
- M4: one download over the TV's network, a purge (delete Caches with the
  app stopped), the question again.

### Performance budgets

| Measure | Budget, web view, on the TV | Go line, native, on the TV | How it is measured |
| --- | --- | --- | --- |
| Press to the first translated text, bundled model, engine not started | 4 s or less | 1 s or less | the app's clock from the press to the walker's first "applied"; one diagnostics line per page: `Translation on <page>: en→tr, wasm, first text 2.4 s, on screen 11.8 s (142 words)` |
| Press to the text on screen done (about 150 words) | 15 s or less | 2 s or less | the same line |
| Steady speed | 12 words a second or more | 100 or more | the engine reports words and milliseconds per batch; the line sums them |
| Engine memory | 300 MiB or less for the engine's process (225 MiB measured with a page in it; its own process adds a base) | the app grows by 250 MB or less | the engine page reports its wasm memory's size; one Instruments Activity Monitor sample (the recording stopped after about a second twice on the TV); the app's own `phys_footprint` for native |
| No memory endings | none in 30 minutes of translating with two other tabs open | the same | the app logs every web content process ending with WebKit's reason |
| The page's process | grows by 10 MB or less | the same | an Instruments sample |
| The page's main thread | 20 ms timer, 95th percentile 40 ms or less (25 ms measured on 2026-11-17) | the same | `/translate`'s timer |
| CPU when the queue is empty | the engine idle within 1 s | the same | the engine reports busy and idle; the log line's end |
| A video in the page | no more dropped frames than without translation, over two minutes | the same | `/translate`'s video, `getVideoPlaybackQuality` |
| App size | 48.8 MB more | 15 MB or less more | the build product |

The simulator runs on the Mac's CPU with a JIT, so its times say nothing
about the TV; UI tests check order and correctness, and only the TV checks
the budgets.

## Milestones

Each is one branch through `mise run gate`, checked on the Apple TV and
merged before the next starts (the roadmap's rule), with its done entry in
`docs/roadmap/done/`.

| | What | Estimate | Done when |
| --- | --- | --- | --- |
| M1 | Engine host: `TranslationEngine`, `WebTranslationEngine`, the scheme, the pinned list, `fetch.py`, the bundled Turkish models, the audit, the notices; a test flag that translates a text and logs it (branch `feat/translation-engine`) | 3 days | the package tests; the engine translating in the simulator and on the TV (item 79, M1 part) with no request out |
| T | Dropped (owner, 2026-11-22). The native trial, beside M1 and M2 (`spike/native-bergamot`) | 4 days at most | its research note with the go or no-go table filled in; the owner decides |
| M2 | The walker, the queue, the messages, the language, the menu row, the capsule, Show Original, the strings, DESIGN.md's page menu (`feat/translation-walker`) | 6 days | `TranslationTests` and the attack case pass; the site list recorded; the budgets on the TV |
| M3 | Reader, Read Aloud, Find, Translate Automatically, Translate Into, private tabs, the phone's Page tab (`feat/translation-features`); the phone part means `--e2e` at the gate and the full `e2e` and `e2e-secure` before the merge | 4 days | the tests above; the TV checks for M3 |
| M4 | Other languages (owner, 2026-11-22): downloads, fzstd, pairs through English, Downloaded Languages, the cap (`feat/translation-downloads`) | 3 days | a download on the TV, a purge, the privacy row |
| M5 | Dropped with T. The native engine, if T says go | 6 days | the trial's TV numbers again in the app; the audit of the linked code |

The web view path, M1 to M3, takes about 13 working days, and about 16 with
M4, which the owner wants. The research
note's two weeks did not count the isolation tests, the phone's row and a TV
check per milestone.

The docs each milestone updates: [`engine.md`](../engine.md) (a
Translation section), [`privacy.md`](../privacy.md) (what a page sees of
translation; M4's request), [`storage.md`](../storage.md) (the setting, the
site key, Caches), [`test-pages.md`](../test-pages.md),
[`device-checklist.md`](../device-checklist.md), `DESIGN.md`, `SOURCES.md`,
`THIRD_PARTY_NOTICES.md` and the String Catalog
(`bash scripts/strings-sync.sh`, then the Turkish).

## Risks

| Risk | What it would do | What the plan does about it |
| --- | --- | --- |
| The first screen is too slow on wasm (6 to 17 s measured for 100 to 200 words) | the owner waits on every page | visible part first, the band ahead; the native trial, dropped on 2026-11-22, comes back if the wait bothers in use |
| Memory: a second web content process of about 225 MiB or more, on a TV that already warns with two to four tabs (device checklist 4) | tvOS ends the engine or a tab | the engine starts only on Translate, stops when idle and first at a memory warning; the 30-minute TV soak |
| Pages that render their text again (React, Vue) | translations undone, or work in a loop | text written into the page's own nodes, none removed; the three-change cap; Show Original |
| A page steering the engine's output into markup | elements or handlers in the page | the walker never inserts what the engine wrote, only text; `/translate-attack` |
| Mozilla moves the files again (it moved to v2 collections in 2025) | M4 downloads fail; the build-time fetch fails | the Turkish models are bundled; a moved file fails with a message; `check.py` once a month |
| The tiny Turkish models' quality (COMET 86.55 tr→en, 87.51 en→tr; Google about 90 to 91) | names and rarer senses come out wrong | none here; a larger Turkish model from Mozilla would drop in through the pinned list |
| The screen saver or Home during a long run | the run stops | the queue stays in memory and resumes on return |
| An MPL file marked "Incompatible With Secondary Licenses" | the GPL-3.0 build cannot include it | M1 checks each file before anything ships |
| Native: no tvOS build, a crash or memory ending in the app's process, page text in C++ beside the keys | the app ends; a memory bug reachable from any page | the trial's go or no-go table, the fuzz run, the wasm path kept |
| Turkish strings wrong for a third target language | a bad suffix | one catalog entry per target, never a format string |

## The owner's answers

Answered on 2026-11-22. Each question keeps its options; the answer follows
it.

1. **Which language to translate into.** (a) Always the App Language. (b)
   Its own setting, Translate Into, with Automatic as the App Language.
   (c) The Website Language. *Recommendation: (b)*; it costs one row and
   lets you read English pages in English while the menus stay Turkish.
   **Answer: (b).**
2. **How a translation starts.** (a) Only from the page menu. (b) Also a
   toast on a page in another language, once per page. (c) Also "always
   translate English" for every site, as Firefox offers. *Recommendation:
   (a), plus Translate Automatically per site.* A toast on every foreign
   page is noise on a TV, and (c) can come later.
   **Answer: (a), plus Translate Automatically per site.**
3. **After you translate a page, the site's next pages in that tab.** (a)
   Translated too, until Show Original. (b) Each page waits for Translate.
   *Recommendation: (a)*; on a news site you read several articles in a
   row. **Answer: (a).**
4. **More languages than Turkish and English.** (a) None: the TV never asks
   the network. (b) Downloads on request from Mozilla's CDN (M4). (c) More
   pairs bundled. *Recommendation: (a) now, (b) when you need a third
   language.* M4 is the only part of the plan that sends anything.
   **Answer: (b), downloads on request, so M4 is built with the rest.** The
   one request is the row in [What leaves the TV](#what-leaves-the-tv).
5. **If the native trial says go.** (a) Native only. (b) Native, with the
   web view engine as the fallback when the native one fails to load. (c)
   The web view engine by default, native as a choice. *Recommendation:
   (b)*: the fallback costs little, since both share everything above the
   engine, and it covers a tvOS update that breaks the native build.
   **Answer: none of the three; the web view engine only, with no native
   trial.** Asked whether the web engine is good enough, the owner was told
   it keeps ahead of reading (12 to 17 words a second against about 4)
   and that native code would run page text in the app's own process, as
   the PDF reader no longer does. T and M5 are dropped. Revisit if the
   first screen's wait (first sentence about 2.4 s, 6 to 17 s for 100 to
   200 words) bothers in use.
6. **The row's place and the capsule.** The plan puts Translate after
   Reader (row 3 of 12) and a "Translating" capsule like the reading pill.
   (a) As planned. (b) Translate among the page's offers above Zoom, shown
   only when the page is in another language. *Recommendation: (a)*: the
   row stays where you learned it, as DESIGN.md's menu keeps every row's
   place. **Answer: (a).**

## Not verified

- The revision `1de4a085` was read from the wasm's Remote Settings record;
  that `mozilla/translations` holds it, and that the glue at that Firefox
  revision fits this wasm, are M1's and the trial's first checks.
- The glue's licence header and the "Incompatible With Secondary Licenses"
  question: not read yet.
- Native Bergamot on tvOS or iOS: no source shows a build; the trial is the
  check.
- The engine's memory in a web view of its own: the 225 MiB was measured
  with the probe page in the same process.
- The walker's size (600 to 800 lines) and every estimate in days.
- The Turkish strings: drafts.
- Firefox's walker's line count is the research note's (6,769 at
  `firefox-ios` `82c13be1`, 2026-11-06), not counted again.

## Sources

Read on 2026-11-21:

- Firefox Remote Settings, collections `translations-wasm`,
  `translations-wasm-v2`, `translations-models` and `translations-models-v2`
  (records filtered by `fromLang`, `toLang`, `sourceLanguage` and
  `targetLanguage` for `tr`), and the server root
  (`attachments.base_url`):
  <https://firefox.settings.services.mozilla.com/v1/>.
- Remote Settings permissions (collection dates):
  <https://mozilla.github.io/remote-settings-permissions/>.
- `mozilla/translations`, README and `inference/`:
  <https://github.com/mozilla/translations>.
- `browsermt/bergamot-translator`:
  <https://github.com/browsermt/bergamot-translator>; browser.mt, "Bergamot
  C++ Library" (native build, Accelerate on macOS):
  <https://browser.mt/docs/main/marian-integration.html>.
- translateLocally README (Mac builds, Accelerate, `fix_ruy_build.sh`):
  <https://github.com/XapaJIaMnu/translateLocally>.
- Mozilla Hacks, "Neural Machine Translation Engine for Firefox
  Translations add-on", 2022-06-29 (the native engine dropped after the
  security review):
  <https://hacks.mozilla.org/2022/06/neural-machine-translation-engine-for-firefox-translations-add-on/>.
- `mozilla/firefox-translations`, archived 2023-09-04:
  <https://github.com/mozilla/firefox-translations>;
  `jelmervdl/translatelocally-web-ext`:
  <https://github.com/jelmervdl/translatelocally-web-ext>.
- Firefox for iOS: `firefox-ios/Client/Frontend/Translations/` on `main`
  (<https://github.com/mozilla-mobile/firefox-ios>); release notes 146.0 and
  152.0 (<https://www.firefox.com/en-US/firefox/ios/146.0/releasenotes/>,
  <https://www.firefox.com/firefox/ios/152.0/releasenotes/>).
- Apple's documentation data: `TranslationSession`, `NLLanguageRecognizer`,
  `compression_algorithm` (<https://developer.apple.com/documentation/translation/translationsession>,
  <https://developer.apple.com/documentation/naturallanguage/nllanguagerecognizer>,
  <https://developer.apple.com/documentation/compression/compression_algorithm>).
- fzstd: <https://github.com/101arrowz/fzstd>.

In this repository: the two research notes above and their probe
([`2026-11-16-page-translation-probe/`](../research/2026-11-16-page-translation-probe/));
[`engine.md`](../engine.md) (content worlds, page scripts, Reader, Find on
Page, Dark Pages, PDFs, extension background pages, the app's own
requests); [`privacy.md`](../privacy.md); [`storage.md`](../storage.md);
`DESIGN.md` (The page menu); the bugs linked in
[What a page can see](#what-a-page-can-see).
