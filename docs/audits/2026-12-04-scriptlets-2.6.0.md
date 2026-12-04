# Audit: AdGuard Scriptlets 2.5.1 to 2.6.0, 2026-12-04

Read before moving the vendored `scriptlets.corelibs.json` from 2.5.1 to
2.6.0 (npm `@adguard/scriptlets`, released 2026-11-13, so past the
seven-day rule). The first audit
([`2026-11-07-safariconverterlib.md`](2026-11-07-safariconverterlib.md))
searched 2.5.1 for network calls and `eval`. This one reads every line
that changed between the two versions, in the file we ship and in the
source behind it. The questions: does any scriptlet send, load or
evaluate something new; does any read or write storage, cookies or
messages in a new way; and can any rule do more than before through the
`ScriptletTrust` gate.

| What | Revision | Lines read | Verdict |
| --- | --- | --- | --- |
| `dist/scriptlets.corelibs.json`, the file we ship | 2.5.1 to 2.6.0 | the 35 of 101 scriptlets that changed, whole (the other 66 are byte for byte the same) | Pass |
| Source, `src/` | `v2.5.1` (`920b923`) to `v2.6.0` (`9e2bdc7`), 15 commits | 53 files, +4,030 −1,188, every line | Pass |
| `CHANGELOG.md` | the 2.6.0 entry | all | Its "Security" section is empty |
| GitHub security advisories | repository and global advisory database, 2026-12-04 | none | none |

Verdict: **pass**, no blocking finding. The update keeps the file byte for
byte; there was no local change in it to carry.

## How it was fetched

From the npm registry into a scratch folder on the external disk, as the
vendored [`README.md`](../../Browser/Resources/AdGuard/README.md) says:

