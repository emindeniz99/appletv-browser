# Audit: AdGuard Extra 1.1.38 to 1.1.41, 2026-12-04

AdGuard Extra is not in the app. Settings > General > Userscripts lists
it, and installing it fetches it from AdGuard's server through the install
sheet, which says whether the file is the one we reviewed
(`CuratedUserscript.reviewedSHA256`, [`SOURCES.md`](../SOURCES.md)). The
server now serves 1.1.41, so every install since 2026-11-19 has shown "Not
the file we reviewed". This audit reads what changed, to decide whether
1.1.41 can be the reviewed file.

The questions: does 1.1.41 reach anything 1.1.38 did not (hosts, grants,
storage, cookies, messages to the app, code built from strings), and what
is the 61% it grew by.

| What | Result |
| --- | --- |
| Metadata block | Same as 1.1.38 apart from `@version` |
| Grants and `@connect` | Same: `unsafeWindow`, `GM_xmlhttpRequest`, `@connect gql.twitch.tv` |
| Network calls | Same places as 1.1.38; nothing new sends a request |
| `eval`, `Function`, string timers, `import()` | None of its own |
| Storage, cookies, `postMessage`, messages to the app | Same as 1.1.38 |
| The 61% | 82% of it is a list of 15,581 host names for a bundled library, tinyShield |

Verdict: **trust 1.1.41.** No finding blocks it. The reviewed hash moves to
1.1.41.

## The file

| Version | Fetched | Last-Modified | Bytes | SHA-256 |
| --- | --- | --- | --- | --- |
| 1.1.38 | 2026-11-07 | 2026-09-03 | 575,311 | `5e7ac8219ba8de61bbadc0973e8d7d88fce7f4c75ef02161d03047a4536efe1d` |
| 1.1.41 | 2026-12-04 | 2026-11-19 | 923,929 | `28ed470a8031b04dc058092f05b5c0dd038b23e2240ac17214c1b00dfd9b69e7` |

- 1.1.41 came from the address the app uses,
  `https://userscripts.adtidy.org/release/adguard-extra/1.0/adguard-extra.user.js`,
  into a downloads folder outside the repository. Its hash matches the one
  the tracked-sources check recorded the same morning
  ([`research/2026-12-04-tracked-sources.md`](../research/2026-12-04-tracked-sources.md)).
  The file is plain UTF-8 with no byte-order mark or carriage returns, so
  the install sheet's hash of the decoded text is the file's hash.
- The address has no version in it and serves only the current file.
  1.1.38 is the copy the first review fetched on 2026-11-07 and kept
  outside the repository; its SHA-256 is the `reviewedSHA256` in the code.
- Last-Modified is 15 days old, past the seven-day rule.

## How it was read

Nothing in the file ran. The scripts beside this note
([`2026-12-04-adguard-extra-1.1.41/`](2026-12-04-adguard-extra-1.1.41/))
only parse text:

1. `meta.py` compares the two metadata blocks.
2. `deobf.py` undoes javascript-obfuscator's string arrays in Python: it
   decodes each array, rotates it until the array's own checksum
   expression equals its target (the expression is parsed with `ast`, and
   only numbers, `+ - * /` and array lookups are evaluated), and replaces
   each `decoder(0x..)` call with its string. 1.1.41 has 79 arrays; all 79
   rotations were found and every one of the 8,729 decoder calls resolved
   to a literal index. None is called with a computed index.
3. `pretty.ts` prints the decoded file again with line breaks through
   Bun's transpiler, which parses and prints and does not run code.
4. `chunks.py` splits both builds into top-level statements, drops the
   obfuscator's machinery (arrays, decoders, rotators, aliases), renames
   every `_0x..` name to one placeholder, and compares the two sets:
   116 statements are the same in both, 47 of 1.1.38's changed, and 124
   of 1.1.41's are not in 1.1.38. 44 of the changed ones pair with a
   1.1.41 statement; the other three (two site modules and the entry
   point) were rewritten whole.
5. `pairdiff.py` pairs each changed statement with its counterpart and
   diffs the pair. Every changed pair and every new statement was read.
6. `surface.py` lists every place in both builds that could reach outside
   the page or the app (the patterns are in the script) and marks the
   lines that are new in 1.1.41.

The readable parts (the Twitch module, about 52 KB, and the new tinyShield
code) were read as published. The Twitch module is the same as 1.1.38's
apart from two renamed helpers.

## Where the 348,618 new bytes are

