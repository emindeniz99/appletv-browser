# Audit: SafariConverterLib and its dependencies, 2026-11-07

Read before linking AdGuard's converter into the app (owner's option A) and
before using its filter engine for the advanced rules. Every line in scope
was read. The question was what the code does besides text processing:
network, files, processes, dynamic loading, unsafe pointers, and crashes or
hangs that a filter list from the internet could trigger.

| Package | Revision | Licence | Lines read | Verdict |
| --- | --- | --- | --- | --- |
| [AdguardTeam/SafariConverterLib](https://github.com/AdguardTeam/SafariConverterLib), targets `ContentBlockerConverter` and `FilterEngine`, the `GenerateVersion` plugin and `Package.swift` | `1cfdcaf` (v4.3.1) | GPL-3.0 | 5,582 + 2,982 + 111 + 78 | Pass, with three crashes that we filter out before they reach it (below) |
| SafariConverterLib, the whole diff from v4.3.1 to v4.3.2 ([below](#v432-2026-11-21)) | `175c4b8` (v4.3.2) | GPL-3.0 | 9 files, +502 −4 | Pass; closes the CSS loads GHSA-m8p4-xghg-8g4c names |
| SafariConverterLib, the whole diff from v4.3.2 to v4.3.3 ([below](#v433-2026-12-16)) | `a62146d` (v4.3.3) | GPL-3.0 | 7 files, `Sources` unchanged | Pass; only the versions it reports move |
| SafariConverterLib, the whole diff from v4.3.3 to v4.3.4 ([below](#v434-2026-12-17)) | `44a3ba4` (v4.3.4) | GPL-3.0 | 7 files, +150 −17 | Pass, with a third local change: its new escaping doubles the backslashes of Adblock Plus snippet arguments for our parser |
| [gumob/PunycodeSwift](https://github.com/futamura/PunycodeSwift) | `30a462b` (3.0.0) | MIT | 386 | Pass with notes |
| [ameshkov/swift-psl](https://github.com/ameshkov/swift-psl) | `c370fb7` (v1.1.193) | MIT; its data is from the Public Suffix List, MPL-2.0 | 892 | Pass |
| [@adguard/scriptlets](https://www.npmjs.com/package/@adguard/scriptlets) `dist/scriptlets.corelibs.json` | 2.5.1 | GPL-3.0 | read for network and `eval` use | Pass, one scriptlet left out |
| [@adguard/extended-css](https://www.npmjs.com/package/@adguard/extended-css) `dist/extended-css.min.js` | 2.3.0 | GPL-3.0 | read for network and `eval` use | Pass |

How it is linked: the two targets are copied unchanged into
[`Vendor/SafariConverterLib`](../../Vendor/SafariConverterLib/README.md), with
a package manifest of ours and a hand-written `ContentBlockerConverterVersion.swift`
in place of the `GenerateVersion` plugin, which Xcode refuses to run until
someone trusts it. PunycodeSwift and swift-psl have no plugins and stay
SwiftPM dependencies at exact versions. A new upstream revision comes in with
`scripts/vendor/update-safariconverter.sh`, which copies the sources, prints
what changed and commits nothing; its diff gets read to this standard and
recorded here or in a new audit.

Not linked and not in scope: SafariConverterLib's `CommandLineWrapper` (read
only to reproduce its options), `FileLockTester`, its tests, and
swift-argument-parser, which SwiftPM resolves because the package lists it
but which no linked target uses.

## What each one does

- **ContentBlockerConverter** turns Adblock Plus, uBlock Origin and AdGuard
  rules into WebKit content rule list JSON, and returns the rules WebKit
  cannot express ("advanced rules": scriptlets, extended CSS, CSS
  injection, raw JavaScript) as text. Pure text processing. It uses
  PunycodeSwift for internationalised domains and swift-psl for
  `example.*` domains.
- **FilterEngine** builds an index over the advanced rules and returns the
  ones that apply to a page URL. It writes the rules to a binary file and
  reads them back from it lazily (`FilterRuleStorage`), so it needs a
  writable folder. `WebExtension` wraps it with a lock file and a meta file
  for sharing between an app and a Safari extension; we do not use that
  layer.
- **GenerateVersion** (build plugin, runs on the Mac at build time) reads
  `CHANGELOG.md` and `Extension/package.json` and writes one Swift file with
  the version. It runs `/usr/bin/true` and nothing else.
- **PunycodeSwift** is arithmetic on strings.
- **swift-psl** answers "what is the registrable domain of this host" from
  three binary tries built from the Public Suffix List. Between v1.1.43 (the
  converter's own `Package.resolved`) and v1.1.193 only the three data files
  and `version.txt` changed.

## Nothing found

No network access, no process spawning, no `dlopen`/`dlsym`, no
`@_silgen_name`, no Objective-C runtime calls except
`NSClassFromString("XCTest")` in `Logger.swift:7`, used only to decide
whether to log in DEBUG builds. No `fatalError` in the converter or the
engine; `try!` only on four constant regular expressions.

## Findings

Three crash a release build, and the lists come from the internet, so each
one is handled before the text reaches the library:

1. `Rules/CosmeticRule.swift:303`: `utf8.index(start, offsetBy: 2)` runs
   before the length check on line 308. A cosmetic rule whose domain part is
   just `[` (`[##.x`) traps. Confirmed: the same call on `"["` exits with
   SIGTRAP in an `-O` build. **Handled:** `ConverterInput` drops every line
   that starts with `[` but not `[$` (no rule in the lists we use does).
2. `Rules/ScriptletParser.swift:31-32`: content exactly `//scriptlet(` makes
   the range `12..<11`, which traps; `try?` at `WebExtension.swift:495` does
   not catch a trap. Confirmed the same way. **Handled:** the app does not use
   `WebExtension`'s lookup; it parses scriptlets itself only when the content
   is longer than the prefix and ends with `)`, and drops such lines before
   conversion.
3. `Utils/ByteArrayTrie.swift:156` (and `TrieNode`'s deinit) recurse once per
   character of a domain or shortcut. A rule with a very long one can overflow
   a 512 KB thread stack. **Handled:** lines over 32 KB are dropped (the
   longest in the lists today is 17.5 KB), and conversion and engine builds
   run on a thread of their own with a 64 MB stack.

Notes, not handled in code:

4. `ByteArrayTrie.swift:173`: `UInt16(payload.count)` traps when 65,536 or
   more rules share one key. No real list comes close.
5. `FilterRuleStorage.swift:215`: one string over 65,535 bytes makes the whole
   engine build throw. The 32 KB line cap keeps us under it.
6. `FilterEngine.swift:341-371`: `/regex/` and `$path` patterns run through
   `NSRegularExpression` on every lookup with no time limit. A
   catastrophic pattern from a list would stall the lookup, which runs once
   per main-frame navigation. The app logs the lookup time.
7. `FilterEngine.swift:379-381`: `RegexCache` is a static dictionary with no
   lock. The app uses the engine from the main actor only.
8. `FileLock` races and busy-waits (`WebExtension.swift:76-77`,
   `FileLock.swift:127-133`); not used by the app.
9. The engine's binary files are read with `UnsafeRawBufferPointer`, which is
   bounds-checked only in debug builds. A truncated file means out-of-bounds
   reads. The app keeps the SHA-256 of what it wrote and rebuilds instead of
   reading a file that does not match.
10. `FileHandle`'s legacy `write`/`seek`/`readData` raise Objective-C
    exceptions on I/O errors (a full disk), which Swift cannot catch
    (`FilterRuleStorage.swift:195-227`). Accepted; the rules file is a few MB.
11. PunycodeSwift `Punycode.swift:173-212` loops forever on a label with
    `\r\n` and a non-ASCII character, because it counts `Character`s and
    `"\r\n"` is one. Lines are split on every newline before conversion, so
    no `\r` reaches it. Its decoder can overflow, but nothing calls it.
12. `#%#` rules are raw JavaScript from the list. The app does not run them:
    only scriptlets (code from the vetted library, with the list giving only
    arguments), CSS and extended CSS.
13. `SafariVersion.autodetect()` returns Safari 13 on tvOS, and
    `convertArray` defaults to it. The app always passes `SafariVersion(26)`,
    as the build does.
14. `Compiler.swift:249` iterates a dictionary, so the order of some CSS
    entries changes between runs (Swift randomises hashing per process). The
    rules are the same; the bytes, and so the digest, can differ. The app
    converts only when a list changed, so the cost is an extra compile then;
    comparisons between the build's output and the app's are made on the
    parsed rules, not the bytes.
15. `Rules/NetworkRule.swift:124-158` (`negatesBadfilter`, unchanged on
    upstream master on 2026-11-07) compares a `$badfilter` rule with the
    rules it may cancel on pattern, content types, options and domains, but
    not on `isCheckThirdParty`/`isThirdParty`, `isImportant`, `isMatchCase`
    or `requestMethods`. uBlock Unbreak's `||ads.pinterest.com^$badfilter`
    then also cancelled the `||ads.pinterest.com^$3p` written to replace
    Peter Lowe's rule, and the host was blocked nowhere. **Handled:**
    `Badfilter` in BrowserBlocking applies `$badfilter` before conversion,
    with this comparison plus the five fields, and drops the `$badfilter`
    lines; the vendored file is unchanged.
16. Found 2026-11-08, after a site's age dialog vanished: scriptlet arguments
    lost backslashes on their way to the scriptlet.
    `Rules/ScriptletParser.swift:91` turned `\\` inside a quoted argument
    into `\`; AdGuard's own parser (AGTree's `removeQuotesAndUnescape`)
    removes a backslash only before the argument's own quote. And
    `Rules/RuleConverter.swift:142-155` rewrote uBO's `+js(...)` by
    splitting on `", "` and wrapping each piece in double quotes as it was,
    where uBO (`arglist-parser.js`) splits on unescaped commas, reads `\,`
    as a comma, allows quoted arguments, and keeps every other backslash. So
    uBO's `/\\x/` (a literal backslash-x) reached the page as `/\x/` (any
    "x"), a `"` inside an argument dropped the rule, and `\,` stayed `\,`.
    Unchanged on upstream master on 2026-11-08. **Fixed in the vendored
    files** (the second local change, `Vendor/SafariConverterLib/README.md`);
    `ScriptletArgumentTests` fails when an update brings either back. Of the
    776 scriptlet rules in the six groups with a backslash in an argument,
    149 now reach the scriptlet with other arguments (details in
    [`2026-11-08-scriptlet-backslash.md`](../bugs/2026-11-08-scriptlet-backslash.md)).

17. Found 2027-01-02, from upstream's issue 125: a `$popup` rule also blocks
    frames. `Compiler/BlockerEntryFactory.swift` limits it to documents and
    not to the top page, and WebKit counts a frame's page as a document.
    Unchanged on upstream master (`83db39f`) on 2027-01-02; its pull request
    127 is open. **Fixed in the vendored files** (the fourth local change);
    `SafariListConverterTests` fails when an update brings it back
    ([bug](../bugs/2027-01-02-popup-rules-block-frames.md)).

## The binary data in swift-psl

`ResourceBuilder` (in the same package) builds the three `.bin` files from a
`public_suffix_list.dat` given as an argument; it downloads nothing. Built
from publicsuffix/list at `94ec5df7` (2026-11-06 09:01:36 UTC, matching
`version.txt`), its output is byte-identical to the shipped files:

| File | SHA-256 |
| --- | --- |
| `common.bin` | `1dadcde6b43d7b5e34dd6df8dcbce287fed117991c2e1c75f66f35b83c23d90f` |
| `negated.bin` | `7bbb0cd0f4bbbf48567726988596e29d740a9575827bb26be1e86c1d6e2298cc` |
| `asterisk.bin` | `8c6b7e88d87ed68d79130991e5268c70679b79e23b21074969ad94fbd37f6621` |

swift-psl publishes a release a day with new data; SafariConverterLib allows
any 1.x, so the pin is exact.

## The two JavaScript libraries

Both come from the npm registry, and each tarball matched the registry's
`dist.integrity`:

| Package | Tarball SHA-256 | File committed |
| --- | --- | --- |
| `@adguard/scriptlets` 2.5.1 | `347c98bb6557e982ab2a4427a620446727b850dd286e1f98b7b27d7afd0ba12f` | `dist/scriptlets.corelibs.json` (101 scriptlets as function source) |
| `@adguard/extended-css` 2.3.0 | `af78bc7d5f501b76487c9ed9e35e5a8b8234414bf31d3dc213e666a9a7956d9d` | `dist/extended-css.min.js` |

- **Scriptlets.** Searched each scriptlet's source for `fetch(`,
  `XMLHttpRequest`, `sendBeacon`, `WebSocket`, `eval(`, `new Function`,
  `import(` and URLs. Only `google-ima3-dai` contacts hosts the library
  names (`dai.google.com`, `pubads.g.doubleclick.net`); the app leaves it
  out. The others that touch `fetch` or `XMLHttpRequest` wrap the page's own
  requests to change their responses (`json-prune-xhr-response`,
  `prevent-fetch`, `trusted-replace-xhr-response` and the like); `noeval`
  and `log-eval` wrap `eval`; `set-cookie` and `set-local-storage-item`
  write the page's own storage, as their rules ask.
- **Extended CSS.** No network calls, no `eval`; the one URL is the
  project's home page in the header comment. It defines one global,
  `ExtendedCss`.

## v4.3.2, 2026-11-21

`1cfdcaf` (v4.3.1) to `175c4b8` (v4.3.2, released 2026-11-19), two
commits: `40aae62`, "AG-62226 / fix: CSS injection vulnerability
(GHSA-m8p4-xghg-8g4c)", and `175c4b8`, the release (changelog and podspec
versions). Every line of the diff was read: 9 files, 502 lines added and 4
removed.

**Pinned before the seven-day rule allows.** The rule (AGENTS.md, "New
releases wait seven days") would have let 4.3.2 in on 2026-11-26. The
owner approved an exception for this version only, in chat on 2026-11-21,
because it fixes GHSA-m8p4-xghg-8g4c. The vendored README records the same.

| File | Change | Vendored |
| --- | --- | --- |
| `Sources/ContentBlockerConverter/Rules/CosmeticRule.swift` | +12 −1: the search for a literal `url(` becomes `needsScan` and a call to the validator | yes, byte for byte |
| `Sources/ContentBlockerConverter/Rules/CssInjectionContentValidator.swift` | new, 234 lines: the scanner | yes, byte for byte |
| `Tests/ContentBlockerConverterTests/Rules/CosmeticRuleTests.swift` | +195: 58 rules that must be rejected, 27 that must not, uBO's `:style()` both ways | no |
| `Tests/ContentBlockerConverterTests/ContentBlockerConverterTests.swift` | +23: a rejected rule counts as an error and the rule after it still converts | no |
| `CHANGELOG.md` | the 4.3.2 entry, "Changed" and "Security", naming the advisory | no; the update script reads the version from it |
| `README.md` | +10: the new limitation and its known over-blocks | no |
| `ContentBlockerConverter.podspec`, `FilterEngine.podspec` | version 4.3.1 to 4.3.2 | no |
| `.github/workflows/ci.yml` | +11: upstream's Periphery job installs Node 22 and `pnpm@10` with npm | no |

**It sends, loads and runs nothing.** The validator walks the rule's UTF-8
bytes once by integer index. It does no I/O, uses no regular expression and
no Foundation API (its `import Foundation` is unused), and builds one short
string, the name it is reading. The CI change is the only line in the diff
that downloads or runs anything, and only on upstream's runners.

**What the check does.** `CosmeticRule.init` scans a rule that is not an
exception and either injects CSS (`#$#`, `#$?#`, and what becomes one:
uBO's `:style()`, rewritten by the converter, and Adblock Plus's
`##selector { style }`, rewritten by our `ConverterInput`) or is an Extended
CSS hiding rule whose content holds a `{`. The scanner collects names
(ASCII letters, digits, `-`, `_` and bytes from 128), lowercases A to Z, and
decodes each CSS escape as the CSS tokenizer does: one to six hex digits and
one optional whitespace (CRLF counts as one), else the next character; zero,
surrogates and values past U+10FFFF become U+FFFD. An escape never ends a
name. A name `url`, `image-set` or `-webkit-image-set` that ends at `(`, or
a name `import` right after an unescaped `@`, throws "Forbidden style in a
CSS rule", and the rule counts as an error. Strings and comments are not
tracked, so the word anywhere in the rule rejects it.

It reads names as CSS does where it matters: `url\28 x\29` (an escaped
parenthesis), `url (`, `ur/**/l(` and `\40 import` call nothing in CSS, and
the scanner lets them through.

Other changes in behaviour:

- 4.3.1 never scanned an Extended CSS rule's style block, which ExtendedCss
  applies with `node.style.setProperty`. 4.3.2 scans it.
- Exceptions (`#@$#`, `#@$?#`, `#@?#`) are no longer scanned. In 4.3.1
  `#@$#.a { background: url(x) }` was an error; now it is an exception for
  a rule that 4.3.2 rejects anyway. It loads nothing.
- Over-blocks, by design: `url(` inside a string, a comment or a selector's
  attribute string of a scanned rule, `@namespace url()`, and an at-rule
  name in a pseudo-class argument of a rule with a style block.
- The changelog names `url()`, `image-set()` and `@import`; the code also
  rejects `-webkit-image-set()`, as upstream's README says. Neither names
  the exception change; the code comment does.

**The fix is complete for the forms the advisory is known to name.** The
advisory could not be read: its page and both REST endpoints (global and
repository advisories) returned 404 on 2026-11-21, so it is not public yet.
It was checked against the changelog, the fix commit and upstream's tests
instead, and closes every form there and in the
[comparison note](../research/2026-11-21-ready-made-blockers.md#what-to-take):

- `URL(`, `Url(`, `IMAGE-SET(`: names are lowercased.
- CSS escapes (`\75 rl(`, `u\72 l(`, `\000075rl(`, a CRLF after an escape,
  `@\69 mport`): decoded before the name is compared.
- `image-set("…")` and `-webkit-image-set("…")`: in the list.
- `@import` in any case, escaped, followed by a string or a comment with no
  space, or at the very end of the rule.
- `url()` in an Extended CSS rule's style block (`#?#`, and `##` rules the
  converter reads as Extended CSS).

`CSSAddressTests` (`Packages/BrowserCore`, BrowserBlockingTests) takes
eight declarations in six places (Adblock Plus's `##.ad { … }`, uBO's
`:style()`, `#$#`, `#$?#`, and `#?#` and `##` Extended CSS rules with a
style block) and four `@import` rules through the app's pipeline: the
converter, the engine, and the CSS a page of the rule's site gets. Each
has a twin with an `x` at the end of the function's name, which must reach
the page, so a case cannot pass because its rule fails for another reason.
On 4.3.1, 47 of the 52 rules were converted and reached the page; the
other 5 were a lowercase `url(` in a CSS rule, which 4.3.1 caught. (That
run used twins with the `x` before the name, and 4.3.1's substring check
caught those 5 twins too; the twins now end the name.) On 4.3.2 all 52 are
rejected and all twins reach the page.

What it does not cover, and why that is acceptable here:

- Functions it does not list: `cross-fade()`, `-webkit-cross-fade()` and
  `@font-face`'s `src` load only through a `url()` inside them, which is
  caught. Whether WebKit parses CSS Values 4's `src()` or CSS Images 4's
  `image()` was not checked; if it does, a rule could load through one.
- `trusted-` scriptlets can make a page load things. `ScriptletTrust`
  keeps them out of lists whose publisher does not vouch for them until
  the TV asks ([`engine.md`](../engine.md#trusted-rules-from-a-list-added-by-address)).
  Unchanged.
- `#%#` JavaScript rules never run (finding 12).
- `@import` could not reach a page here on 4.3.1 either:
  `AdvancedStyleSheets.isWholeRule` drops a rule with a `;` at the top
  level. The other forms did reach a page's user style sheet, and WebKit
  loads `image-set("…")`, `-webkit-image-set("…")` and `u\72l(…)` there
  (the probe's `loads` experiment in
  [`2026-11-16-page-sees-advanced-css.md`](../bugs/2026-11-16-page-sees-advanced-css.md)).
- uBO's `:style()` in a `#?#` rule is not scanned (no `{`), and
  ExtendedCss 2.3 has no `:style()` pseudo-class, so such a rule applies
  no style. Read in the bundle, not run.

**Our local changes** are in five files (`RuleConverter.swift`,
`ScriptletParser.swift`, `EngineMeta.swift`, `FilterRuleSerialization.swift`,
`FilterRuleStorage.swift`) that upstream did not touch between the two
tags. The update script's copy put upstream's versions over them, and they
were put back: `diff -r` against upstream's tree is the same at 4.3.2 as
it was at 4.3.1, byte for byte. The script now puts such a file back by
itself and names any file with a local change that upstream did change.
Run on a clean checkout of v4.3.1, it made this vendored tree exactly. It
also moved every `1cfdcaf` in `SOURCES.md`'s vendored row, `SimpleRegex`'s
provenance included; it now moves only the pin.

**Our default lists do not change.** The six groups' input of the
2026-11-09 build (the bundled groups) went through `rule-dump`
(`scripts/blocklists`) built against each version. Every rule's record,
from `ConverterInput` to what the engine reads back, is identical, and so
are the counts:

| Group | WebKit rules | Advanced rules | Not convertible | Scanned by 4.3.2 | Rejected by 4.3.2 |
| --- | ---: | ---: | ---: | ---: | ---: |
| ads | 113,100 | 22,655 | 2,055 | 2,133 | 0 |
| privacy | 62,440 | 777 | 961 | 68 | 0 |
| privacy-2 | 114,575 | 953 | 414 | 76 | 0 |
| badware | 6,200 | 440 | 705 | 67 | 0 |
| annoyances | 19,406 | 3,965 | 388 | 389 | 0 |
| hosts | 34,205 | 401 | 406 | 62 | 0 |

How: `rule-dump` built at each version (`swift build -c release
--package-path scripts/blocklists --product rule-dump`), then per group
`rule-dump --group group-<name>.txt --library
Browser/Resources/AdGuard/scriptlets/scriptlets.corelibs.json --out
<name>.jsonl --json <name>.json`; the `.jsonl` files compared with `cmp`,
the JSON files as sorted lists of rules. The group texts are the builder's
(`$WB_WORK_ROOT/blocklists/lists`).

"Scanned" counts the CSS rules and Extended CSS hiding rules with a `{`
(12 of them, all in ads), per group, so uBlock Unbreak's are counted in
each. The WebKit JSON holds the same rules as 4.3.1's and as the bundled
files, in another order (finding 14). No CSS rule in these lists had a
literal `url(` either: 4.3.1 rejected none. The same holds for the lists
as fetched on 2026-11-21: `scripts/blocklists/build.sh` on 4.3.2 wrote 6
groups and 355,615 rules, and its group texts gave identical records under
both versions, with 2,799 rules scanned and none rejected. Conversion
time did not change measurably: `rule-dump` took 0 to 10 s a group under
both, on a Mac whose load average was above 60, so small differences would
not show.

On the TV, the converter's output format carries the library's version
(`SafariListConverter.outputFormat`), and groups converted under another
format are not used after an update (`UpdatedGroups` in
`Browser/Store/BlocklistLibrary.swift`). So a list added by address that
4.3.1 converted is converted again with 4.3.2 before its rules apply again.

## v4.3.3, 2026-12-16

`175c4b8` (v4.3.2) to `a62146d` (v4.3.3, released 2026-12-08 10:12 UTC,
eight days before it came in), two commits: `de0d144`, which moves the
`Extension` package to `@adguard/scriptlets` 2.6.0 and
`@adguard/extended-css` 2.3.0, and `a62146d`, the release. GitHub shows
`a62146d` as verified. Every line of the diff was read: 7 files.

| File | Change | Vendored |
| --- | --- | --- |
| `Extension/package.json`, `Extension/pnpm-lock.yaml` | the two JavaScript libraries' versions, the ones the app already ships | no; the update script reads the versions from `package.json` |
| `CHANGELOG.md` | the 4.3.3 entry | no; the update script reads the version from it |
| `ContentBlockerConverter.podspec`, `FilterEngine.podspec` | version 4.3.2 to 4.3.3 | no |
| `.github/workflows/ci.yml`, `publish-release.yml` | a job-level `permissions:` block | no |

**`Sources` did not change**: `diff -r` of the two tags' `Sources` is
empty, `Package.swift` is the same, and the vendored copy differs from
4.3.3's only in the five files of our two local changes and our
`ContentBlockerConverterVersion.swift`. `scripts/vendor/update-safariconverter.sh v4.3.3`
kept all five and wrote the three versions: library 4.3.3, scriptlets
2.6.0 and extended-css 2.3.0. The last two were 2.3.1 and 2.1.1 before,
behind the libraries the app ships; now they match.

What the move changes in the app: `SafariListConverter.outputFormat`
carries the library's version, so a list added by address is converted
once more after the update, to the same rules. `scripts/blocklists/build.sh`
writes the new label into the next manifest.

4.3.4 (2026-12-10, passes the seven-day rule on 2026-12-17) changes
`RuleConverter.swift`, which holds one of our local changes (scriptlet
arguments), and `WebExtension.swift`: the next update needs the merge by
hand the update script reports.

## v4.3.4, 2026-12-17

`a62146d` (v4.3.3) to `44a3ba4` (v4.3.4, released 2026-12-10 07:44 UTC,
seven days before it came in), two commits: `4b9f0c2` (AG-61627, "escape
quotes and backslashes in raw scriptlet arguments") and `44a3ba4`, the
release. GitHub shows both as verified. Every line of the diff was read:
7 files, +150 −17.

| File | Change | Vendored |
| --- | --- | --- |
| `Rules/RuleConverter.swift` | `wrapInDoubleQuotes` strips a wrapping `'` or `"` and then escapes every `\` as `\\` and every `"` as `\"` | yes, merged by hand (below) |
| `FilterEngine/WebExtension.swift` | a scriptlet rule the parser refuses is logged instead of dropped silently; `Logger.log` prints only in a Debug build outside tests | yes, unchanged |
| `CHANGELOG.md`, the two podspecs | the 4.3.4 entry and version | no |
| `RuleConverterTests.swift`, `WebExtensionTests.swift` | round-trip cases for the new escaping | no |

`Package.swift` is the same; the update script wrote library 4.3.4, with
scriptlets 2.6.0 and extended-css 2.3.0 as before, and kept the four
files of our other local changes, which upstream did not touch.

**The merge.** Upstream's `wrapInDoubleQuotes` had two callers. The uBO
one (`convertUboScriptletRule`) no longer calls it here: our second local
change reads uBO's arguments and quotes them with
`quotedScriptletArgument` (finding 16), and the cases upstream's new test
lists (`test\value`, `test\"value`, `$..[?@.test-key=="test-value"]`) already
reach the scriptlet as uBO means them. The other caller converts Adblock
Plus snippets (`#$#name arg …`). Upstream escapes each backslash because
its `ScriptletParser` turns `\\` back into `\`; ours keeps every backslash
but one before the argument's own quote (finding 16), so upstream's code
as it is would deliver `/\d+/` as `/\\d+/`. The third local change makes
`wrapInDoubleQuotes` strip the wrapping quotes as upstream now does and
then quote with `quotedScriptletArgument`. That keeps what 4.3.4 fixes, a
`"` inside an argument, which broke the whole rule before, and keeps the
backslashes. `ScriptletArgumentTests` ("Adblock Plus: …") failed on
upstream's code (`/\d+\./` and `x\"y`) and passes with the change.

What the move changes in the app: none of the lists the app ships has an
Adblock Plus snippet rule, so the bundled lists convert as before; a list
added by address may have some. `SafariListConverter.outputFormat` carries
the library's version, so lists added by address convert once more.
