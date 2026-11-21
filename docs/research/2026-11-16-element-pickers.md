# Ready-made element pickers against Hide an Element (2026-11-16)

The owner's question (2026-11-16): Hide an Element had holes like uBlock
Origin's advisory
[GHSA-cmqw-9r2w-6wv2](https://github.com/gorhill/uBlock/security/advisories/GHSA-cmqw-9r2w-6wv2),
fixed in docs/bugs/2026-11-16-picker-selector-from-page.md,
docs/bugs/2026-11-16-picker-rule-for-pending-site.md and
docs/bugs/2026-11-16-page-sees-site-rules-style.md. Could the app use a
ready-made picker instead, patched if needed, so that upstream finds and
fixes its bugs? The pointer is a real mouse to the page (WebKit's own
moves, script clicks with `isTrusted` false), so a mouse-based picker may
need only an adapter, and in smart focus the highlighted element could
stand in for hover.

Answer: keep ours. None of the three holes was in code an upstream picker
would have replaced: two were in the app's glue (which site a rule is for,
where the CSS goes), and the third, the unescaped tag, is still present in
three of the eight candidates read here. Every whole picker needs either a
surface this app does not have and should not add (extension frames inside
tabs, the surface the advisory used) or a mouse dialog the remote works
badly (in the page's DOM for Brave and AdGuard, a popup window for
Adblock Plus). The runner-up is a selector library behind our native
question: css-selector-generator, if better selectors become worth a build
step.

