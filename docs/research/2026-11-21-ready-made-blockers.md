# Ready-made ad blockers against ours (2026-11-21)

The owner's question (2026-11-21): should we have used a ready-made, free,
open-source ad blocker instead of building our own? Would it run on tvOS,
would it be better, and would it fix our open blocking bugs? A ChatGPT
answer for iOS named AdGuard, uBlock Origin Lite and wBlock; this note
covers those and the others found.

Answer: keep ours. We already use a ready-made blocker: AdGuard's engine,
SafariConverterLib, the same converter that AdGuard for iOS, AdGuard Mini
and wBlock's latest release run. What we built around it is what tvOS needs
and those apps get from Safari. No candidate runs on tvOS as it is: each is a
set of Safari extensions, and tvOS has no Safari. Switching engines would
fix none of the open bugs. Two of them are about where our app puts CSS
(the lists' advanced rules, and extensions' `insertCSS`), and the Safari
blockers avoid that only because Safari has a user-level `insertCSS`. In a WKWebView, that is `_WKUserStyleSheet`, which
our site rules already use. The third bug is in our rule guard, and no
candidate has a guard. Runner-up: uBlock Origin Lite installed in our own
extension host, which already runs it. It is not close.

Worth doing now: deliver the advanced rules' CSS, and extensions'
`insertCSS`, as user style sheets, the way every Safari blocker does; and
move to SafariConverterLib 4.3.2 for its CSS security fix
([below](#what-to-take)).

## How this was done

- **Code was read, not run.** Each repository was cloned into its own
  empty folder outside this repository, at the commits in
  [Sources read](#sources-read), or read through `gh api`. Nothing was
  built, installed or executed. No simulator or TV was used.
- **Measured on our own lists.** Two scripts in
  [`2026-11-21-ready-made-blockers-probe/`](2026-11-21-ready-made-blockers-probe/)
  read the list texts that the 2026-11-09 build converted (the bundled
  groups' input, kept in the builder's work folder). That is 15 lists, with
  uBlock Unbreak counted once: 419,970 rule lines. `count_rules.py` counts
  the rule kinds that the engines treat differently. `css_scan.py` ports
  SafariConverterLib 4.3.2's new CSS check to Python and runs it on every
  CSS rule.
- **Licences**: GPL-3.0, MPL-2.0, Apache-2.0 and MIT all allow us to take
  code, with a notice ([`SOURCES.md`](../SOURCES.md)).

## Ours, in short

- **Network and plain hiding rules**: SafariConverterLib 4.3.1, vendored
  with two local fixes (scriptlet backslashes, aligned loads), behind our
  own input checks (`ConverterInput`, `Badfilter`, `ScriptletTrust`).
  Six groups are compiled into `WKContentRuleList`s on the TV
  ([`engine.md`](../engine.md#content-blocking)).
- **Advanced rules**: the same library's `FilterEngine` looks up a page's
  scriptlets, CSS and extended CSS. Scriptlets from AdGuard's library 2.5.1
  run in the page world. CSS goes in as a `style` element and Extended CSS
  2.3.0 as inline styles, both from WebKit's client world
  (`AdvancedRulesScript`).
- **Glue that only we have**: per-profile choices, refreshes and conversion
  on the TV, My Filters, lists added by address and the TV's question about
  their trusted rules, a page that says which list blocked it, Pause
  Blocking, and the advanced rule guard.

## Candidates

| Candidate | What it is | Licence |
|---|---|---|
| **wBlock** 3.2.3 (released 2026-10-30) | Safari app: five content blocker extensions and a "Scripts" web extension. SafariConverterLib 4.3.0 with AdGuard's extension script (`@adguard/safari-extension`) bundled | GPL-3.0 |
| **wBlock main** (4.0.0, unreleased) | Since 2026-11-03 (PR #1072), its own Rust engine `wbe` (22,792 lines) with uBlock Origin's semantics replaces AdGuard's converter. Its README still says SafariConverterLib 4.3.0 | GPL-3.0-or-later |
| **AdGuard for iOS** 4.5.25 (2026-11-12) | Six content blockers and the Advanced protection web extension. SafariConverterLib 4.3.0, `@adguard/safari-extension` 4.1.0. Advanced protection (scriptlets, extended CSS) is in the paid version; only `:has()` moved to the free one, in 4.4.6 ([release notes](https://github.com/AdguardTeam/AdguardForiOS/releases)) | GPL-3.0 |
| **AdGuard Mini** 3.0.0 (macOS, the former AdGuard for Safari, 2026-11-02) | Six content blockers and a web extension. SafariConverterLib 4.3.0, `@adguard/safari-extension` ^4.3.0, AdGuard's FilterListManager. Its `Package.resolved` names seven packages with no public address, so it does not build from public source alone | GPL-3.0-or-later |
| **uBlock Origin Lite** (Safari build, 2026.1116.1650) | MV3 extension: uBO's lists converted to declarativeNetRequest at build time; cosmetic filters and scriptlets as registered content scripts | GPL-3.0 |
| **Brave for iOS** and **adblock-rust** 0.13.6 | A WKWebView browser. adblock-rust converts network rules into content rule lists, and the app applies cosmetic filters and scriptlets itself | MPL-2.0 |
| **Ghostery** | `@ghostery/adblocker`, a full engine in TypeScript; its MV3 extension converts lists with AdGuard's DNR converter (`@ghostery/urlfilter2dnr`). Read only for how it inserts CSS | MPL-2.0 (engine) |
| **DuckDuckGo** for iOS and macOS | A WKWebView browser that blocks trackers from its own data, not filter lists; element hiding from `content-scope-scripts` | Apache-2.0 |
| **Hush** | A content blocker for cookie notices and trackers. It blocks no ads, on purpose, and uses Fanboy's Cookie Monster list, which we already ship as the EasyList Cookie List. No commit since 2026-07-26 | MIT |

Also looked at: Firefox for iOS and Focus (MPL-2.0) use Disconnect's
tracker lists only. Ka-Block, Ad Scrubber and OpenAdBlock are old list-only
blockers. AdGuard's `safari-blocker` is a sample app for the same library,
with no licence. DNS blockers such as AdGuard DNS block hosts for the whole
TV, outside the app. Closed or paid, so out of scope: 1Blocker, Wipr, Magic
Lasso, AdGuard Pro, Kagi Orion.

## Does it run on tvOS?

tvOS has no Safari, no content blocker extension point and no
`WKWebExtension` ([`engine.md`](../engine.md#userscripts-and-extensions)).
So only an engine, or an extension our own host can run, can be used.

| Candidate | The app as it is | What could run in our app | Engine underneath |
|---|---|---|---|
| Ours | runs | everything | SafariConverterLib 4.3.1 + FilterEngine, AdGuard Scriptlets 2.5.1, Extended CSS 2.3.0 |
| wBlock 3.2.3 | no: Safari extensions only, macOS/iOS/visionOS | its converter is ours. Its web extension gets its rules from the app over `runtime.sendNativeMessage`, which our host does not have | SafariConverterLib 4.3.0 = our 4.3.1's converter and engine without our fixes (the 4.3.0 to 4.3.1 diff changes only a comment and the version file) |
| wBlock main | no | `wbe` as a static library. `aarch64-apple-tvos` is a Tier 2 Rust target (prebuilt standard library; rustup lists it), but its build script makes macOS and iOS slices only. Its page scripts (`procedural.js`, uBO's scriptlet files) would go in as user scripts | `wbe` (Rust; serde, regex, cssparser, selectors, idna, addr) |
| AdGuard for iOS, AdGuard Mini | no | the same engine we already run; their extension script needs native messaging too | SafariConverterLib 4.3.0 |
| uBO Lite | no Safari here, but **yes in our extension host**: measured on 2026-11-10 in the simulator (2026.1103.1743, the Chrome build), 18,450 of 18,845 network rules compiled and both test trackers blocked ([`extension-compat.md`](../extension-compat.md)) | the extension itself | uBO's own converter, run when uBO builds the extension |
| Brave for iOS | no: built in Brave's Chromium tree, iOS only | adblock-rust as a library; the cosmetic and scriptlet glue would be rewritten | adblock-rust |
| Ghostery | not tried | the engine could run in JavaScriptCore; network blocking would still need content rule lists | `@ghostery/adblocker`, AdGuard's DNR converter |
| DuckDuckGo, Hush | no | nothing a filter-list blocker needs | own tracker data; a static list |

## Rule coverage, on our lists

Counts from the 2026-11-09 lists. "Dropped" means the converter refuses
the whole rule. WebKit applies content rule lists' `redirect` and
`modify-headers` actions only in its own extension host, which tvOS lacks
(measured 2026-11-08, [`engine.md`](../engine.md#extensions)). So no
candidate's redirects or header changes work in our app.

| Rule kind | Rules | Ours | AdGuard apps, wBlock 3.2.3 | wBlock main (`wbe`) | uBO Lite in our host | Brave for iOS |
|---|---|---|---|---|---|---|
| Network rules | 307,541 | yes | yes | yes | its own lists | yes |
| `$redirect=` (block and serve a stand-in) | 970 (641 in uBlock filters) | dropped | dropped | compiled as a block; the stand-in is a DNR redirect | redirect rules skipped by our host (899 to 1,760 lost) | refused (`NetworkRedirectUnsupported`) |
| `$redirect-rule=` | 480 | dropped | dropped | dropped | skipped | refused |
| `$removeparam` | 268 | dropped; ClearURLs' rules strip addresses before load | dropped | DNR, plus `history.replaceState` in the top frame | skipped | refused |
| `$csp`, `$permissions`, header and `$replace` rules | 177 | dropped | dropped | dropped | not applied | refused |
| `$to=`, `$strict1p`, `$strict3p` | 443 | dropped | dropped | parsed; output not checked | not checked | not checked |
| Plain hiding, exceptions | 85,120 and 3,187 | yes | yes | yes; hides scoped to sites go to the page script | yes | yes |
| Extended CSS (`#?#`) | 2,145 | Extended CSS 2.3.0 | the same | its own `procedural.js` | uBO's procedural filterer | its own procedural filters |
| CSS rules (`#$#`, uBO `:style()`, `:remove()`) | 1,568 and 943 | yes | yes | yes | yes | yes |
| uBO-only operators (`:remove-attr()`, `:others()`, `:matches-path()`…) | 191 | dropped | dropped | yes | yes | some (`remove-attr`, `remove-class`) |
| HTML filtering (`##^`, `$$`) | 161 | dropped | dropped | dropped | no | no |
| uBO scriptlets (`+js()`) | 12,820 | through AdGuard's aliases; **697 calls skipped**: no alias in AdGuard's library (all 697 are in uBO's) | the same 697 skipped | uBO's own scriptlets | uBO's own | not checked |
| AdGuard scriptlets (`//scriptlet()`) | 5,962 | yes | yes | as `adg:` calls through AdGuard's library | only the lists uBO compiles | not checked |
| Raw JavaScript (`#%#`) | 283 (247 in AdGuard Base) | never run, by choice ([`privacy.md`](../privacy.md)) | run from AdGuard's own filters | run from trusted lists, as a page `script` element | none | not checked |
| `trusted-` scriptlets | | `ScriptletTrust`; a list added by address only after the TV asks | AdGuard's fully trusted filters | `isTrustedSource`: uBO's own lists and AdGuard's filters 1–27 and 224 | uBO's own lists | not checked |

So `wbe` and uBO Lite read uBO's own lists better than any AdGuard-based
setup: 697 scriptlet calls, 191 procedural rules, and 970 `$redirect`
blocks that AdGuard's converter drops. Not measured: how many of those 970
addresses another rule blocks anyway. AdGuard's lists, about half of our
rules, read the same everywhere.

## How the CSS and scriptlets reach the page

"Seen" means the page's own scripts can read the rules and remove them.

| Candidate | Plain hiding | CSS from the advanced rules | Extended CSS | Scriptlets |
|---|---|---|---|---|
| Ours | content rule list: not seen | a `style` element from the client world: **seen** | inline `!important` styles: seen | page world, at document start |
| AdGuard web extension (iOS 4.5, Mini 3.0, wBlock 3.2.3) | content blocker: not seen | `scripting.insertCSS({origin: 'USER'})` since `@adguard/safari-extension` 4.0.0: not seen. Its Safari App Extension path uses a `style` element whose text a `MutationObserver` restores | Extended CSS in the isolated world: inline styles, seen | `executeScript` into the page world |
| wBlock main | content blocker | `insertCSS({origin: 'USER'})`, in chunks of 1,000 rules, one rule per line; a `style` element with the same observer for blank frames | a random attribute on each element and a `style` element in the DOM: seen | uBO's scriptlet files through `executeScript` into the page world; their queue is a page global, `__wbeScriptletCalls` |
| uBO Lite | content scripts and `insertCSS` (DNR cannot hide elements) | `insertCSS({origin: 'USER'})`: not seen in Safari; **seen in our host**, which turns `insertCSS` into an adopted sheet | a random attribute and a rule in the user sheet: the element is marked, the rule is not seen | registered content scripts in the page world |
| Brave for iOS | content rule list | a constructed sheet in `document.adoptedStyleSheets`, from the client world: **seen**; it is put back every second if removed | random attributes, rules in the same sheet | page world |
| DuckDuckGo | its own element-hiding rules, not filter lists: a `style` element and inline styles, seen | the same | — | — |
| Ghostery | `insertCSS({origin: 'USER'})`: not seen | the same | not read | not read |

The pattern: every blocker that keeps its CSS from the page uses the
browser's user-level `insertCSS`. The two WKWebView browsers have no such
API and put the CSS in the DOM, as we do. WebKit's own form of it is
`_WKUserStyleSheet`, the private class our site rules use since
docs/bugs/2026-11-16-page-sees-site-rules-style.md.

## Our open bugs, candidate by candidate

| Bug | Switching to… | Same, avoided or not applicable |
|---|---|---|
| docs/bugs/2026-11-16-page-sees-advanced-css.md: the page reads and removes the advanced rules' CSS | any engine | **not fixed by switching**: the engine hands over the same CSS rules, and the app still decides where they go. AdGuard, wBlock and uBO Lite avoid it only through Safari's `insertCSS`; Brave and DuckDuckGo have the same hole. All of them leave extended CSS where the page can see it |
| docs/bugs/2026-11-16-rule-guard-steered-by-page.md: a page makes the guard turn rules off for good | any | not applicable: no candidate has a guard. Switching would remove the bug by removing the guard, and with it the fix for the breakage of 2026-11-08 |
| docs/bugs/2026-11-16-extension-css-in-adopted-sheets.md: a page reads and drops an extension's `insertCSS` | uBO Lite in our host | **the same**: its cosmetic filters are this `insertCSS` |
| | the others | not applicable: they cannot run in our host |
| docs/bugs/2026-11-16-userscript-hook-name-links-sites.md (being fixed on its own branch) | wBlock, the one with userscripts | not the same bug. wBlock leaves fixed names in the page world (`__wbeScriptletCalls`, `__wblockNoAutoplayGateActive`), the same for every user: a site learns wBlock is there, but two sites cannot link a visit. Its userscript channel was not read |

## Lists, updates and the 150,000-rule limit

| Candidate | Lists | Updates | The limit |
|---|---|---|---|
| Ours | uBO's and AdGuard's catalogs, any https list, My Filters | each list by its `! Expires:` (1 hour to 14 days), with `If-None-Match`; converted and compiled on the TV | groups by kind with Unbreak in each, continued in `ads-2` and so on, the hosts group pruned; a web view takes any number of lists |
| wBlock | AdGuard-compatible lists, uBO's, custom ones | hourly to weekly; `! Diff-Path:` differential updates (uBO 1.54's patch format) | five fixed content blockers; the largest list goes first to the emptiest, and a list too large is split across blockers |
| AdGuard apps | AdGuard's registry, custom ones | AdGuard's servers; Mini through FilterListManager (Rust, GPL-3.0) | six fixed content blockers, one per category of list |
| uBO Lite | uBO's rulesets, compiled into each release | only with a new release: 15 between 2026-08-21 and 2026-11-21 | Safari's DNR limits; in our host 150,000 per list |
| Brave for iOS | Brave's catalog, custom addresses | Brave's servers | one content rule list per list; in standard mode cut at 150,000 |

On tvOS the fixed number of content blockers does not apply: that is a
limit of Safari's extension model, and our grouping already works within the
one limit WebKit does have.

## Maintenance and licence

GitHub API, 2026-11-21: commits on the default branch since 2026-08-21, and
issues open now and closed since then.

| Project | Last release | Commits in 3 months | Issues open / closed | Licence |
|---|---|---|---|---|
| AdguardTeam/SafariConverterLib | v4.3.2, 2026-11-19 | 6 | 40 / 1 | GPL-3.0 |
| AdguardTeam/AdguardForiOS | v4.5.25, 2026-11-12 (code published per release) | 6 | 208 / 20 | GPL-3.0 |
| AdguardTeam/AdGuardMiniForMac | v3.0.0, 2026-11-02 | 93 | 76 / 34 | GPL-3.0-or-later |
| 0xCUB3/wBlock | 3.2.3, 2026-10-30; main is 401 commits ahead | 1,473 | 0 / 503 | GPL-3.0 |
| gorhill/uBlock and uBlockOrigin/uBOL-home | uBO Lite 2026.1116.1650 | 378 and 68 | 13 / 0 and 12 / 23 | GPL-3.0 |
| brave/adblock-rust | tag v0.13.6, 2026-11-17 | 34 | 69 / 5 | MPL-2.0 |
| ghostery/adblocker | v2.20.3, 2026-10-28 | 27 | 25 / 0 | MPL-2.0 |
| duckduckgo/content-scope-scripts | 22.4.0, 2026-11-20 | 118 | 6 / 1 | Apache-2.0 |
| oblador/hush | v1.0 on GitHub (2020); App Store builds not checked | 0 | 148 / 1 | MIT |

wBlock moves the fastest by far. Its new engine is three weeks old, its
brief is written for coding agents, and it changes daily, so it has had no
time to settle.

## Recommendation: keep ours

1. **Nothing ready-made runs on tvOS.** Every candidate is a Safari app or a
   whole browser. What can be reused is an engine, and we already run the
   engine that AdGuard's apps and wBlock's latest release run, with fixes
   they lack: scriptlet backslashes (audit finding 16), `$badfilter`
   (finding 15), and the three crashing input shapes
   ([audit](../audits/2026-11-07-safariconverterlib.md)).
2. **The open bugs are in the glue, not the engine.** Two are about where
   the CSS goes, and the answer the Safari blockers use is one we already
   have. The third is in a guard none of them has.
3. **The work around the engine has no ready-made form for a WKWebView.**
   Compiling and swapping lists, per-profile choices, refreshes on the TV,
   My Filters, the trust question and the blocked page would all have to
   be written for any engine.
4. **The one engine that could do better, `wbe`, is not ready.** It reads
   uBO's lists better (the counts above), but it is unreleased, three weeks
   old, and changes daily. It is 22,792 lines of Rust plus crates to audit,
   and its gains that need DNR (`$redirect` stand-ins, `$removeparam`) do
   not work on tvOS.

**Runner-up: uBlock Origin Lite in our extension host.** It installs and
blocks today, with uBO's own conversion and scriptlets, from uBO's author.
Its weaknesses here: its CSS has bug 3; `userScripts` is missing, so it has
no custom filters; our host drops its redirect and header rules; its lists
change only with a release; and it knows nothing of My Filters, Pause
Blocking or the blocked page. It is an option for the owner to install
next to ours, not a replacement. On a TV both would run: two sets of
compiled lists, and the same CSS hidden twice.

## What to take

1. **The advanced rules' CSS as WebKit user style sheets** (fixes
   docs/bugs/2026-11-16-page-sees-advanced-css.md). Use `_WKUserStyleSheet`,
   as the site rules do, in place of the `style` element. This is
   `insertCSS({origin: 'USER'})`, which AdGuard, wBlock, uBO Lite and
   Ghostery all use in Safari. The bug file's two open questions, with what
   the others do:
   - *One rule that does not parse.* wBlock writes one rule per line and
     inserts in chunks of 1,000, so a bad selector drops only its own rule.
     A rule with an unclosed `{` still needs a check of its own, or a sheet
     of its own.
   - *The navigation.* WebKit matches a user style sheet's patterns against
     each document's own address. So, as with the site rules, a host's
     sheet can stay on the web view after the navigation, for a bounded
     number of hosts. The page being left keeps its sheet until the new
     document commits, and each document gets only its own host's rules.
     A rule the engine picked for a path, not a host, does not fit that
     model and needs checking.
   - Brave's adopted sheet, put back every second, is not a fix: the page
     still reads it.
   - wBlock found that Safari drops inserted sheets when a page leaves
     through a cross-site commit, and adds a marker property
     (`--wblock-frame-styles`) to notice it after a back-forward restore.
     A test should check whether a `_WKUserStyleSheet` survives that.
2. **The same for extensions' `insertCSS`** (fixes
   docs/bugs/2026-11-16-extension-css-in-adopted-sheets.md). It would also
   make uBO Lite, the runner-up, as hidden from the page here as in Safari.
3. **SafariConverterLib 4.3.2** (2026-11-19; it can be pinned from
   2026-11-26 under the seven-day rule). It fixes GHSA-m8p4-xghg-8g4c: in
   4.3.1 a CSS rule loads an outside address if it writes `URL(`, a CSS
   escape (`\75 rl(`), `image-set()` or `@import`, or puts `url()` in an
   extended rule's style block; 4.3.1 checked only for a literal `url(`.
   Such a rule makes every page it applies to fetch an address the list's
   author chose.
   `css_scan.py` found none in the 2,433 CSS rules of our 2026-11-09 lists,
   so the bundled groups do not change; the fix matters for lists added by
   address. The change is a 234-line validator and 12 lines in
   `CosmeticRule.swift`, read for this note. The advisory page itself
   returned 404 through GitHub's API on 2026-11-21; the changelog names it.
4. **Later, each its own decision, sizes measured above:**
   - uBO's scriptlets (GPL-3.0) for the 697 calls AdGuard's library has no
     alias for, as `wbe` and uBO Lite run them. Each needs reading, and
     `ScriptletTrust` covers them already.
   - `$redirect=` read as a block (970 rules), uBO's meaning without the
     stand-in. A page that expects the stand-in may break, so this needs a
     test on real pages first.
   - The lists' `$removeparam` rules (268, 215 of them in uBlock filters –
     Privacy) for main-frame loads, in the tracking-parameter step that
     already strips ClearURLs' parameters before load.
   - `! Diff-Path:` differential updates, as uBO and wBlock do. AdGuard's
     lists carry the header. It saves bandwidth only; our refreshes mostly
     get 304s.
5. **Watch `wbe`.** If it is released and settles for a few months, it is
   the one candidate that could replace the converter, with uBO's reading
   of uBO's lists. Judge it then on the same criteria, with its output on
   our lists measured.

## Not checked

- `wbe`'s output on our lists. Building it would compile about 22,800
  unread lines and crates.io dependencies with build scripts.
- uBO Lite again: the 2026-11-10 measurement is the only one, without a
  simulator here.
- Whether a `_WKUserStyleSheet` survives a back-forward restore.
- Brave's fetch and XHR blocking (`RequestBlockingScript`, page world),
  and its scriptlets per name; Ghostery beyond its CSS insertion and its
  converter.
- Which AdGuard Mini features are paid.
- How many of the 970 `$redirect=` addresses other rules block anyway.

## Sources read

| Source | Commit or release | Date | Read |
|---|---|---|---|
| [0xCUB3/wBlock](https://github.com/0xCUB3/wBlock) | main 73c4e4b; tag 3.2.3 | 2026-11-21; 2026-10-30 | `extension-src/`, `wBlockCoreService/` (mapping, redirects, trust, diffs), `Packages/wblock-engine/docs/BRIEF.md`, `crates/wbe/src/compile/`, `js/procedural.js`; 3.2.3's `Package.resolved` and `background.js` |
| [AdguardTeam/SafariConverterLib](https://github.com/AdguardTeam/SafariConverterLib) | v4.3.2 (175c4b8); diffs from v4.3.0 | 2026-11-19 | `Extension/src/`, `CssInjectionContentValidator.swift`, `CHANGELOG.md` |
| [AdguardTeam/AdguardForiOS](https://github.com/AdguardTeam/AdguardForiOS) | version/v4.5 (ec22f2d) | 2026-11-12 | `Package.resolved`, the web extension's `package.json`, release notes |
| [AdguardTeam/AdGuardMiniForMac](https://github.com/AdguardTeam/AdGuardMiniForMac) | master (90055af) | 2026-11-19 | licence files, `Package.resolved`, `package.json` |
| [gorhill/uBlock](https://github.com/gorhill/uBlock) | master (4d6a3ad) | 2026-11-20 | `platform/mv3/safari/`, `platform/mv3/extension/js/` (CSS, procedural filterer, scripting), `src/js/resources/` |
| [uBlockOrigin/uBOL-home](https://github.com/uBlockOrigin/uBOL-home) | 2026.1116.1650 | 2026-11-16 | releases |
| [brave/brave-core](https://github.com/brave/brave-core) | master (812192b) | 2026-11-21 | `ios/brave-ios/Sources/Brave/WebFilters/`, the cosmetic and request-blocking script handlers, `components/cosmetic_filters/resources/data/content_cosmetic_ios.js`, `ios/browser/brave_shields/scriptlets/` |
| [brave/adblock-rust](https://github.com/brave/adblock-rust) | 1108c61 | 2026-11-17 | `src/content_blocking.rs` |
| [ghostery/ghostery-extension](https://github.com/ghostery/ghostery-extension) | main (fa6f1b9) | 2026-11-20 | `src/background/adblocker/cosmetics.js`, `src/utils/dnr-converter.js` |
| [duckduckgo/content-scope-scripts](https://github.com/duckduckgo/content-scope-scripts) | main (95f01a8) | 2026-11-20 | `injected/src/features/element-hiding.js`, `injected/src/utils.js` |
| [oblador/hush](https://github.com/oblador/hush) | 2e96f4f | 2026-07-26 | README, `data/`, `Makefile` |
| [AdguardTeam/FilterListManager](https://github.com/AdguardTeam/FilterListManager) | 7577b19 (v2.7.0) | 2026-09-30 | README |
| [Rust platform support](https://doc.rust-lang.org/nightly/rustc/platform-support.html) | | 2026-11-21 | the tvOS rows |