| Part of the file | 1.1.38 | 1.1.41 | Change |
| --- | --- | --- | --- |
| Metadata block | 25,010 | 25,010 | 0 |
| Third-party notices comment | none | 2,134 | +2,134 |
| Obfuscated core and helpers | 290,937 | 315,588 | +24,651 |
| Readable Twitch module | 51,712 | 51,718 | +6 |
| Obfuscated site modules | 207,653 | 216,988 | +9,335 |
| tinyShield, readable | none | 18,418 | +18,418 |
| tinyShield's host list | none | 284,180 | +284,180 |
| Obfuscated tail (tinyShield's wiring) | none | 9,894 | +9,894 |

So the growth is:

- **A bundled library, tinyShield** (`@filteringdev/tinyshield-lib`
  4.0.4, MPL-2.0, from FilteringDev, with AdGuard as a contributor), which
  defuses the Ad-Shield anti-adblock, and its host list
  (`@filteringdev/tinyshield-domain-collection` 0.0.28, MIT): 315 KB, 90%
  of the growth. The file's new notices comment names both.
- **A rewrite of how the modules patch the page**, about 25 KB: patches
  now go through a proxy that hides itself from `toString`, and helpers
  for Firefox's sandbox (`exportFunction`, `wrappedJSObject`) were added.
- **One new site module**, Yandex Translate (two hosts), about 8.5 KB.
  The site entries go from 58 to 59 (186 to 188 hosts, 10 of them in the
  "problematic" group in both).

## What is new, read

### tinyShield

The readable code was compared with the npm package's `dist` (tarball
integrity matched the registry's `sha512-5JZTsk3s…nZymQ==`). It is the
same code after Babel's rewriting of default parameters, class fields and
`??`; one unused helper (`SafeRegExpTest`) is left out. What it does, on a
page whose host or a parent domain is in its list:

- Wraps the window's `Function.prototype.toString`, `Map.prototype.get`
  and `set`, `WeakMap.prototype.set`, `setTimeout` and `setInterval`.
- `Map.get`, `Map.set` and `WeakMap.set` throw when their arguments look
  like Ad-Shield's code or ad inventory (fixed regular expressions, with
  budgets that cap the work per call); `setTimeout` and `setInterval`
  drop a callback whose source matches Ad-Shield's timer. `toString`
  answers native source for functions named `toString`, `get` and `set`.
- Logs what it stopped with `console.debug` and `console.warn`.

It sends nothing, stores nothing and builds no code from strings. One of
its patterns contains Ad-Shield's error-report address: it is a regular
expression it tests page code against, not a request.

The host list is a `\n`-separated string, split into a `Set` on every page
load to decide whether tinyShield runs (a host matches when it or any
parent domain is listed). It is the package's `full.json` (15,582 names)
with one name removed, `vercel.app`, so AdGuard took out the one entry
that would have covered every site hosted there. No entry lacks a dot or
is a bare public suffix such as `github.io` or `co.uk`; the largest
well-known site in it is `yahoo.com`. The names were compared as a set
with the package and searched for broad suffixes, not read one by one.

### The patching rewrite

Modules that replaced page functions directly (`fetch`, `JSON.parse`,
`Object.values`, `Promise`, `Function`, `XMLHttpRequest.prototype.open`
and `getResponseHeader`, `innerHTML`'s setter, `attachShadow`, the
`contentWindow` getter) now do it through `createNativeProxy`, which keeps
a page from spotting the patch through `toString`, inside `try` blocks.
The callbacks they hand the page pass through `exportFunctionToPage` and
`createPageObject`. These use Firefox's `exportFunction` only when it
exists and the script is not running in the page's own window:

```js
if (!isPageWindow && typeof exportFunction === "function" && exportFunction !== unsafeWindow.exportFunction) return exportFunction;
```

(a local name replaced for reading). In this app `exportFunction` is the
runtime's stand-in that returns what it is given
(`UserscriptRuntime.swift`), so both helpers reduce to the plain path they
take on Safari: the original function, and a plain object copy.

### Yandex Translate