| Package | Tarball SHA-256 | `dist.integrity` (matched) | File committed, SHA-256 |
| --- | --- | --- | --- |
| `@adguard/scriptlets` 2.6.0 | `c602c8bfe58df4b96b2c2d3d740e66446d0969a932584712e16daac62aba43fc` | `sha512-XPvhyooHC3MqQG7NZS/NZYHnneAFHGnmxo5KxK3ec1AJHHCrODZ4fjhFDqSC22aKyDTqJBQ0E0I2r2SSb+Vi2g==` | `3dd0edf57584801cef2992c21feaf9ba3a7b6c7500b5dbac510369553f98fb27` |
| `@adguard/scriptlets` 2.5.1, fetched again | `347c98bb6557e982ab2a4427a620446727b850dd286e1f98b7b27d7afd0ba12f` (the first audit's) | `sha512-008B4qm6…HqjzA==` | `5c76ecdb…5c0184`, the file we had, byte for byte |

- 2.6.0 was published on 2026-11-13 08:44:56 UTC by "GitHub Actions"
  through npm's trusted publishing. The registry entry has signatures but
  no provenance attestation.
- `package/LICENSE` is the same file as 2.5.1's (GPL-3.0).
- Nothing in the package ran. There is no install script to run, since
  nothing was installed. To read the minified functions, a script of ours
  (Python with `-I`) split the JSON into one file per scriptlet, and Bun's
  transpiler printed each function again with line breaks. The transpiler
  parses code and does not run it.

## Does the published file match the source?

**Not proven byte for byte.** The npm package ships only `dist/`, without
`src/` or the build scripts, and the tag does not commit a built file. A
rebuild would run AdGuard's build: `pnpm install` of its development
dependencies, then rollup, babel and tsx. This audit runs no third-party
code, so it did not rebuild. What was checked instead:

- Each of the 35 changed scriptlets has a change between the tags, in its
  own source file or in a helper it injects. The other 66 are unchanged
  in the file. None of them injects a helper whose body changed.
  `abort-current-inline-script` changed only in a doc comment, and its
  built function is the same.
- The places that matter for this audit were compared line by line with
  the source: the forged request of `json-prune-xhr-response`,
  `href-sanitizer`'s protocol check and its write of `href`, and the click
  helpers of `trusted-click-element`.
- No line added to the built file has a network call, an `eval`, a
  `Function` constructor or a storage call that the source lacks.

## What changed in what we ship

The 35 scriptlets, by the change that reached them:

- **Shared helpers only** (15): `abort-on-stack-trace`, `m3u-prune`,
  `prevent-canvas`, `prevent-fetch`, `prevent-requestAnimationFrame`,
  `prevent-setInterval`, `prevent-setTimeout`, `prevent-window-open`,
  `prevent-xhr`, `set-local-storage-item`, `set-session-storage-item`,
  `trusted-prevent-xhr`, `trusted-replace-fetch-response`,
  `trusted-replace-xhr-response` and `xml-prune`. `isValidStrPattern` now
  checks a pattern by calling `toRegExp`, so a pattern with flags that does
  not compile (`/foo(/i`) is rejected instead of throwing later.
  `escapeRegExp` is no longer injected. `prevent-fetch` and
  `trusted-replace-fetch-response`, like the two fetch scriptlets below,
  turn a `URL` object passed to `fetch` into its `href` before matching.
  `xml-prune` rejects `xpath(` without its closing parenthesis instead of
  dropping the last character.
- **XMLHttpRequest** (2): `json-prune-xhr-response` and
  `trusted-json-set-xhr-response` now share one helper,
  `interceptXhrResponses`.
- **fetch and `Response.prototype.json`** (3): `json-prune-fetch-response`,
  `trusted-json-set-fetch-response` and `json-prune`.
- **Method interception** (7): `call-nothrow`, `evaldata-prune` (logging
  only), `trusted-json-set`, `trusted-prune-inbound-object`,
  `trusted-replace-argument`, `trusted-replace-outbound-text` and
  `trusted-suppress-native-method`. A matched stack trace is read in the
  wrapper the page calls; errors the page throws no longer escape; the
  intercepted method is called once, never again after it threw.
  `trusted-json-set` modifies the value a native promise resolves to
  instead of the promise.
- **DOM** (7): `set-attr`, `trusted-set-attr`, `remove-attr`,
  `remove-class`, `hide-in-shadow-dom`, `remove-in-shadow-dom` and
  `href-sanitizer`. Selectors and attribute names are checked once; an
  element is changed and counted only when its value differs, which ends
  the mutation loops between rules; the DOM observer reconnects after an
  error.
- **`trusted-click-element`** (1): `xpath()` selectors, selector lists
  split with commas inside `:is()`, strings and escapes taken into
  account, and the `isTrusted` spoof narrowed (finding 2).

### What each change could reach

Counted in the reformatted functions, before and after, for every changed
scriptlet:

| Searched for | Result |
| --- | --- |
| `fetch(`, `XMLHttpRequest`, `sendBeacon`, `WebSocket`, `EventSource`, `RTCPeerConnection` | No new destination. `XMLHttpRequest` appears 7 to 16 times in the two XHR scriptlets because the shared helper hooks four more prototype methods (`setRequestHeader`, `getResponseHeader`, `getAllResponseHeaders`, `abort`); the forged request still goes to the page's own URL (finding 3) |
| `new Image`, `createElement` of `img`, `script`, `iframe`, `link`, `.src =`, `import(` | none, before or after |
| `eval`, `Function(`, `setTimeout` or `setInterval` with a string | none added. `evaldata-prune` wraps `eval` as before; the new timers (`href-sanitizer`'s next pass, the XHR events) take functions |
| `postMessage`, `indexedDB`, `caches` | none |
| `document.cookie`, `localStorage`, `sessionStorage` | `trusted-click-element` reads cookies and `localStorage` for `extraMatch`, as before. Six scriptlets name `Storage.prototype`, to hook a method (finding 4), never to read or write an item |
| `location` writes, `window.open` | none added |
| `document.evaluate` | new in `trusted-click-element` (finding 6); `xml-prune` as before |

## Findings, ranked

None blocks the update.

1. **Low, privacy: two markers a page can read.** In 2.5.1
   `trusted-click-element` set `EventTarget.prototype[Symbol.for('adg-spoof-click-isTrusted')]`
   to `true`. In 2.6.0 the same property holds a frozen object with five
   functions the page can call, `spoofAllEvents()` among them.
   `href-sanitizer`, which is not a trusted scriptlet, now puts
   `Symbol.for('adguard.href-sanitizer.writes')` on every link it rewrote.
   A page that reads either knows that a rule of that kind ran for it. It
   could tell before: the scriptlets' hooks (`fetch`, `JSON.parse` and the
   rest) are proxies a page can detect. Calling the functions changes only
   how the page's own listeners see the page's own events. Accepted.
2. **Info, narrower than before: `isTrusted` spoofing.** In 2.5.1 one
   `trusted-click-element` rule made every untrusted click-related event
   report `isTrusted: true` to listeners added after it: the scriptlet's
   clicks, the page's own synthetic clicks, and the clicks our pointer
   script dispatches ([`engine.md`](../engine.md), every event the
   browser's scripts send is untrusted). That broke pages' pop-up guards
   (AdGuard's issue #582). 2.6.0 spoofs only the scriptlet's own clicks and
   the click a label forwards from one. The old behaviour is now opt-in,
   `isTrusted:all` in `extraMatch`, for the whole page until it reloads.
   It exists only in `trusted-click-element`, so only lists
   `ScriptletTrust` lets through can turn it on. Clicks WebKit makes for
   Trusted Clicks are trusted and pass unchanged.
3. **Info, fewer requests than before.** A forged `fetch` that failed was
   sent again as the page's own request, so a POST could go out twice;
   2.6.0 sends it once and hands the page the rejection. The XHR helper
   sends once too, opens the forged request with every argument of the
   page's `open()` (2.5.1 dropped `user` and `password`, and sent a request
   opened without the `async` argument synchronously), and copies
   `withCredentials` and the headers the page set, as before. Same address, same method and body, the
   credentials the page itself gave.
4. **Info: storage methods hooked on `Storage.prototype`.**
   `call-nothrow` (not trusted) and five `trusted-` scriptlets replace a
   method of `localStorage` or `sessionStorage` on `Storage.prototype` and
   act only on calls whose `this` is the storage the rule names. AdGuard
   changed it because assigning `localStorage.setItem` stores an item named
   `setItem` in Firefox; whether 2.5.1 did the same in WebKit was not
   checked. The new code reads and writes no item.
5. **Info, a wider reach for two DOM scriptlets.** `hide-in-shadow-dom`
   and `remove-in-shadow-dom` (not trusted) now take a `baseSelector` that
   matches a container as the shadow hosts inside it. A rule can hide or
   remove elements it missed before, on the sites it names. The same kind
   of action as before.
6. **Info: XPath on page changes.** `trusted-click-element` evaluates an
   `xpath()` selector with `document.evaluate` on each DOM change until the
   element is found or the observer times out (10 s by default). The
   expression is checked once against an empty document of its own. XPath
   1.0 has no function that loads a document. The cost is CPU, and only a
   trusted rule pays it.
7. **Checked, unchanged: `href-sanitizer` writes only `http:` and
   `https:` addresses.** The rewrite is larger (relative addresses resolve
   against the document's base URL, up to 10 nested redirects at once, a
   link it already points to is left alone), and every write still passes
   `getValidHref`, which refuses any other scheme. The built file has the
   same check.

## `ScriptletTrust` and the names

- The names of all 101 entries are the same as in 2.5.1: no scriptlet and
  no alias was added or removed. So `ScriptletTrust` judges every rule as
  before, and `ScriptletNames` writes every call under the same name.
  `ScriptletTrustTests` checks every trusted name in the bundled file.
- The new powers are in trusted scriptlets: `xpath()` and `isTrusted:all`
  in `trusted-click-element`, promise values in `trusted-json-set`. They
  run where `trusted-` rules already run: uBlock Origin's lists, AdGuard's
  fully trusted ones, My Filters typed on the TV, and a list added by
  address after Allow.
- The non-trusted scriptlets gained no new action. Finding 5 is the one
  that reaches further, with the action it had.
- `google-ima3-dai` did not change; the app still leaves it out.

## Our lists

**Nothing converts differently.** The converter uses the library only for
the names of scriptlets (`ScriptletNames`, and `known` in the engine's
reading), and the names did not change. The default lists, fetched on
2026-12-04 by `mise run blocklists` with 2.6.0 in place (6 groups, 358,684
rules), went through `rule-dump` once with each library. The records of
every rule were the same, byte for byte, in all six groups:

| Group | WebKit rules | Advanced rules | Scriptlet calls | Library has the name | Skipped, name unknown | Exceptions |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| ads | 113,614 | 22,472 | 15,417 | 14,736 | 681 | 49 |
| privacy | 62,801 | 785 | 680 | 637 | 43 | 5 |
| privacy-2 | 121,300 | 969 | 780 | 764 | 16 | 6 |
| badware | 6,208 | 438 | 325 | 308 | 17 | 5 |
| annoyances | 19,680 | 3,990 | 2,827 | 2,810 | 17 | 5 |
| hosts | 35,081 | 400 | 302 | 286 | 16 | 5 |

The same numbers under 2.5.1 and 2.6.0: 20,331 scriptlet calls reach the
advanced rules, 19,541 of them under a name the library has. uBlock
Unbreak is in every group, so its calls are counted six times.

What changes is how some calls behave on the page, not whether they
convert:

- **`xpath()` in `trusted-click-element`: no rule uses it yet.** None of
  the 40 distinct `trusted-click-element` calls in the six groups has
  `xpath(`, and neither do the 1,866 lines that call it in AdGuard's
  Safari lists 1, 7, 9, 14 and 18 to 22, fetched the same day. The 49 lines with
  `xpath(` in the ads group are uBlock's procedural `:xpath()` hiding
  rules, which Extended CSS handles, not scriptlets. When a list starts
  using it, 2.5.1 would have passed `xpath(…)` to `querySelector`, which
  throws, and the rule would have clicked nothing.
- **Selector lists:** 2.6.0 no longer splits at a comma inside `:is()`,
  brackets, quotes or after a backslash. None of the 40 calls is split
  differently.
- **`isTrusted:all`:** no rule in these lists or in AdGuard's sets it.

How: `mise run build:tools`, then for each group and each library
`rule-dump --group group-<name>.txt --library <scriptlets.corelibs.json>
--out <name>-<version>.jsonl`, over the group texts in
`$BLOCKLIST_WORK/lists`; the `.jsonl` files compared with `cmp`. The
counts are the converted lines (`out`) whose `marker` is `scriptlet`, not
exceptions, with `inAdvanced` true, split by the engine reading's
`known`.

On the TV nothing is converted again: the converter's output format
carries the converter's version, not the library's, and the names it
writes are the same.

## Tests with 2.6.0 in place

- Package tests, `mise run test:only -- 'Scriptlet|AdvancedRules|SafariListConverter|CSSAddress|ConverterInput|BlocklistConversion|TrustedListRules'`:
  63 tests in 10 suites passed, none skipped (`ScriptletTrustTests`,
  `ScriptletArgumentTests` and `ScriptletNamesTests` among them).
- UI tests in a tvOS simulator, Debug, `mise run ui:only`:
  `PageIsolationTests` (22), `RuleGuardTests` (5) and the six blocking
  cases of `PlaybackHardening` (the C55 redirect tests and the C25 blocked
  page tests) passed.
- `mise run lint` and a Debug simulator build passed.

Not checked: a page on the TV, and any rule using `xpath()` or
`isTrusted:all`, since no list we ship has one.
