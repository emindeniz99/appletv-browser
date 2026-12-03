# The phone's own table: one language per phone

Written 2026-12-03 for the item in the localization follow-ups
([The phone's own table only](../research/2026-12-02-localization-follow-ups.md#the-phones-own-table-only-done)),
before and beside the code on `feat/panel-language-tables`. How the remote
works: [`remote.md`](../remote.md); the pins this builds on:
[`2026-11-16-loader-transport-security.md`](2026-11-16-loader-transport-security.md).

## The problem

The panel's script, `app.js`, held the string tables of all twelve
languages: 1,268,824 bytes. The TV sends it to every phone at every page
load. Neither transport compresses it: the WebSocket's messages are sealed
with secretbox, and the secure transport's stream carries the bytes as they
are (QPACK compresses headers only). So a phone downloaded about 1.3 MB,
of which it used one table of 34 to 62 KB.

What must hold after the change (the brief, 2026-12-03):

- On the secure transport the loader runs no byte it has not pinned. A
  table is data, but it is checked against a pin before it is used.
- A table cannot put markup or script into the page.
- A phone whose language has no table reads English, and English is
  pinned like the rest.

## How to compare

The same criteria as the transport note, plus size: bytes a phone
downloads per page load; bytes in the app and in the TV's memory; how the
pin is checked and what it leaves open; the code it adds on the TV and in
the loader; how the build and `lint:loader` follow.

## Where the pins live

| Option | Phone, per page load | Security | Complexity |
| --- | --- | --- | --- |
| **A. One pin per table in the loader** (`TABLE_SHA512`, a SHA-512 per language beside `PANEL_SHA512`) | The loader grows by 1,953 bytes (twelve hashes and the check); on the public copy the service worker caches it | The same check as the panel's: the table's text must hash to the pin of the language asked for. A fake TV can only send a table the build made, and only the one asked for | Small: one map at build time, one comparison |
| **B. One pin over a manifest** (the panel's hash also covers a list of table hashes the TV sends in each bundle) | The loader stays as it was; every bundle carries the list, about 1.2 KB, at every load | The same guarantee, after one more step: the manifest is parsed and checked before the table is | Medium: a manifest format, built, sent, parsed and checked in order |
| **C. The panel checks its own table** (the hashes compiled into `app.js`) | As A, in the panel instead | The table reaches the page before anything has checked it, and on the TV's own copy the panel has no WebCrypto (plain HTTP) | Medium: hashing in the panel, nacl on HTTP |

The web's own answer for pinning each fetched piece is a hash per piece
in the document that is trusted: Subresource Integrity's `integrity`
attribute, and the `integrity` map of import maps. That is A.

**Chosen: A.** It is the panel's check applied to a second string, so
there is one rule to read and test. B is the runner-up: it keeps the
loader at one pin, which matters only if the pin list grows large or the
loader must not change with a new language; it does neither, since a new
language changes the panel's tables and so the panel's pin anyway.

## How the table reaches the phone

| Option | Phone, per page load | TV | Notes |
| --- | --- | --- | --- |
| **1. Inside the bundle answer** (`{"t":"bundle","lang":"de"}` gets the panel and `strings`, the table's JSON text) | Panel and one table, one round trip as before | Holds every table in memory, 504 KB, where `app.js` held them before | Chosen |
| **2. A message of its own** (`{"t":"strings","lang"}` after the bundle) | The same bytes, two round trips | The same | The panel would start without its words, or wait in a state of its own |
| **3. An HTTP request to the TV** (`GET /strings/de.json`) | The same bytes; cacheable | Serves a file outside the session | The secure page cannot fetch from the TV's plain HTTP origin (mixed content), so it would work in Home mode only |
| **4. One panel per language, built at build time** (Angular's `ng build --localize` way) | About the same: 0.81 MB plus its table | Twelve panels of about 0.82 MB: about 9.8 MB in the app and in the TV's memory, against 1.3 MB; twelve `Bun.build` runs; twelve panel pins | Rejected on app size and memory |

i18next and FormatJS load one JSON table per locale beside the code, and
a Chrome extension's `_locales/<lang>/messages.json` is chosen by the
browser: the same split as 1 and 2. A table sent as data, not as code, is
also what keeps it out of the script the page runs (option 4's tables are
script).

English could stay in the panel, so an English phone gets no table. It
would cost every other phone English's 33,768 bytes, which it never
shows; an English phone downloads the same total either way. So English
is a table like the others, and the panel holds none.

## What was built

- **Build** (`scripts/remote/loader.mts`): `app.js` from the panel without
  any table, each table to `BrowserRemote/Panel/strings/<lang>.json` (the
  JSON on one line), and the loader with `TABLE_SHA512`, the SHA-512 of
  each file's text. The build fails when a sentence of any table is in
  `app.js`, and `lint:loader` when a table differs from a fresh build or
  one is left from a language that is gone.
- **Bundle v2** (`LoaderProtocol.bundleVersion`): the loader asks
  `{"t":"bundle","lang":<language>}`, where the language is
  `pickLanguage` of the phone's over the languages it holds pins for. The
  TV answers with the panel, `lang` and `strings`, the table's text byte
  for byte. A language it has no table for, or none, gets English's.
- **The loader** (`run` in `loader.ts`): on the secure transport the
  panel must match `PANEL_SHA512` and the table the pin of the language it
  asked for; on either transport the table must parse as a table
  (`tableOf`: names to strings or count forms, nothing else, with no
  prototype). Anything else ends the session with the message that the
  page and the TV run different versions. It hands the table to the panel
  as `tvRemote.strings`.
- **The panel** (`strings.ts`): `t` and `known` read that table; the
  English table stays in the source, where `l10n.py` and the tests read
  it, and the bundler leaves it out of `app.js`.

**Text only.** The panel puts strings into the page through React, as
text nodes and attribute values. `PanelStringsTests` fails when a panel
file uses a way around that (`dangerouslySetInnerHTML`, `innerHTML`,
`insertAdjacentHTML`, `document.write`, `DOMParser`, `eval` and the like),
so a string that reads `<img onerror=…>` shows as those characters. The
loader writes its own strings with `textContent`, as before.

**No version 1.** The app is unreleased. In Home mode the TV serves the
loader itself, so the page and the TV are always the same build. On the
secure transport an older public loader already refuses a newer panel by
its pin, and no public loader has been published. So the TV speaks only
bundle v2.

## Sizes

Measured on the files the TV sends (`panel.html`, `app.css`, `app.js` and
the table), before on `main` at `00282b2`, gzip at level 6 for comparison
only.

| Language | Table | A phone gets | gzip |
| --- | ---: | ---: | ---: |
| Before, every language | all twelve in `app.js` | 1,295,870 | 375,215 |
| English | 33,768 | 840,945 | 240,509 |
| Turkish | 37,205 | 844,382 | 241,649 |
| German | 40,268 | 847,445 | 242,008 |
| French | 43,856 | 851,033 | 242,515 |
| Spanish | 41,565 | 848,742 | 242,006 |
| Italian | 40,578 | 847,755 | 241,957 |
| Portuguese (Brazil) | 40,115 | 847,292 | 242,095 |
| Dutch | 39,348 | 846,525 | 241,747 |
| Russian | 61,768 | 868,945 | 244,337 |
| Japanese | 47,495 | 854,672 | 242,279 |
| Korean | 42,525 | 849,702 | 241,962 |
| Chinese (Simplified) | 35,488 | 842,665 | 241,682 |

`app.js` went from 1,268,824 to 780,131 bytes; with `panel.html` and
`app.css` the panel is 807,177 bytes for every phone. The loader grew from
61,437 to 63,390 bytes. A new language adds its table to the app and a pin
to the loader, and nothing to a phone that does not read it.

## Not verified

On a real iPhone and the Apple TV. The simulator, a WKWebView on the Mac
(`e2e-secure`) and the protocol check (`e2e`) carry it. A tampered table
on the secure transport is refused in the unit tests
(`loader-pairing.test.mts`); no end-to-end check plays a fake TV that
sends one.