On `translate.yandex.ru` and `.com` the new module drops the ad fields
from JSON the page parses (in every frame it can reach), wraps the page's
`Function`, `fetch` and `XMLHttpRequest`'s `getResponseHeader`,
`responseText` and `response`, and for the addresses of Yandex's
anti-adblock check (a fixed script on `static-mon.yandex.net` and
`/_crpd/` paths named in the page's inline scripts) answers with a
response it makes itself: status 200 and 50,000 random characters. When
the page then compiles that text with `Function`, the wrapper hands back a
stand-in whose `init` reports "not blocked"; every other `Function` call
goes to the page's own. The module makes no request and builds no code.

### Other changes

- A film site's module (one of the ten "problematic" entries) now guards
  more DOM setters (`innerHTML`, `outerHTML`, `textContent`, `innerText`,
  `outerText`, `replaceChildren`) and the frame getters, so the site's
  anti-adblock cannot blank the page, and hides a notice in Arabic about
  ad blocking.
- The AdSense module also answers `getComputedStyle` for ad slots so they
  look filled.
- Yandex Mail's module looks for its ad block under a second selector.
- Every `querySelectorAll(...).forEach` became `[...list].forEach` (for
  Firefox's wrapped lists), and one module gained a `null` check. The
  other changed statements differ only in renamed helpers.
- The entry point now runs tinyShield in a `finally` after the site
  module, so a module that throws does not stop it.

## What could reach outside, both versions

`surface.py` counted every pattern in both builds; the lines new in
1.1.41 are the ones above.

| Pattern | 1.1.38 | 1.1.41 | New lines in 1.1.41 |
| --- | --- | --- | --- |
| `GM_xmlhttpRequest` / `GM.xmlHttpRequest` | 4 | 4 | none (Twitch, unchanged) |
| `fetch` | 16 | 19 | Yandex Translate's wrapper and its test for the check's script; tinyShield's pattern text |
| `XMLHttpRequest` | 12 | 10 | the rewritten wrappers |
| `.open(` / `.send(` | 1 / 1 | 1 / 1 | none (Twitch's synchronous read of its worker's blob) |
| `WebSocket`, `EventSource`, `sendBeacon`, `new Image` | 0 | 0 | none |
| `createElement` | 6 | 6 | none |
| `import(`, `eval`, string timers | 0 | 0 | none |
| `Function` | 10 | 16 | wrappers of the page's `Function` and `toString`, none that builds code |
| `Worker`, `createObjectURL` | 6, 1 | 6, 1 | none (Twitch) |
| `localStorage` | 1 | 1 | none (Twitch reads a device id) |
| `sessionStorage`, `indexedDB`, `document.cookie` | 0 | 0 | none (one regular expression contains the word `cookie`) |
| `postMessage` | 10 | 10 | none (Twitch and its worker) |
| `webkit.messageHandlers` | 0 | 0 | none |
| Literal `http(s)://` addresses | 25 | 25 | none |
| `console` | 7 | 14 | tinyShield's logging |

No string is split to hide an API name except `"MutationOb" + "server"`
and `"DOMExcepti" + "on"`.

## How it runs here

AdGuard Extra grants `GM_xmlhttpRequest`, so by default the app runs it
in a content world of its own, where `unsafeWindow` is that world's window
with a read-only view of the page's variables
([`engine.md`](../engine.md#userscripts)). Reading `UserscriptRuntime`
shows what that means for 1.1.41: `unsafeWindow.Function`, `.Map` and the
other built-ins are the script's own world's, so tinyShield's patches and
the modules' patches of page built-ins land in the script's world and do
not change the page. DOM work (hiding and removing elements, the
`MutationObserver`s) reaches the page as before. This was read, not run.

With Run Among the Page's Scripts on, which the user has to choose on the
TV, everything above applies to the page itself, and the page can use the
script's `GM_xmlhttpRequest`, which still reaches only `gql.twitch.tv`
without asking: the same as with 1.1.38.

## Findings

Ranked; none blocks.

1. **Low: built-in patches on 15,581 more domains.** tinyShield wraps
   six built-ins on every listed site and its subdomains, where 1.1.38 ran
   site code on 188 hosts. In the default world this changes nothing on
   the page; with Run Among the Page's Scripts on, a page whose code looks
   like Ad-Shield's gets errors from `Map` and `WeakMap`, which can break
   it. No new reach.
2. **Low: more work on every page.** The script matches `*://*/*` and runs
   at document start in every frame, as before, but is 61% larger, and
   each load now turns a 284 KB string into a 15,581-entry `Set`. Not
   measured on the TV.
3. **Info: hidden patches.** The modules' patches now answer `toString`
   with native source, so a page cannot tell them apart from the
   originals. Matters only in the page's world.
4. **Info: made-up responses on Yandex Translate.** Local fakes for the
   anti-adblock check's script; nothing is sent.
5. **Info: console output.** tinyShield logs the arguments it stopped to
   the page's console. The app reports only a userscript's thrown errors
   to the diagnostics log, so none of this reaches it.

## Licence

The file now names two licences, for the bundled parts only: MPL-2.0 for
tinyShield and MIT for its host list. AdGuard's own code in it still has
none, so the app still does not ship the file and keeps installing it
from AdGuard's server.

## What could not be read

- The obfuscated code's local names are random. What each function does
  was read from its body and how it is called, not from names.
- The 116 top-level statements that are the same as 1.1.38's after
  renaming were not read again; the first review read them.
- The decoding is static. The arrays' own checksums confirm each rotation
  and every call resolved, but nothing proves the browser would decode the
  same strings, short of running the file.
- tinyShield was compared with its npm package's compiled `dist`, not with
  the GitHub source or a rebuild, and Babel's output differs in form, so
  the match is by reading, not byte for byte.
- Nothing was run in a browser, the simulator or the TV. That the patches
  stay in the script's own world is from reading the runtime.

## Reproduce

With the two files in `old/` and `new/` outside the repository and a work
folder `w/`:

```sh
A=docs/audits/2026-12-04-adguard-extra-1.1.41
python3 -I $A/meta.py old/adguard-extra.user.js new/adguard-extra.user.js
python3 -I $A/deobf.py old/adguard-extra.user.js w/deobf-old.js
python3 -I $A/deobf.py new/adguard-extra.user.js w/deobf-new.js
bun $A/pretty.ts w/deobf-old.js w/pretty-old.js
bun $A/pretty.ts w/deobf-new.js w/pretty-new.js
python3 -I $A/chunks.py w/pretty-old.js w/pretty-new.js w/cmp
python3 -I $A/pairdiff.py w/cmp
python3 -I $A/surface.py w/pretty-old.js w/pretty-new.js w/surface.txt
```