Everything here was read, not run: sources cloned into their own
directories outside the repository, at the commits named in
[Sources read](#sources-read). No simulator was used, so the questions
only a run can answer are listed under [Not checked](#not-checked).

## How ours works

- **Scripts.** `ElementPicker` (BrowserCore) holds four scripts: `point`,
  `parent`, `child`, `selection`, plus `stop`. The app runs each one with
  `evaluateJavaScript` in the main frame's client world
  (`BrowserTab.evaluatePicker`) and reads the value the call returns. There
  is no message handler and no listener the page could post to. A WebKit
  without the client world gets no picker.
- **Input.** The app drives it, not page events: every pointer move calls
  `point(x, y)` at the cursor's hotspot (`updateHover`), Up and Down call
  `parent` and `child` (`handlePress`), a click asks for `selection`, Menu
  stops. Starting the picker switches the page to Cursor mode.
- **Selector.** Up to six parts joined by ` > `, each `#id` or
  `tag.class.class:nth-of-type(n)`; tag, id and classes go through
  `CSS.escape` and are read through `Element.prototype`; generated-looking
  names are skipped (`P.stable`). About 60 lines of JavaScript.
- **Check.** The app accepts the answer only if `ElementPicker.isSelector`
  passes: that grammar and nothing else, one line, no comma, brace, `@`,
  `;`, quote, bracket or line break of any kind. The same check runs when a
  rule is kept and when the style sheet is made.
- **Site.** The answer carries `location.href` from the client world;
  `Selection.site(inTabAt:)` keeps the rule only when the tab is on that
  document's site.
- **Question.** A native `UIAlertController` shows the label (one line,
  100 characters), the selector and the site before anything is kept.
- **Where the rule goes.** `SiteStyleRules` as a WebKit user style sheet
  (`_WKUserStyleSheet`), in no element of the page.
- **What the page can still do.** See the red outline `div` while the
  picker is up, and change its own markup under it. Size: `ElementPicker.swift`
  is 336 lines, about 190 of them the scripts; the alert and key handling
  are about 80 lines of `BrowserViewController`.

## Candidates

1. **uBlock Origin's element picker** (MV2/Firefox build):
   `src/js/scriptlets/epicker.js` (content script, 1,363 lines) and
   `src/js/epicker-ui.js` with `epicker-ui.html` (the dialog, 931 + 72
   lines), which uses uBO's full filter parser
   (`static-filtering-parser.js`, 4,475 lines) and CodeMirror.
2. **uBlock Origin Lite's picker** (same repository,
   `platform/mv3/extension/js/scripting/picker.js`, `picker-ui.js`,
   `tool-overlay.js`, `tool-overlay-ui.js`: 316 + 422 + 372 + 245 lines,
   plus the parser's `ExtSelectorCompiler`).
3. **AdGuard Assistant** (the userscript AdGuard's apps and browser
   extension use for "Block element"): about 4,500 lines of JavaScript and
   9,000 with its HTML and LESS.
4. **Brave's element picker**: `components/cosmetic_filters/resources/data/element_picker.ts`
   (942 lines) and its template (413), behind a 40-line `ElementPickerAPI`
   that each platform implements. An iOS (WebKit) port started on
   2026-11-06.
5. **Adblock Plus's "Block element"** (the composer):
   `host/adblockplus/src/composer/` in eyeo's extensions repository, 1,846
   lines, built on eyeo's Web Extension SDK (`ewe.filters`).
6. **@medv/finder** 4.0.2: one 384-line TypeScript file, a selector only.
7. **css-selector-generator** 3.9.4: 1,715 lines of TypeScript in 22
   files, no runtime dependencies, a selector only.
8. **@cypress/unique-selector** 0.4.4: 705 lines of JavaScript plus the
   `css.escape` polyfill, a selector only.

Also looked for: Safari's Hide Distracting Items is Safari's own feature,
with no WebKit API an app can call. Kagi's Orion runs uBlock Origin's and
AdGuard's extensions, so it adds nothing to read.

## Security: where the UI lives and what a page can do to the rule

The four columns of holes: **A**, the advisory (a page drives the picker
through its messages); **1**, the page's markup gets more than one plain
selector into the rule; **2**, a rule kept for the site a navigation is
heading to; **3**, the rule's CSS where the page can read or remove it.
Holes 2 and 3 are the host's part, so for the whole pickers the column
says what upstream does and what it would get in this app.

| Candidate | UI lives | A: messages | 1: rule text | 2: site | 3: CSS |
|---|---|---|---|---|---|
| Ours | App: scripts in the client world, the question a native alert; only the outline `div` is in the DOM | none: no channel, answers are return values | every name escaped and read through the prototype; the app's grammar check refuses anything else | from the client world's `location.href` | user style sheet |
| uBO (MV2) | An extension-origin `iframe` over the whole page; the page cannot read it but can remove it | the channel is still `postMessage` from the content script to a web-accessible page; since 9859477 (2026-11-02) the frame starts only with a secret from the background | tag (`localName`), id and classes through `CSS.escape`; attribute values have `"` escaped; since b1f7d27 (2026-11-03) the filter about to be created is parsed by the full filter parser and refused on error. Selector lists are valid filters, by design. A form control named `id` or `classList` is skipped, not read as a name | from the content script's `self.location.href` | upstream: browser user-origin `insertCSS`; here `insertCSS` is a constructed sheet in `adoptedStyleSheets` the page can read and clear (docs/bugs/2026-11-16-extension-css-in-adopted-sheets.md) |
| uBO Lite | The same full-page extension frame (`tool-overlay.js`) | the same model; secret required since ead588a (2026-11-03) | tag, id, classes and attribute names escaped; attribute values are not escaped, only cut at a line break (`picker.js` line 125), but the slider's candidates use the attribute name only and a value appears when the user expands it. `ExtSelectorCompiler` validates, and it accepts selector lists. `elem.classList.values()` throws on a form with a control named `classList` | from the content script | as uBO: here it would land in `adoptedStyleSheets` |
| AdGuard Assistant | A same-origin `about:blank` frame inside a closed shadow root, written from the userscript's own context | no outside channel; the desktop build's selecting click and its close button refuse events with `isTrusted` false (the Block, plus and minus buttons do not) | **the tag is not escaped** (`element.tagName.toLowerCase()` in `adguard-rules-constructor.js`), so `<x,*>` gives `x,*`: our hole 1 as it was. The URL rule is built from the raw `src` attribute. Checking the rule is the host's `ADG_addRule` | `document.location` in its own context | the host's job |
| Brave | A `div` with a closed shadow root at the top of the page's DOM, from an isolated world; the page can remove it or draw over it, not read into it | messages go to the browser through the native bridge (Chromium `cf_worker`; iOS a tokenized handler), not through the page | every name and attribute value through `CSS.escape`; the browser refuses only a `\n` (`IsValidFilterText`) and adds `host##` itself | Chromium: the sending frame's committed origin; iOS: the message's security origin | upstream: user-origin sheets |
| Adblock Plus | Content script listens on the page's own `mouseover` and `click` (no `isTrusted` check); the dialog is a separate extension popup window | page events can pick the hovered element; nothing is kept until the user confirms in the popup | `escapeCSS` for tag, id and classes, `quoteCSS` for attribute values; the network filter is `||` plus the element's URL as written, so a `$` in the page's own resource address would become filter options (read, not tried) | from `webNavigation`'s frame list in the background | the SDK's job |
| @medv/finder | none | none | **tag not escaped** (`tagName.toLowerCase()`), id, classes and attributes through `CSS.escape` | — | — |
| css-selector-generator | none | none | tag, id, classes, attribute names and values through `CSS.escape` (`sanitizeSelectorItem`); reads through `getAttribute`, so a form with a control named `getAttribute` throws (fails closed) | — | — |
| @cypress/unique-selector | none | none | **tag escapes only `:`**, attribute names not escaped; values have `\`, `"` and `\n` escaped | — | — |

Two things follow. Upstream code already "fixed" hole 1 in uBO, uBO Lite,
Brave, Adblock Plus and css-selector-generator, and not in AdGuard
Assistant, finder or unique-selector, which still have it today. And
every whole picker passes holes 2 and 3 to its host: the app would write
that glue in any case, and its own glue is where two of the three holes
were.

## Fit: the TV, the remote, licence, size, maintenance

| Candidate | Our pointer | Smart focus | Siri Remote, widen to parent | Licence (app is GPL-3.0) | How upstream fixes would reach us | Maintenance |
|---|---|---|---|---|---|---|
| Ours | as is: the app passes the hotspot | the picker switches the page to Cursor mode; starting at the highlighted element is a small change of ours (its box's centre as the first point) | Up and Down | ours | — | ours; the bug files and tests exist |
| uBO (MV2) | needs extension pages framed into tabs **with** `chrome.runtime` in them: here a `wbext://` frame in a tab gets no shim (only an extension's own panel or background web view does). uBO MV2 does not run in this host at all (built on blocking `webRequest`, docs/extension-compat.md) | its frame catches the moves; the highlight cannot enter it; an adapter would call `filtersFrom(elem)` | a depth slider and a specificity slider in a dialog with a CodeMirror editor; needs focus and typing inside an extension frame | GPL-3.0 | only as the installed extension; vendoring would mean editing its messaging | very active (fixes within days of a report) |
| uBO Lite | as uBO: needs the framed page with `runtime.sendMessage` (for the secret and storage). It does **not** need `userScripts`: that is for its imported filter lists; the picker uses `executeScript`, `insertCSS` and `registerContentScripts`, which the host has | `candidatesAtPoint` takes an element too | one slider, plus a part list to click | GPL-3.0 | as an installed extension, once the framed page works | very active |
| AdGuard Assistant | hover works (trusted moves); the desktop build's selecting click ignores our script clicks (`isTrusted` false). Trusted Clicks is off by default and acts only on buttons, links, checkboxes and frames from another origin. The mobile build selects on a tap and takes untrusted clicks | the embedded build's `start(element, callback)` takes an element | desktop: a slider; mobile build: plus and minus buttons | GPL-3.0 | as a userscript with an update URL; the host must provide `ADG_addRule`. Its default grants (`GM_getValue`, `GM_setValue`, `GM_getResourceText`, `GM_addStyle`) count as page-safe here, so it would run in the page's world unless forced into its own; there it relies on catching native functions at document start (`protectedApi.js`) | active (4.4.16, 2026-10-20) |
| Brave | its click handler takes untrusted clicks; hover only when `(pointer: fine)` and `(hover: hover)` match, not checked on tvOS | an adapter would feed `recalculateAndSendTargets([elem])`, an internal function | a specificity slider (more or fewer of id, classes, attributes, `:nth-of-type`), not the parent | MPL-2.0, file-level, compatible with GPL-3.0 | the closest to "vendored plus a thin adapter": `element_picker.ts` and its template unchanged, our own `ElementPickerAPI`. It is not published as a package, needs a TypeScript build, and the iOS port is unfinished (every handler a TODO, brave-browser issue 60111) | active |
| Adblock Plus | listens on the page's mouse events, so hover works; the dialog is `windows.create({type: "popup"})`, which opens a tab here | needs a `mouseover` on the element | none: it climbs to the nearest "blockable" ancestor itself | GPL-3.0 | not separable: the composer calls the SDK's filter engine | active (monorepo) |
| @medv/finder | n/a: our UI | n/a | ours | MIT | vendored file plus a patch for the tag; the patch is an edit, against the goal | low: one release since 2024-12 |
| css-selector-generator | n/a: our UI | n/a | ours | MIT | vendored unchanged, built from source by us into one script for the client world; our grammar check stays | active: 3.9.5 on 2026-11-15 (too new to pin; 3.9.4 from 2026-08-07 is), a shared scenario suite that runs it against finder and unique-selector |
| @cypress/unique-selector | n/a | n/a | ours | MIT | needs patches for the tag and attribute names | low |

## Recommendation: keep ours

1. **The goal does not hold for this app.** Upstream can fix the code it
   owns. Two of our three holes were in code no picker owns: which site the
   rule is for, and where its CSS goes. Every candidate leaves both to its
   host. The third, the tag, is fixed in some upstreams and open in three.
2. **Our design avoids the advisory's class rather than defending it.**
   uBO's fix is a secret over a `postMessage` channel to a page any site
   can frame. Ours has no channel. Adopting uBO or uBO Lite whole means
   building the missing piece, extension pages inside tabs with the
   extension API, and that is the surface the advisory attacked.
3. **The remote.** Every whole picker is a mouse or touch dialog: sliders,
   a text area, CodeMirror in uBO. Ours is Up, Down, click and a native
   question. An adapter that drives their logic from the remote replaces
   their UI, and then only their selector logic is left: the runner-up.
4. **Size.** Ours is about 60 lines of selector code and a 120-line Swift
   check. The smallest whole picker is 1,400 lines; uBO's needs a
   4,500-line parser.
5. **What upstream can still give.** Its fixes, read: a watch on the
   picker files of uBO (`epicker*.js`, `platform/mv3/.../picker*.js`),
   Brave (`element_picker.ts`) and AdGuard Assistant
   (`adguard-rules-constructor.js`), with each fix turned into a test case
   for `SiteStyleRulesTests` and `/picker-attack`. To start from: uBO's
   2026-11-14 parser fixes (a tag name with `*`, a tag name not after a
   space), and from this reading, form controls named like DOM
   properties, quotes in attribute values and a `$` in an element's URL.

The smart-focus point stands for ours too: starting the picker at the
highlighted element instead of switching to Cursor mode is a change to our
own code. Smart focus reaches links, buttons, fields and players, not
plain `div`s, so Up from there is how an ad's box would be reached.

## Runner-up: css-selector-generator behind our native question

The "their selector logic behind our native sheet" shape. Our scripts keep
hit testing, the outline, Up and Down, the site and the alert;
`P.selector` becomes `getCssSelector(element, options)` with
`selectors: ["id", "class", "tag", "nthoftype"]`, `includeTag: true`,
`ignoreGeneratedClassNames: true` and a cap on `maxCombinations`, and
`isSelector` widens only as far as that output (a descendant space beside
` > `). It is the only candidate that escapes every name, is a library with
a public API, has no dependencies and is maintained.

What it costs: 1,715 lines and a build step (TypeScript to one script; the
published `build/` must not be trusted unread), a form control named
`getAttribute` makes it throw (fails closed, as our old `tagName` bug did),
and its search over combinations is unmeasured on a TV-sized page. What it
gives: shorter and steadier selectors. Whether that is worth it is the
owner's call; on security and maintenance it is not close to keeping ours.

Third, for the record: Brave's picker with its own `ElementPickerAPI` is
the closest to "their whole picker, a thin adapter". It loses on the
remote (a mouse dialog in the page's DOM, a specificity slider instead of
the parent) and is not finished on WebKit upstream yet.

Not recommended: uBO and uBO Lite (need extension frames with the API
inside tabs; their rules would land in `adoptedStyleSheets` here), AdGuard
Assistant (hole 1 open, its desktop build ignores untrusted clicks, page
world by default),
Adblock Plus (tied to its SDK, a popup window), finder and unique-selector
(hole 1 open).

## Not checked

- Whether the app's script click and WebKit's hover reach into a
  `wbext://` frame inside a tab (the frame registry and frame click path).
- What tvOS WebKit answers for `(hover: hover)` and `(pointer: fine)`
  (Brave's hover gate).
- Whether a page can reach AdGuard Assistant's same-origin frame inside a
  closed shadow root, through `window.frames` or otherwise.
- uBO Lite's unescaped attribute value and Adblock Plus's `$` in a URL:
  both read in the code, neither reproduced.
- css-selector-generator's time on a large page in the simulator or on the
  TV.
- Which uBO release first carried 9859477; the fixes are in 1.76.0
  (2026-11-08).

The two possible holes, parked on 2026-11-22: [`2026-11-22-picker-holes-parked.md`](2026-11-22-picker-holes-parked.md).

## Sources read

Each cloned into its own directory, read only, nothing built or run.

| Source | Commit or release | Date |
|---|---|---|
| gorhill/uBlock (uBO and uBO Lite) | main 9510a0b; fixes 9859477, b1f7d27, ead588a, e34af5c, a63712e; release 1.76.0 | 2026-11-15; 1.76.0 2026-11-08 |
| uBlockOrigin/uBOL-home | 2026.1116.1650 | 2026-11-16 |
| AdguardTeam/AdguardAssistant | v4.4.16 (b1e6b78) | 2026-10-20 |
| brave/brave-core | b7cef23 (`components/cosmetic_filters`, `ios/browser/brave_shields/element_picker`); iOS port 4068e312e | 2026-11-16 |
| eyeo extensions (GitLab) | 50dd9ba (`host/adblockplus/src/composer`) | 2026-11-16 |
| antonmedv/finder | 4.0.2 (aeab164); main a8d8311 | 2024-12-13 |
| fczbkk/css-selector-generator | 3.9.5 (27db6de); 3.9.4 | 2026-11-15; 2026-08-07 |
| cypress-io/unique-selector | 0.4.4 (3fcc7ce) | 2026-03-27 |
